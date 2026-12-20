import { createServer } from "node:http";
import { readFile, writeFile, stat, readdir, mkdir, rename, rm } from "node:fs/promises";
import { appendFileSync, mkdirSync } from "node:fs";
import { dirname, extname, join, relative, resolve } from "node:path";
import { homedir } from "node:os";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { gzipSync } from "node:zlib";

const ROOT = new URL(".", import.meta.url).pathname;
const PORT = 8765;
const TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".ttf": "font/ttf",
  ".svg": "image/svg+xml",
  ".map": "application/json",
};
const SKIP_DIRS = new Set([".git", "node_modules", "target", ".next", "dist", "__pycache__"]);
const MAX_FILES = 5000;
const MAX_SEARCH_HITS = 150;
const run = promisify(execFile);
const gzCache = new Map();
// Launch timing log: "launch" from the launcher, "index" when the browser asks for the page,
// "ready" when the editor is rendered. Shows where the seconds actually go.
const LOG = join(homedir(), ".local/state/monaco-editor/timing.log");
const COLORS_PATH = join(homedir(), ".local/state/quickshell/user/generated/colors.json");
mkdirSync(dirname(LOG), { recursive: true });
const log = (what) => appendFileSync(LOG, `${Date.now()} ${what}\n`);
let pending = "";
const git = async (args, cwd) => (await run("git", args, { cwd, maxBuffer: 1 << 24 })).stdout;
const json = (res, data, code = 200) => {
  res.statusCode = code;
  res.setHeader("content-type", "application/json; charset=utf-8");
  res.end(JSON.stringify(data));
};
const safeHex = (v, fallback) => (typeof v === "string" && /^#[0-9a-fA-F]{6}$/.test(v) ? v : fallback);
const readBody = async (req) => {
  const chunks = [];
  for await (const c of req) chunks.push(c);
  return Buffer.concat(chunks).toString("utf8");
};

async function readColors() {
  try {
    const [info, raw] = await Promise.all([stat(COLORS_PATH), readFile(COLORS_PATH, "utf8")]);
    return { colors: JSON.parse(raw), mtimeMs: info.mtimeMs };
  } catch {
    return { colors: null, mtimeMs: 0 };
  }
}

async function listTree(dir) {
  const entries = await readdir(dir, { withFileTypes: true });
  const items = await Promise.all(
    entries.map(async (d) => {
      const full = join(dir, d.name);
      const isDir = d.isDirectory();
      let size = 0;
      if (!isDir) {
        try { size = (await stat(full)).size; } catch {}
      }
      return { name: d.name, path: full, isDir, size };
    })
  );
  items.sort((a, b) => (a.isDir === b.isDir ? a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: "base" }) : a.isDir ? -1 : 1));
  return items;
}

async function listAllFiles(rootDir) {
  try {
    const out = await git(["ls-files", "--cached", "--others", "--exclude-standard"], rootDir);
    return out.split("\n").filter(Boolean).slice(0, MAX_FILES);
  } catch {}
  try {
    const { stdout } = await run("rg", ["--files", "--hidden", "--glob", "!.git", "--glob", "!node_modules", "--glob", "!target"], { cwd: rootDir, maxBuffer: 1 << 24 });
    return stdout.split("\n").filter(Boolean).slice(0, MAX_FILES);
  } catch {}
  const results = [];
  async function walk(dir) {
    if (results.length >= MAX_FILES) return;
    let entries;
    try { entries = await readdir(dir, { withFileTypes: true }); } catch { return; }
    for (const d of entries) {
      if (results.length >= MAX_FILES) return;
      if (d.isDirectory()) {
        if (SKIP_DIRS.has(d.name)) continue;
        await walk(join(dir, d.name));
      } else {
        results.push(relative(rootDir, join(dir, d.name)));
      }
    }
  }
  await walk(rootDir);
  return results;
}

