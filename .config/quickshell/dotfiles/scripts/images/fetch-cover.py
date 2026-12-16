#!/usr/bin/env python3
"""Fetch and cache MPRIS cover art locally, with metadata fallback lookup."""

import argparse
import base64
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.parse


IMAGE_MAGIC_PREFIXES = (
    b"\x89PNG\r\n\x1a\n",
    b"\xff\xd8\xff",
    b"GIF87a",
    b"GIF89a",
    b"BM",
)


def is_valid_image(path: str) -> bool:
    try:
        if os.path.getsize(path) < 16:
            return False
        with open(path, "rb") as f:
            head = f.read(64)
    except OSError:
        return False

    if head.startswith(IMAGE_MAGIC_PREFIXES):
        return True
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return True
    stripped = head.lstrip()
    if stripped.startswith(b"<svg") or stripped.startswith(b"<?xml"):
        return True
    return False


def atomic_replace(src_tmp: str, dst: str) -> None:
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    os.replace(src_tmp, dst)


def curl_fetch(url: str, dst: str | None = None, timeout: int = 10) -> bytes | None:
    cmd = [
        "curl",
        "-4",
        "-fsSL",
        "--max-time",
        str(timeout),
        "-A",
        "Mozilla/5.0",
        url,
    ]
    if dst is not None:
        cmd.extend(["-o", dst])
        res = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return b"" if res.returncode == 0 else None
    res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    return res.stdout if res.returncode == 0 else None


def download_image(url: str, target: str) -> bool:
    tmp = f"{target}.tmp.{os.getpid()}"
    try:
        os.makedirs(os.path.dirname(target), exist_ok=True)
        if curl_fetch(url, dst=tmp, timeout=12) is not None and is_valid_image(tmp):
            atomic_replace(tmp, target)
            return True
    finally:
        if os.path.exists(tmp):
            try:
                os.remove(tmp)
            except OSError:
                pass
    return False


def handle_url(src: str, target: str) -> int:
    if src.startswith("file://") or src.startswith("/"):
        if src.startswith("file://"):
            parsed = urllib.parse.urlparse(src)
            local_path = urllib.parse.unquote(parsed.path)
        else:
            local_path = urllib.parse.unquote(src)

        target_ok = is_valid_image(target)
        src_exists = os.path.isfile(local_path) and os.path.getsize(local_path) > 0
        if target_ok:
            if not src_exists:
                return 0
            try:
                if os.path.getmtime(local_path) <= os.path.getmtime(target):
                    return 0
            except OSError:
                return 0

        if not src_exists:
            return 1

        tmp = f"{target}.tmp.{os.getpid()}"
        try:
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copyfile(local_path, tmp)
            if is_valid_image(tmp):
                atomic_replace(tmp, target)
                return 0
        finally:
            if os.path.exists(tmp):
                try:
                    os.remove(tmp)
                except OSError:
                    pass
        return 1

    if src.startswith("data:"):
        if is_valid_image(target):
            return 0
        header, _, payload = src.partition(",")
        if not payload:
            return 1
        try:
            raw = base64.b64decode(payload) if ";base64" in header else urllib.parse.unquote_to_bytes(payload)
        except Exception:
            return 1
        tmp = f"{target}.tmp.{os.getpid()}"
        try:
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(tmp, "wb") as f:
                f.write(raw)
            if is_valid_image(tmp):
                atomic_replace(tmp, target)
                return 0
        finally:
            if os.path.exists(tmp):
                try:
                    os.remove(tmp)
                except OSError:
                    pass
        return 1

    if src.startswith("http://") or src.startswith("https://"):
        if is_valid_image(target):
            return 0
        return 0 if download_image(src, target) else 1

    return 1


def norm_text(s: str) -> str:
    s = s.lower()
    s = re.sub(r"\([^)]*\)|\[[^\]]*\]", " ", s)
    s = re.sub(r"[^\w\s]", " ", s, flags=re.UNICODE)
    return " ".join(s.split())


def token_match(query: str, candidate: str) -> bool:
    nq = norm_text(query)
    nc = norm_text(candidate)
    if not nq or not nc:
        return False
    if nq in nc or nc in nq:
        return True
    qt = set(nq.split())
    ct = set(nc.split())
    return bool(qt and ct and (len(qt & ct) / len(qt)) >= 0.5)


def search_deezer(artist: str, title: str, album: str) -> str | None:
    q = " ".join(p for p in (artist, title) if p).strip()
    url = "https://api.deezer.com/search?" + urllib.parse.urlencode({"q": q, "limit": 5})
    raw = curl_fetch(url, timeout=6)
    if not raw:
        return None
    try:
        data = json.loads(raw.decode("utf-8"))
    except Exception:
        return None

    for item in data.get("data", []):
        c_title = item.get("title") or ""
        c_artist = (item.get("artist") or {}).get("name") or ""
        c_album = (item.get("album") or {}).get("title") or ""
        cover = (item.get("album") or {}).get("cover_big") or (item.get("album") or {}).get("cover_medium")
        if not cover:
            continue
        if token_match(title, c_title) and (
            (artist and token_match(artist, c_artist))
            or (album and token_match(album, c_album))
        ):
            return cover
    return None


def search_itunes(artist: str, title: str, album: str) -> str | None:
    term = " ".join(p for p in (artist, title) if p).strip()
    url = "https://itunes.apple.com/search?" + urllib.parse.urlencode(
        {"term": term, "entity": "song", "limit": 5}
    )
    raw = curl_fetch(url, timeout=6)
    if not raw:
        return None
    try:
        data = json.loads(raw.decode("utf-8"))
    except Exception:
        return None

    for item in data.get("results", []):
        c_title = item.get("trackName") or ""
        c_artist = item.get("artistName") or ""
        c_album = item.get("collectionName") or ""
        art = item.get("artworkUrl100") or item.get("artworkUrl60")
        if not art:
            continue
        title_ok = token_match(title, c_title)
        artist_ok = bool(artist and token_match(artist, c_artist))
        album_ok = bool(album and token_match(album, c_album))
        # Allow exact title match when artist is transliterated across scripts (e.g. Cyrillic -> Latin).
        exact_long_title = norm_text(title) == norm_text(c_title) and len(norm_text(title)) >= 6
        if title_ok and (artist_ok or album_ok or exact_long_title):
            return re.sub(r"/\d+x\d+bb\.", "/600x600bb.", art)
    return None


def handle_lookup(title: str, artist: str, album: str, target: str) -> int:
    if is_valid_image(target):
        return 0
    clean_artist = re.sub(r"\s*-\s*Topic$", "", artist.strip(), flags=re.IGNORECASE)
    clean_title = title.strip()
    clean_album = album.strip()
    if not clean_title or (not clean_artist and not clean_album):
        return 1

    cover_url = search_deezer(clean_artist, clean_title, clean_album)
    if not cover_url:
        cover_url = search_itunes(clean_artist, clean_title, clean_album)
    if not cover_url:
        return 1
    return 0 if download_image(cover_url, target) else 1


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", default="")
    parser.add_argument("--lookup", action="store_true")
    parser.add_argument("--title", default="")
    parser.add_argument("--artist", default="")
    parser.add_argument("--album", default="")
    parser.add_argument("--target", required=True)
    args = parser.parse_args()

    if args.url:
        return handle_url(args.url, args.target)
    if args.lookup:
        return handle_lookup(args.title, args.artist, args.album, args.target)
    return 1


if __name__ == "__main__":
    sys.exit(main())
