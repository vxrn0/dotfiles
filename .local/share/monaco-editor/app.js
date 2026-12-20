(() => {
  const { detectLang, formatBytes, basename, dirname, relPath, applyCssColors, applyMonacoTheme, toast, fuzzyScore } = window.MonacoHelpers;
  const $ = (id) => document.getElementById(id);
  const STORE_KEY = "monaco.session.v1";

  const state = {
    home: "",
    root: "",
    repo: null,
    tabs: [], // { path, model, viewState, dirty, mtimeMs, size, savedVersionId, ignoredMtime }
    activePath: "",
    diffMode: false,
    diffEditor: null,
    diffOriginal: null,
    editor: null,
    deco: null,
    themeColors: null,
    themeMtime: -1,
    fontSize: 14,
    tabSize: 2,
    wordWrap: false,
    sidebarOpen: true,
    sidebarWidth: 260,
    sidePane: "files",
    expanded: new Set(),
    searchCase: false,
    searchRegex: false,
    quickFiles: [],
    quickFilesRoot: "",
  };

  function loadPrefs() {
    try {
      const saved = JSON.parse(localStorage.getItem(STORE_KEY) || "{}");
      if (Number.isFinite(saved.fontSize)) state.fontSize = Math.min(28, Math.max(10, saved.fontSize));
      if (saved.tabSize === 2 || saved.tabSize === 4) state.tabSize = saved.tabSize;
      if (typeof saved.wordWrap === "boolean") state.wordWrap = saved.wordWrap;
      if (typeof saved.sidebarOpen === "boolean") state.sidebarOpen = saved.sidebarOpen;
      if (Number.isFinite(saved.sidebarWidth)) state.sidebarWidth = Math.min(600, Math.max(170, saved.sidebarWidth));
      return saved;
    } catch { return {}; }
  }

  function saveSession() {
    try {
      localStorage.setItem(STORE_KEY, JSON.stringify({
        tabs: state.tabs.map((t) => t.path),
        activePath: state.activePath,
        root: state.root,
        fontSize: state.fontSize,
        tabSize: state.tabSize,
        wordWrap: state.wordWrap,
        sidebarOpen: state.sidebarOpen,
        sidebarWidth: state.sidebarWidth,
      }));
    } catch {}
  }

  const activeTab = () => state.tabs.find((t) => t.path === state.activePath) || null;
  const updateTitle = () => {
    const t = activeTab();
    document.title = "monaco" + (t ? ": " + basename(t.path) : "") + (t?.dirty ? " ●" : "");
    $("name").textContent = t ? relPath(t.path, state.root) : "";
  };

  const apiJson = async (url, opts) => {
    const r = await fetch(url, opts);
    const data = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(data.error || r.statusText);
    return data;
  };

  async function refreshTheme() {
    try {
      const { colors, mtimeMs } = await apiJson("/api/theme");
      if (!colors || mtimeMs === state.themeMtime) return;
      const changed = state.themeMtime !== -1;
      state.themeMtime = mtimeMs;
      state.themeColors = colors;
      applyCssColors(colors);
      if (window.monaco) applyMonacoTheme(colors);
      if (changed) $("favicon").href = "/favicon.svg?v=" + Math.round(mtimeMs);
    } catch {}
  }

  const initialHome = fetch("/api/home").then((r) => r.json()).then((d) => { state.home = d.home || ""; }).catch(() => {});
  const initialTheme = refreshTheme();

  // --- Tabs & Editor ---
  function renderTabs() {
    const bar = $("tabs");
    bar.innerHTML = "";
    for (const tab of state.tabs) {
      const el = document.createElement("div");
      el.className = "tab" + (tab.path === state.activePath ? " active" : "");
      el.title = tab.path;
      const name = document.createElement("span");
      name.className = "tname";
      name.textContent = basename(tab.path);
      el.appendChild(name);
      if (tab.dirty) {
        const dot = document.createElement("span");
        dot.className = "dot";
        dot.textContent = "●";
        el.appendChild(dot);
      }
      const close = document.createElement("button");
      close.className = "close";
      close.textContent = "×";
      close.title = "Close (Ctrl+W)";
      close.onclick = (e) => { e.stopPropagation(); closeTab(tab.path); };
      el.appendChild(close);
      el.onclick = () => activateTab(tab.path);
      el.onauxclick = (e) => { if (e.button === 1) closeTab(tab.path); };
      bar.appendChild(el);
      if (tab.path === state.activePath) el.scrollIntoView({ block: "nearest", inline: "nearest" });
    }
  }

  function updateStatus() {
    const tab = activeTab();
    if (!state.editor || !tab) {
      $("stat-pos").textContent = "Ln 1, Col 1";
      $("stat-sel").textContent = "";
      $("stat-size").textContent = "";
      $("stat-lang").textContent = "plaintext";
      return;
    }
    const pos = state.editor.getPosition();
    if (pos) $("stat-pos").textContent = `Ln ${pos.lineNumber}, Col ${pos.column}`;
    const sel = state.editor.getSelection();
    if (sel && !sel.isEmpty()) {
      const len = tab.model.getValueLengthInRange(sel);
      $("stat-sel").textContent = `(${len} sel)`;
    } else {
      $("stat-sel").textContent = "";
    }
    $("stat-size").textContent = formatBytes(tab.size);
    $("stat-indent").textContent = `Spaces: ${state.tabSize}`;
    $("stat-lang").textContent = tab.model.getLanguageId();
    $("stat-zoom").textContent = `${state.fontSize}px`;
    $("btn-wrap").classList.toggle("active", state.wordWrap);
    $("btn-diff").classList.toggle("active", state.diffMode);
  }

  function expandParents(path, root) {
    if (!path || !root || !path.startsWith(root + "/")) return;
    let cur = dirname(path);
    while (cur && cur.startsWith(root + "/")) {
      state.expanded.add(cur);
      const next = dirname(cur);
      if (next === cur) break;
      cur = next;
    }
  }

  function scopeRootToFile(path, force = false) {
    if (!path) return;
    const target = state.repo?.root || dirname(path);
    const isOutside = !state.root || !path.startsWith(state.root + "/");
    const isHome = Boolean(state.home && state.root === state.home && target !== state.home);
    if (force || isOutside || isHome) {
      expandParents(path, target);
      setRoot(target);
    } else {
      expandParents(path, state.root);
      renderTree();
    }
  }

  function activateTab(path) {
    const prev = activeTab();
    if (prev && state.editor) prev.viewState = state.editor.saveViewState();
    const tab = state.tabs.find((t) => t.path === path);
    if (!tab) return;
    state.activePath = path;
    hideReloadBanner();
    if (state.diffMode) setDiffMode(false);
    state.editor.setModel(tab.model);
    tab.model.updateOptions({ tabSize: state.tabSize, insertSpaces: true });
    if (tab.viewState) state.editor.restoreViewState(tab.viewState);
    state.editor.focus();
    renderTabs();
    updateTitle();
    updateStatus();
    saveSession();
    refreshGit().then(() => {
      if (state.activePath === path) scopeRootToFile(path);
    });
    highlightTreeActive();
  }

  async function openFile(path, opts = {}) {
    if (!path) return;
    let tab = state.tabs.find((t) => t.path === path);
    if (tab) {
      activateTab(path);
      if (opts.line) revealPosition(opts.line, opts.column || 1);
      return;
    }
    try {
      const r = await fetch("/api/file?path=" + encodeURIComponent(path));
      if (!r.ok) throw new Error(await r.text());
      const content = await r.text();
      const mtimeMs = Number(r.headers.get("x-file-mtime") || 0);
      const size = Number(r.headers.get("x-file-size") || content.length);
      const model = monaco.editor.createModel(content, detectLang(path));
      model.updateOptions({ tabSize: state.tabSize, insertSpaces: true });
      tab = { path, model, viewState: null, dirty: false, mtimeMs, size, savedVersionId: model.getAlternativeVersionId(), ignoredMtime: 0 };
      model.onDidChangeContent(() => {
        const isDirty = model.getAlternativeVersionId() !== tab.savedVersionId;
        if (isDirty !== tab.dirty) {
          tab.dirty = isDirty;
          renderTabs();
          if (tab.path === state.activePath) updateTitle();
        }
      });
      state.tabs.push(tab);
      activateTab(path);
      if (opts.line) revealPosition(opts.line, opts.column || 1);
    } catch (e) {
      toast("Failed to open: " + e.message, "err");
    }
  }

  function revealPosition(line, column = 1) {
    if (!state.editor) return;
    state.editor.revealPositionInCenter({ lineNumber: line, column });
    state.editor.setPosition({ lineNumber: line, column });
    state.editor.focus();
  }

  async function saveActive() {
    const tab = activeTab();
    if (!tab) return openPalette("path");
    try {
      const body = tab.model.getValue();
      const res = await apiJson("/api/file?path=" + encodeURIComponent(tab.path), { method: "POST", body });
      tab.dirty = false;
      tab.savedVersionId = tab.model.getAlternativeVersionId();
      tab.mtimeMs = res.mtimeMs;
      tab.size = res.size;
      tab.ignoredMtime = 0;
      hideReloadBanner();
      renderTabs();
      updateTitle();
      updateStatus();
      toast("Saved " + basename(tab.path), "ok", 1600);
      refreshGit();
    } catch (e) {
      toast("Save failed: " + e.message, "err");
    }
  }

  function closeTab(path, force = false) {
    const idx = state.tabs.findIndex((t) => t.path === path);
    if (idx === -1) return;
    const tab = state.tabs[idx];
    if (tab.dirty && !force) {
      return openConfirm(`Unsaved changes in ${basename(path)}. Close without saving?`, () => closeTab(path, true));
    }
    tab.model.dispose();
    state.tabs.splice(idx, 1);
    if (state.activePath === path) {
      const next = state.tabs[Math.min(idx, state.tabs.length - 1)];
      if (next) activateTab(next.path);
      else {
        state.activePath = "";
        state.editor.setModel(monaco.editor.createModel("", "plaintext"));
        if (state.diffMode) setDiffMode(false);
        renderTabs();
        updateTitle();
        updateStatus();
        saveSession();
      }
    } else {
      renderTabs();
      saveSession();
    }
  }

  function cycleTab(dir = 1) {
    if (state.tabs.length < 2) return;
    const idx = state.tabs.findIndex((t) => t.path === state.activePath);
    activateTab(state.tabs[(idx + dir + state.tabs.length) % state.tabs.length].path);
  }

  // --- Diff Editor ---
  async function setDiffMode(on, path = state.activePath) {
    state.diffMode = Boolean(on && path);
    $("diff").hidden = !state.diffMode;
    $("c").hidden = state.diffMode;
    if (!state.diffMode) {
      $("btn-diff").classList.remove("active");
      if (state.editor) state.editor.layout();
      return;
    }
    if (path !== state.activePath) await openFile(path);
    const tab = activeTab();
    if (!tab) return;
    let headText = "";
    try {
      const r = await fetch("/api/git/show?path=" + encodeURIComponent(tab.path));
      if (r.ok) headText = await r.text();
    } catch {}
    if (!state.diffEditor) {
      state.diffEditor = monaco.editor.createDiffEditor($("diff"), {
        automaticLayout: true,
        readOnly: false,
        renderSideBySide: true,
        fontSize: state.fontSize,
        originalEditable: false,
      });
    }
    if (state.diffOriginal) state.diffOriginal.dispose();
    state.diffOriginal = monaco.editor.createModel(headText, detectLang(tab.path));
    state.diffEditor.setModel({ original: state.diffOriginal, modified: tab.model });
    state.diffEditor.updateOptions({ fontSize: state.fontSize });
    $("btn-diff").classList.add("active");
  }

  // --- Live Reload ---
  function hideReloadBanner() { $("reload-banner").hidden = true; }
  async function reloadActiveFromDisk() {
    const tab = activeTab();
    if (!tab) return;
    try {
      const r = await fetch("/api/file?path=" + encodeURIComponent(tab.path));
      if (!r.ok) return;
      const text = await r.text();
      const vs = state.editor.saveViewState();
      tab.model.setValue(text);
      tab.dirty = false;
      tab.savedVersionId = tab.model.getAlternativeVersionId();
      tab.mtimeMs = Number(r.headers.get("x-file-mtime") || tab.mtimeMs);
      tab.size = Number(r.headers.get("x-file-size") || text.length);
      tab.ignoredMtime = 0;
      if (vs) state.editor.restoreViewState(vs);
      hideReloadBanner();
      renderTabs();
      updateTitle();
      updateStatus();
      markDiff();
      toast("Reloaded from disk", "info", 1800);
    } catch {}
  }

  async function checkDiskChange() {
    const tab = activeTab();
    if (!tab || !tab.mtimeMs) return;
    try {
      const meta = await apiJson("/api/file/meta?path=" + encodeURIComponent(tab.path));
      if (!meta.exists || Math.abs(meta.mtimeMs - tab.mtimeMs) < 1) return;
      if (tab.ignoredMtime && Math.abs(meta.mtimeMs - tab.ignoredMtime) < 1) return;
      if (!tab.dirty) {
        await reloadActiveFromDisk();
      } else {
        $("reload-msg").textContent = `${basename(tab.path)} changed on disk (you have unsaved edits).`;
        $("reload-banner").hidden = false;
        $("reload-accept").onclick = reloadActiveFromDisk;
        $("reload-diff").onclick = () => { hideReloadBanner(); setDiffMode(true); };
        $("reload-dismiss").onclick = () => { tab.ignoredMtime = meta.mtimeMs; hideReloadBanner(); };
      }
    } catch {}
  }

  // --- Git ---
  async function refreshGit() {
    const target = state.activePath || state.root || state.home || ".";
    try {
      const g = await apiJson("/api/git?path=" + encodeURIComponent(target));
      state.repo = g.repo === false ? null : g;
    } catch { state.repo = null; }
    const count = state.repo?.files?.length || 0;
    $("branch").textContent = state.repo ? `⑂ ${state.repo.branch}${count ? "  " + count + "±" : ""}` : "";
    $("git-badge").textContent = count ? String(count) : "";
    $("git-root-label").textContent = state.repo ? basename(state.repo.root) : "No git repo";
    renderGitList();
    if (state.repo && state.activePath) markDiff();
    else if (state.deco) state.deco.set([]);
  }

  function renderGitList() {
    const host = $("git-list");
    host.innerHTML = "";
    if (!state.repo) {
      host.innerHTML = `<div class="pane-empty">Not inside a git repository.</div>`;
      return;
    }
    if (!state.repo.files.length) {
      host.innerHTML = `<div class="pane-empty">Working tree clean.</div>`;
      return;
    }
    for (const f of state.repo.files) {
      const row = document.createElement("div");
      row.className = "git-row";
      const st = document.createElement("span");
      const cls = f.code.includes("D") ? "del" : f.code.includes("A") || f.code === "??" ? "add" : "mod";
      st.className = "st " + cls;
      st.textContent = f.code || "M";
      const label = document.createElement("span");
      label.className = "gpath";
      label.textContent = basename(f.path);
      const dir = document.createElement("span");
      dir.className = "gdir";
      const d = dirname(f.path);
      dir.textContent = d === "/" ? "" : d;
      const diffBtn = document.createElement("button");
      diffBtn.textContent = "±";
      diffBtn.title = "Show diff vs HEAD";
      const full = state.repo.root + "/" + f.path;
      diffBtn.onclick = (e) => { e.stopPropagation(); setDiffMode(true, full); };
      row.append(st, label, dir, diffBtn);
      row.onclick = () => openFile(full);
      row.title = f.path;
      host.appendChild(row);
    }
  }

  async function markDiff() {
    if (!state.deco || !state.activePath || !state.repo) return;
    try {
      const d = await apiJson("/api/git/diff?path=" + encodeURIComponent(state.activePath));
      state.deco.set([
        ...d.added.map((l) => ({ range: new monaco.Range(l, 1, l, 1), options: { isWholeLine: true, linesDecorationsClassName: "git-added" } })),
        ...d.removed.map((l) => ({ range: new monaco.Range(l, 1, l, 1), options: { isWholeLine: true, linesDecorationsClassName: "git-removed" } })),
      ]);
    } catch {}
  }

  // --- Sidebar & File Tree ---
  function setSidebarOpen(open) {
    state.sidebarOpen = open;
    $("sidebar").hidden = !open;
    $("resizer").hidden = !open;
    if (open) document.documentElement.style.setProperty("--sidebar-w", state.sidebarWidth + "px");
    if (state.editor) state.editor.layout();
    saveSession();
  }

  function setSidePane(name) {
    state.sidePane = name;
    if (!state.sidebarOpen) setSidebarOpen(true);
    for (const b of document.querySelectorAll(".side-tabs button")) b.classList.toggle("active", b.dataset.pane === name);
    $("pane-files").hidden = name !== "files";
    $("pane-git").hidden = name !== "git";
    $("pane-search").hidden = name !== "search";
    if (name === "search") $("search-q").focus();
  }

  function setRoot(dir) {
    if (!dir) return;
    state.root = dir;
    $("tree-root-label").textContent = basename(dir) || dir;
    state.quickFilesRoot = "";
    renderTree();
    saveSession();
  }

  function highlightTreeActive() {
    for (const row of document.querySelectorAll(".tree-row")) {
      row.classList.toggle("active", row.dataset.path === state.activePath);
    }
  }

  async function renderTreeBranch(container, dir, depth) {
    let entries = [];
    try {
      entries = (await apiJson("/api/tree?path=" + encodeURIComponent(dir))).entries || [];
    } catch { return; }
    for (const ent of entries) {
      const row = document.createElement("div");
      row.className = "tree-row" + (ent.path === state.activePath ? " active" : "") + (ent.name.startsWith(".") ? " dim" : "");
      row.dataset.path = ent.path;
      row.style.paddingLeft = 8 + depth * 12 + "px";

      const chev = document.createElement("span");
      chev.className = "chev";
      chev.textContent = ent.isDir ? (state.expanded.has(ent.path) ? "▾" : "▸") : "";

      const label = document.createElement("span");
      label.className = "label";
      label.textContent = ent.name;

      const actions = document.createElement("span");
      actions.className = "row-actions";
      if (ent.isDir) {
        const nf = document.createElement("button");
        nf.textContent = "+";
        nf.title = "New file here";
        nf.onclick = (e) => { e.stopPropagation(); promptCreate(ent.path, "file"); };
        actions.appendChild(nf);
      }
      const ren = document.createElement("button");
      ren.textContent = "✎";
      ren.title = "Rename";
      ren.onclick = (e) => { e.stopPropagation(); promptRename(ent.path); };
      const del = document.createElement("button");
      del.textContent = "×";
      del.title = "Delete";
      del.onclick = (e) => { e.stopPropagation(); promptDelete(ent.path); };
      actions.append(ren, del);

      row.append(chev, label, actions);
      row.onclick = async () => {
        if (ent.isDir) {
          if (state.expanded.has(ent.path)) state.expanded.delete(ent.path);
          else state.expanded.add(ent.path);
          renderTree();
        } else {
          openFile(ent.path);
        }
      };
      container.appendChild(row);
      if (ent.isDir && state.expanded.has(ent.path)) {
        await renderTreeBranch(container, ent.path, depth + 1);
      }
    }
  }

  async function renderTree() {
    const host = $("tree");
    if (!state.root) return;
    const frag = document.createDocumentFragment();
    await renderTreeBranch(frag, state.root, 0);
    host.innerHTML = "";
    host.appendChild(frag);
  }

  function promptCreate(dir, type) {
    const label = type === "dir" ? "folder" : "file";
    openInputPrompt(`New ${label} inside ${basename(dir)}/`, "", async (name) => {
      if (!name) return;
      const target = dir.replace(/\/+$/, "") + "/" + name.replace(/^\/+/, "");
      try {
        await apiJson(`/api/fs/create?path=${encodeURIComponent(target)}&type=${type}`, { method: "POST" });
        state.expanded.add(dir);
        state.quickFilesRoot = "";
        await renderTree();
        if (type === "file") openFile(target);
        toast(`Created ${name}`, "ok", 1800);
      } catch (e) { toast(e.message, "err"); }
    });
  }

  function promptRename(fromPath) {
    openInputPrompt(`Rename ${basename(fromPath)}`, fromPath, async (toPath) => {
      if (!toPath || toPath === fromPath) return;
      try {
        await apiJson("/api/fs/rename", { method: "POST", body: JSON.stringify({ from: fromPath, to: toPath }) });
        const tab = state.tabs.find((t) => t.path === fromPath);
        if (tab) {
          tab.path = toPath;
          if (state.activePath === fromPath) state.activePath = toPath;
          monaco.editor.setModelLanguage(tab.model, detectLang(toPath));
          renderTabs();
          updateTitle();
        }
        state.quickFilesRoot = "";
        await renderTree();
        refreshGit();
        toast("Renamed", "ok", 1600);
      } catch (e) { toast(e.message, "err"); }
    });
  }

  function promptDelete(targetPath) {
    openConfirm(`Delete ${basename(targetPath)}?`, async () => {
      try {
        await apiJson(`/api/fs/delete?path=${encodeURIComponent(targetPath)}`, { method: "POST" });
        closeTab(targetPath, true);
        state.quickFilesRoot = "";
        await renderTree();
        refreshGit();
        toast(`Deleted ${basename(targetPath)}`, "ok", 1600);
      } catch (e) { toast(e.message, "err"); }
    });
  }

  // --- Search (ripgrep) ---
  let searchTimer = null;
  async function runSearch() {
    const q = $("search-q").value.trim();
    const host = $("search-results");
    if (!q) { host.innerHTML = ""; return; }
    const root = state.repo?.root || state.root || state.home || ".";
    try {
      const qs = `root=${encodeURIComponent(root)}&q=${encodeURIComponent(q)}&case=${state.searchCase ? 1 : 0}&regex=${state.searchRegex ? 1 : 0}`;
      const { hits, truncated } = await apiJson("/api/search?" + qs);
      host.innerHTML = "";
      if (!hits.length) { host.innerHTML = `<div class="pane-empty">No matches.</div>`; return; }
      const byFile = new Map();
      for (const h of hits) {
        if (!byFile.has(h.file)) byFile.set(h.file, []);
        byFile.get(h.file).push(h);
      }
      for (const [f, list] of byFile) {
        const g = document.createElement("div");
        g.className = "search-group";
        g.textContent = `${f} (${list.length})`;
        g.title = f;
        host.appendChild(g);
        for (const h of list) {
          const el = document.createElement("div");
          el.className = "search-hit";
          const ln = document.createElement("span");
          ln.className = "ln";
          ln.textContent = h.line;
          const tx = document.createElement("span");
          tx.className = "tx";
          tx.textContent = h.text.trim();
          el.append(ln, tx);
          el.onclick = () => openFile(root + "/" + f, { line: h.line, column: h.column });
          host.appendChild(el);
        }
      }
      if (truncated) {
        const note = document.createElement("div");
        note.className = "pane-empty";
        note.textContent = "Showing first 150 matches.";
        host.appendChild(note);
      }
    } catch (e) {
      host.innerHTML = `<div class="pane-empty">${e.message}</div>`;
    }
  }

  // --- Palette (Quick Open / Path / Commands / Input / Confirm) ---
  let palItems = [], palIdx = 0, palOnSelect = null, palFreeSubmit = null;

  function closePalette() {
    $("palette-backdrop").hidden = true;
    palItems = []; palOnSelect = null; palFreeSubmit = null;
    if (state.editor && !state.diffMode) state.editor.focus();
  }

  function renderPaletteList() {
    const list = $("palette-list");
    list.innerHTML = "";
    if (!palItems.length) {
      if (!palFreeSubmit) list.innerHTML = `<div class="pal-empty">No matches.</div>`;
      return;
    }
    palItems.forEach((it, i) => {
      const el = document.createElement("div");
      el.className = "pal-item" + (i === palIdx ? " selected" : "");
      const main = document.createElement("span");
      main.className = "pmain";
      main.textContent = it.label;
      el.appendChild(main);
      if (it.sub) {
        const sub = document.createElement("span");
        sub.className = "psub";
        sub.textContent = it.sub;
        el.appendChild(sub);
      }
      if (it.kbd) {
        const k = document.createElement("span");
        k.className = "pkbd";
        k.textContent = it.kbd;
        el.appendChild(k);
      }
      el.onclick = () => { const fn = palOnSelect; closePalette(); fn?.(it); };
      list.appendChild(el);
    });
    list.querySelector(".selected")?.scrollIntoView({ block: "nearest" });
  }

  function showPalette({ placeholder, value = "", items = [], filter, onSelect, onFreeSubmit }) {
    $("palette-backdrop").hidden = false;
    const inp = $("palette-input");
    inp.placeholder = placeholder;
    inp.value = value;
    palOnSelect = onSelect;
    palFreeSubmit = onFreeSubmit || null;
    const apply = () => {
      palItems = filter ? filter(inp.value) : items;
      palIdx = 0;
      renderPaletteList();
    };
    inp.oninput = apply;
    inp.onkeydown = (e) => {
      if (e.key === "Escape") { e.preventDefault(); return closePalette(); }
      if (e.key === "ArrowDown") { e.preventDefault(); palIdx = (palIdx + 1) % Math.max(palItems.length, 1); return renderPaletteList(); }
      if (e.key === "ArrowUp") { e.preventDefault(); palIdx = (palIdx - 1 + Math.max(palItems.length, 1)) % Math.max(palItems.length, 1); return renderPaletteList(); }
      if (e.key === "Enter") {
        e.preventDefault();
        const picked = palItems[palIdx];
        const free = palFreeSubmit;
        const sel = palOnSelect;
        const val = inp.value.trim();
        closePalette();
        if (picked && sel) sel(picked);
        else if (free) free(val);
      }
    };
    apply();
    inp.focus();
    inp.select();
  }

  function openInputPrompt(placeholder, initial, onSubmit) {
    showPalette({ placeholder, value: initial, items: [], onFreeSubmit: onSubmit });
  }

  function openConfirm(message, onYes) {
    showPalette({
      placeholder: message,
      items: [{ label: "Yes — proceed", value: true }, { label: "Cancel", value: false }],
      onSelect: (it) => { if (it.value) onYes(); },
    });
  }

  function getCommands() {
    return [
      { label: "Quick Open File", kbd: "Ctrl+P", run: () => openPalette("quick") },
      { label: "Open Path…", kbd: "Ctrl+O", run: () => openPalette("path") },
      { label: "Save File", kbd: "Ctrl+S", run: saveActive },
      { label: "Close Active Tab", kbd: "Ctrl+W", run: () => closeTab(state.activePath) },
      { label: "Search in Project", kbd: "Ctrl+Shift+F", run: () => setSidePane("search") },
      { label: "Toggle Sidebar", kbd: "Ctrl+B", run: () => setSidebarOpen(!state.sidebarOpen) },
      { label: "Toggle Git Diff vs HEAD", run: () => setDiffMode(!state.diffMode) },
      { label: "Toggle Word Wrap", kbd: "Alt+Z", run: toggleWrap },
      { label: "Reload Active File from Disk", run: reloadActiveFromDisk },
      { label: "Zoom In", kbd: "Ctrl+=", run: () => setFontSize(state.fontSize + 1) },
      { label: "Zoom Out", kbd: "Ctrl+-", run: () => setFontSize(state.fontSize - 1) },
      { label: "Reset Zoom (14px)", kbd: "Ctrl+0", run: () => setFontSize(14) },
      { label: "Toggle Tab Size (2 / 4)", run: toggleTabSize },
    ];
  }

  async function openPalette(mode) {
    if (mode === "path") {
      return showPalette({
        placeholder: "/path/to/file or folder",
        value: state.activePath || (state.home ? state.home + "/" : "/"),
        items: [],
        onFreeSubmit: (p) => { if (p) openFile(p); },
      });
    }
    if (mode === "cmd") {
      const cmds = getCommands();
      return showPalette({
        placeholder: "Type a command…",
        filter: (q) => cmds.filter((c) => fuzzyScore(c.label, q) > 0).sort((a, b) => fuzzyScore(b.label, q) - fuzzyScore(a.label, q)),
        onSelect: (c) => c.run(),
      });
    }
    const root = state.repo?.root || state.root || state.home || ".";
    if (state.quickFilesRoot !== root) {
      try {
        state.quickFiles = (await apiJson("/api/files?root=" + encodeURIComponent(root))).files || [];
        state.quickFilesRoot = root;
      } catch { state.quickFiles = []; }
    }
    const openSet = new Set(state.tabs.map((t) => relPath(t.path, root)));
    showPalette({
      placeholder: `Quick Open in ${basename(root)}…`,
      filter: (q) => {
        const scored = [];
        for (const f of state.quickFiles) {
          const s = q ? fuzzyScore(f, q) : (openSet.has(f) ? 2000 : 1);
          if (s > 0) scored.push({ f, s });
        }
        scored.sort((a, b) => b.s - a.s);
        return scored.slice(0, 60).map(({ f }) => ({
          label: basename(f),
          sub: dirname(f) === "/" ? "" : dirname(f),
          kbd: openSet.has(f) ? "open" : "",
          full: root + "/" + f,
        }));
      },
      onSelect: (it) => openFile(it.full),
    });
  }

  function setFontSize(size) {
    state.fontSize = Math.min(28, Math.max(10, size));
    state.editor?.updateOptions({ fontSize: state.fontSize });
    state.diffEditor?.updateOptions({ fontSize: state.fontSize });
    updateStatus();
    saveSession();
  }
  function toggleWrap() {
    state.wordWrap = !state.wordWrap;
    state.editor?.updateOptions({ wordWrap: state.wordWrap ? "on" : "off" });
    updateStatus();
    saveSession();
  }
  function toggleTabSize() {
    state.tabSize = state.tabSize === 2 ? 4 : 2;
    activeTab()?.model.updateOptions({ tabSize: state.tabSize, insertSpaces: true });
    updateStatus();
    saveSession();
  }

  // --- Wire UI ---
  function wireUi() {
    $("toggle-sidebar").onclick = () => setSidebarOpen(!state.sidebarOpen);
    $("branch").onclick = () => setSidePane("git");
    $("btn-quick").onclick = () => openPalette("quick");
    $("btn-search").onclick = () => setSidePane("search");
    $("btn-diff").onclick = () => setDiffMode(!state.diffMode);
    $("btn-wrap").onclick = toggleWrap;
    $("btn-open").onclick = () => openPalette("path");
    $("stat-indent").onclick = toggleTabSize;
    $("stat-zoom").onclick = () => setFontSize(14);
    $("tree-up").onclick = () => { if (state.root && state.root !== "/") setRoot(dirname(state.root)); };
    $("tree-scope").onclick = () => { if (state.activePath) scopeRootToFile(state.activePath, true); };
    $("tree-new-file").onclick = () => promptCreate(state.root || state.home, "file");
    $("tree-new-dir").onclick = () => promptCreate(state.root || state.home, "dir");
    $("tree-refresh").onclick = renderTree;
    $("git-refresh").onclick = refreshGit;
    $("palette-backdrop").onclick = (e) => { if (e.target.id === "palette-backdrop") closePalette(); };

    for (const b of document.querySelectorAll(".side-tabs button")) b.onclick = () => setSidePane(b.dataset.pane);
    $("search-q").oninput = () => { clearTimeout(searchTimer); searchTimer = setTimeout(runSearch, 180); };
    $("search-case").onclick = () => { state.searchCase = !state.searchCase; $("search-case").classList.toggle("active", state.searchCase); runSearch(); };
    $("search-regex").onclick = () => { state.searchRegex = !state.searchRegex; $("search-regex").classList.toggle("active", state.searchRegex); runSearch(); };

    // Sidebar drag resize
    const resizer = $("resizer");
    resizer.onmousedown = (e) => {
      e.preventDefault();
      resizer.classList.add("dragging");
      const onMove = (ev) => {
        state.sidebarWidth = Math.min(600, Math.max(170, ev.clientX));
        document.documentElement.style.setProperty("--sidebar-w", state.sidebarWidth + "px");
      };
      const onUp = () => {
        resizer.classList.remove("dragging");
        window.removeEventListener("mousemove", onMove);
        window.removeEventListener("mouseup", onUp);
        saveSession();
      };
      window.addEventListener("mousemove", onMove);
      window.addEventListener("mouseup", onUp);
    };

    // Global shortcuts
    window.addEventListener("keydown", (e) => {
      const mod = e.ctrlKey || e.metaKey;
      if (mod && e.key.toLowerCase() === "s") { e.preventDefault(); saveActive(); }
      else if (mod && e.key.toLowerCase() === "p" && e.shiftKey) { e.preventDefault(); openPalette("cmd"); }
      else if (mod && e.key.toLowerCase() === "p") { e.preventDefault(); openPalette("quick"); }
      else if (mod && e.key.toLowerCase() === "o") { e.preventDefault(); openPalette("path"); }
      else if (mod && e.key.toLowerCase() === "b") { e.preventDefault(); setSidebarOpen(!state.sidebarOpen); }
      else if (mod && e.key.toLowerCase() === "f" && e.shiftKey) { e.preventDefault(); setSidePane("search"); }
      else if (mod && e.key.toLowerCase() === "w") { e.preventDefault(); closeTab(state.activePath); }
      else if (mod && e.key === "Tab") { e.preventDefault(); cycleTab(e.shiftKey ? -1 : 1); }
      else if (mod && (e.key === "=" || e.key === "+")) { e.preventDefault(); setFontSize(state.fontSize + 1); }
      else if (mod && e.key === "-") { e.preventDefault(); setFontSize(state.fontSize - 1); }
      else if (mod && e.key === "0") { e.preventDefault(); setFontSize(14); }
      else if (e.altKey && e.key.toLowerCase() === "z") { e.preventDefault(); toggleWrap(); }
    });
  }

  // --- Boot ---
  const prefs = loadPrefs();
  require(["vs/editor/editor.main"], async () => {
    await Promise.all([initialTheme, initialHome]);
    const theme = state.themeColors ? applyMonacoTheme(state.themeColors) : "vs-dark";
    $("splash").remove();
    state.editor = monaco.editor.create($("c"), {
      model: monaco.editor.createModel("", "plaintext"),
      theme,
      automaticLayout: true,
      fontSize: state.fontSize,
      wordWrap: state.wordWrap ? "on" : "off",
      renderLineHighlight: "line",
      minimap: { enabled: true },
      smoothScrolling: true,
      cursorBlinking: "smooth",
    });
    state.deco = state.editor.createDecorationsCollection([]);
    state.editor.onDidChangeCursorPosition(updateStatus);
    state.editor.onDidChangeCursorSelection(updateStatus);
    wireUi();
    setSidebarOpen(state.sidebarOpen);
    updateStatus();

    const urlFile = new URLSearchParams(location.search).get("file") || "";
    const restoreTabs = Array.isArray(prefs.tabs) ? prefs.tabs.filter(Boolean) : [];
    for (const p of restoreTabs) {
      if (p !== urlFile) await openFile(p);
    }
    if (urlFile) {
      await openFile(urlFile);
    } else if (prefs.activePath && state.tabs.some((t) => t.path === prefs.activePath)) {
      activateTab(prefs.activePath);
    }
    if (state.activePath) {
      await refreshGit();
      scopeRootToFile(state.activePath, true);
    } else if (prefs.root) {
      setRoot(prefs.root);
    } else if (state.home) {
      setRoot(state.home);
    }
    if (!state.tabs.length) openPalette("quick");

    window.addEventListener("focus", () => { refreshGit(); refreshTheme(); checkDiskChange(); });
    fetch("/api/timing?ms=" + Math.round(performance.now()));
    setInterval(async () => {
      const r = await fetch("/api/open").then((x) => x.json()).catch(() => ({}));
      if (r.path) openFile(r.path);
    }, 1000);
    setInterval(() => { if (!document.hidden) checkDiskChange(); }, 2000);
  });
})();