async function searchProject(rootDir, query, caseSensitive, regex) {
  if (!query) return { hits: [], truncated: false };
  const args = [
    "--json", "--max-count", "20", "--max-filesize", "1M",
    "--glob", "!.git", "--glob", "!node_modules", "--glob", "!target",
    caseSensitive ? "--case-sensitive" : "--ignore-case",
  ];
  if (!regex) args.push("--fixed-strings");
  args.push("--", query, ".");
  let stdout = "";
  try {
    stdout = (await run("rg", args, { cwd: rootDir, maxBuffer: 1 << 24 })).stdout;
  } catch (e) {
    if (e.code === 1) return { hits: [], truncated: false };
    throw e;
  }
  const hits = [];
  let truncated = false;
  for (const line of stdout.split("\n")) {
    if (!line) continue;
    let msg;
    try { msg = JSON.parse(line); } catch { continue; }
    if (msg.type !== "match") continue;
    if (hits.length >= MAX_SEARCH_HITS) { truncated = true; break; }
    const sub = msg.data.submatches?.[0];
    hits.push({
      file: msg.data.path.text.replace(/^\.\//, ""),
      line: msg.data.line_number,
      column: sub ? sub.start + 1 : 1,
      text: msg.data.lines.text.replace(/\r?\n$/, ""),
    });
  }
  return { hits, truncated };
}

// Local single-user editor; no auth, 127.0.0.1 only. shortcut: no path sandbox, add one if the port is ever exposed
createServer(async (req, res) => {
  const url = new URL(req.url, "http://x");
  const q = resolve(url.searchParams.get("path") || ".");

  if (url.pathname === "/api/file") {
    try {
      if (req.method === "POST") {
        const body = await readBody(req);
        await mkdir(dirname(q), { recursive: true });
        await writeFile(q, body, "utf8");
        const info = await stat(q);
        json(res, { ok: true, mtimeMs: info.mtimeMs, size: info.size });
      } else {
        const info = await stat(q);
        if (info.isDirectory()) {
          const list = await readdir(q, { withFileTypes: true });
          json(res, list.map((d) => d.name + (d.isDirectory() ? "/" : "")));
        } else {
          res.setHeader("content-type", "text/plain; charset=utf-8");
          res.setHeader("x-file-mtime", String(info.mtimeMs));
          res.setHeader("x-file-size", String(info.size));
          res.setHeader("cache-control", "no-store");
          res.end(await readFile(q, "utf8"));
        }
      }
    } catch (e) {
      res.statusCode = e.code === "ENOENT" ? 404 : 500;
      res.end(e.message);
    }
    return;
  }

  if (url.pathname === "/api/file/meta") {
    try {
      const info = await stat(q);
      json(res, { exists: true, isDir: info.isDirectory(), size: info.size, mtimeMs: info.mtimeMs });
    } catch {
      json(res, { exists: false });
    }
    return;
  }

  if (url.pathname === "/api/tree") {
    try {
      json(res, { path: q, entries: await listTree(q) });
    } catch (e) {
      json(res, { error: e.message }, 404);
    }
    return;
  }

  if (url.pathname === "/api/files") {
    const rootDir = resolve(url.searchParams.get("root") || ".");
    try {
      json(res, { root: rootDir, files: await listAllFiles(rootDir) });
    } catch (e) {
      json(res, { error: e.message }, 500);
    }
    return;
  }

  if (url.pathname === "/api/search") {
    const rootDir = resolve(url.searchParams.get("root") || ".");
    const query = url.searchParams.get("q") || "";
    const caseSensitive = url.searchParams.get("case") === "1";
    const regex = url.searchParams.get("regex") === "1";
    try {
      json(res, await searchProject(rootDir, query, caseSensitive, regex));
    } catch (e) {
      json(res, { error: e.message }, 400);
    }
    return;
  }

  if (url.pathname === "/api/fs/create" && req.method === "POST") {
    try {
      if (url.searchParams.get("type") === "dir") {
        await mkdir(q, { recursive: true });
      } else {
        await mkdir(dirname(q), { recursive: true });
        await writeFile(q, "", { flag: "wx" });
      }
      json(res, { ok: true, path: q });
    } catch (e) {
      json(res, { error: e.message }, 400);
    }
    return;
  }

  if (url.pathname === "/api/fs/rename" && req.method === "POST") {
    try {
      const { from, to } = JSON.parse(await readBody(req));
      const src = resolve(from), dst = resolve(to);
      await mkdir(dirname(dst), { recursive: true });
      await rename(src, dst);
      json(res, { ok: true, from: src, to: dst });
    } catch (e) {
      json(res, { error: e.message }, 400);
    }
    return;
  }

  if (url.pathname === "/api/fs/delete" && req.method === "POST") {
    try {
      await rm(q, { recursive: true, force: false });
      json(res, { ok: true });
    } catch (e) {
      json(res, { error: e.message }, 400);
    }
    return;
  }

  // Repo state for the file being edited: branch + changed files.
  if (url.pathname === "/api/git") {
    try {
      const dir = (await stat(q)).isDirectory() ? q : dirname(q);
      const root = (await git(["rev-parse", "--show-toplevel"], dir)).trim();
      const branch = (await git(["rev-parse", "--abbrev-ref", "HEAD"], root)).trim();
      const out = await git(["status", "--porcelain=v1", "--untracked-files=all"], root);
      const files = out.split("\n").filter(Boolean).map((l) => ({
        code: l.slice(0, 2).trim(),
        path: l.slice(3).split(" -> ").pop(),
      }));
      json(res, { root, branch, files });
    } catch {
      json(res, { repo: false });
    }
    return;
  }

  // Added / deleted line numbers of the current file vs HEAD, for gutter markers.
  if (url.pathname === "/api/git/diff") {
    const added = [], removed = [];
    try {
      const root = (await git(["rev-parse", "--show-toplevel"], dirname(q))).trim();
      const out = await git(["diff", "-U0", "--no-color", "--", relative(root, q)], root);
      for (const line of out.split("\n")) {
        const m = /^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@/.exec(line);
        if (!m) continue;
        const start = +m[1], count = m[2] === undefined ? 1 : +m[2];
        for (let i = 0; i < count; i++) added.push(start + i);
        if (count === 0) removed.push(Math.max(start, 1));
      }
    } catch {}
    json(res, { added, removed });
    return;
  }

  if (url.pathname === "/api/git/show") {
    try {
      const root = (await git(["rev-parse", "--show-toplevel"], dirname(q))).trim();
      const rel = relative(root, q);
      const content = await git(["show", `HEAD:${rel}`], root);
      res.setHeader("content-type", "text/plain; charset=utf-8");
      res.setHeader("cache-control", "no-store");
      res.end(content);
    } catch {
      res.statusCode = 404;
      res.end("");
    }
    return;
  }

  // Handoff for an already-open editor tab: Zen needs ~10s to open a new tab,
  // so the launcher just tells the open page which file to load.
  if (url.pathname === "/api/open") {
    if (req.method === "POST") {
      pending = q;
      return res.end("ok");
    }
    const p = pending;
    pending = "";
    return json(res, { path: p });
  }

  if (url.pathname === "/api/timing") {
    log("ready " + url.searchParams.get("ms") + "ms");
    return res.end("ok");
  }

  if (url.pathname === "/api/home") {
    return json(res, { home: homedir() });
  }

  if (url.pathname === "/api/theme") {
    res.setHeader("cache-control", "no-store");
    return json(res, await readColors());
  }

  if (url.pathname === "/favicon.svg") {
    const { colors } = await readColors();
    const bg = safeHex(colors?.surface_container, "#271d1b");
    const border = safeHex(colors?.outline_variant, "#53433f");
    const fg = safeHex(colors?.primary, "#ffb5a0");
    const accent = safeHex(colors?.tertiary, "#d8c58d");
    res.setHeader("content-type", "image/svg+xml");
    res.setHeader("cache-control", "no-store");
    return res.end(
      `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32">` +
      `<rect x="1" y="1" width="30" height="30" rx="7" fill="${bg}" stroke="${border}" stroke-width="1.5"/>` +
      `<path d="M11.5 10.5L6.5 16l5 5.5M20.5 10.5l5 5.5-5 5.5" fill="none" stroke="${fg}" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>` +
      `<path d="M17.5 9.5l-3 13" fill="none" stroke="${accent}" stroke-width="2.3" stroke-linecap="round"/>` +
      `</svg>`
    );
  }

  const path = url.pathname === "/" ? "/index.html" : url.pathname;
  if (path === "/index.html") log("index " + url.search);
  try {
    const buf = await readFile(join(ROOT, path));
    res.setHeader("content-type", TYPES[extname(path)] || "application/octet-stream");
    // Monaco is a few thousand static files; cache and compress them so repeat launches are instant.
    if (path.startsWith("/vs/")) {
      res.setHeader("cache-control", "public, max-age=31536000, immutable");
      if (req.headers["accept-encoding"]?.includes("gzip")) {
        if (!gzCache.has(path)) gzCache.set(path, gzipSync(buf));
        res.setHeader("content-encoding", "gzip");
        res.setHeader("vary", "accept-encoding");
        return res.end(gzCache.get(path));
      }
    } else {
      res.setHeader("cache-control", "no-store");
    }
    res.end(buf);
  } catch {
    res.statusCode = 404;
    res.end("not found");
  }
}).listen(PORT, "127.0.0.1");
