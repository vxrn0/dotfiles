// Theme, language detection, formatting helpers, and toast notifications for Monaco.
window.MonacoHelpers = (() => {
  const LANGS = {
    js: "javascript", mjs: "javascript", cjs: "javascript", jsx: "javascript",
    ts: "typescript", mts: "typescript", cts: "typescript", tsx: "typescript",
    json: "json", jsonc: "json", html: "html", htm: "html", xml: "xml", svg: "xml",
    css: "css", scss: "scss", less: "less", md: "markdown", markdown: "markdown",
    py: "python", lua: "lua", qml: "javascript", nix: "ini", sql: "sql",
    sh: "shell", bash: "shell", zsh: "shell", fish: "shell",
    c: "c", h: "c", cpp: "cpp", hpp: "cpp", cc: "cpp", rs: "rust", go: "go",
    yaml: "yaml", yml: "yaml", toml: "ini", conf: "ini", ini: "ini", env: "ini",
    dockerfile: "dockerfile", makefile: "plaintext",
  };

  const detectLang = (p) => {
    const base = (p.split("/").pop() || "").toLowerCase();
    if (base === "dockerfile") return "dockerfile";
    if (base.startsWith(".env")) return "ini";
    const ext = base.includes(".") ? base.split(".").pop() : "";
    return LANGS[ext] || "plaintext";
  };

  const formatBytes = (n) => {
    if (!Number.isFinite(n) || n < 0) return "";
    if (n < 1024) return n + " B";
    if (n < 1024 * 1024) return (n / 1024).toFixed(1) + " KB";
    return (n / (1024 * 1024)).toFixed(1) + " MB";
  };

  const basename = (p) => (p ? p.replace(/\/+$/, "").split("/").pop() || p : "");
  const dirname = (p) => {
    if (!p) return "/";
    const idx = p.replace(/\/+$/, "").lastIndexOf("/");
    return idx <= 0 ? "/" : p.slice(0, idx);
  };
  const relPath = (p, root) => (root && p.startsWith(root + "/") ? p.slice(root.length + 1) : p);

  const isLight = (hex) => {
    const s = hex.replace("#", "");
    const r = parseInt(s.slice(0, 2), 16), g = parseInt(s.slice(2, 4), 16), b = parseInt(s.slice(4, 6), 16);
    return (0.299 * r + 0.587 * g + 0.114 * b) / 255 > 0.5;
  };
  const alpha = (hex, a) => hex.slice(0, 7) + Math.round(a * 255).toString(16).padStart(2, "0");
  const tok = (hex) => hex.replace(/^#/, "");

  function applyCssColors(c) {
    const s = document.documentElement.style;
    const vars = {
      "--bg": c.surface,
      "--surface": c.surface,
      "--surface-low": c.surface_container_low || c.surface_container,
      "--surface-container": c.surface_container,
      "--surface-high": c.surface_container_high,
      "--surface-highest": c.surface_container_highest || c.surface_container_high,
      "--panel": c.surface_container,
      "--panel-alt": c.surface_container_low || c.surface_container,
      "--panel-hover": c.surface_container_high,
      "--border": c.outline_variant,
      "--outline": c.outline,
      "--outline-variant": c.outline_variant,
      "--fg": c.on_surface,
      "--muted": c.on_surface_variant,
      "--dim": c.outline,
      "--accent": c.primary,
      "--on-primary": c.on_primary,
      "--primary-container": c.primary_container,
      "--on-primary-container": c.on_primary_container,
      "--secondary": c.secondary,
      "--secondary-container": c.secondary_container,
      "--on-secondary-container": c.on_secondary_container,
      "--tertiary": c.tertiary,
      "--on-tertiary-container": c.on_tertiary_container,
      "--error": c.error,
      "--error-container": c.error_container,
      "--on-error-container": c.on_error_container,
      "--inverse-surface": c.inverse_surface,
      "--inverse-on-surface": c.inverse_on_surface,
      "--accent-bg": c.primary ? alpha(c.primary, 0.14) : "",
      "--input-bg": c.surface_container_high,
      "--input-border": c.primary,
      "--added": c.tertiary,
      "--removed": c.error,
      "--warn": c.secondary,
    };
    for (const [k, v] of Object.entries(vars)) if (v) s.setProperty(k, v);
  }

  function applyMonacoTheme(c) {
    if (!window.monaco || !c) return "vs-dark";
    const bg = c.surface || "#1e1e1e";
    monaco.editor.defineTheme("matugen", {
      base: isLight(bg) ? "vs" : "vs-dark",
      inherit: true,
      rules: [
        { token: "", foreground: tok(c.on_surface), background: tok(bg) },
        { token: "comment", foreground: tok(c.outline), fontStyle: "italic" },
        { token: "keyword", foreground: tok(c.primary) },
        { token: "operator", foreground: tok(c.on_surface_variant) },
        { token: "delimiter", foreground: tok(c.on_surface_variant) },
        { token: "string", foreground: tok(c.tertiary) },
        { token: "string.key.json", foreground: tok(c.primary) },
        { token: "string.value.json", foreground: tok(c.tertiary) },
        { token: "number", foreground: tok(c.on_tertiary_container) },
        { token: "constant", foreground: tok(c.on_tertiary_container) },
        { token: "regexp", foreground: tok(c.tertiary) },
        { token: "type", foreground: tok(c.secondary) },
        { token: "class", foreground: tok(c.secondary) },
        { token: "namespace", foreground: tok(c.secondary) },
        { token: "function", foreground: tok(c.on_primary_container) },
        { token: "tag", foreground: tok(c.primary) },
        { token: "attribute.name", foreground: tok(c.secondary) },
        { token: "attribute.value", foreground: tok(c.tertiary) },
        { token: "metatag", foreground: tok(c.primary) },
        { token: "invalid", foreground: tok(c.error) },
      ],
      colors: {
        "editor.background": bg,
        "editor.foreground": c.on_surface,
        "editorLineNumber.foreground": c.outline,
        "editorLineNumber.activeForeground": c.primary,
        "editorCursor.foreground": c.primary,
        "editor.selectionBackground": alpha(c.primary, 0.25),
        "editor.inactiveSelectionBackground": alpha(c.primary, 0.14),
        "editor.selectionHighlightBackground": alpha(c.secondary, 0.18),
        "editor.wordHighlightBackground": alpha(c.secondary, 0.18),
        "editor.wordHighlightStrongBackground": alpha(c.primary, 0.24),
        "editor.findMatchBackground": alpha(c.tertiary, 0.35),
        "editor.findMatchHighlightBackground": alpha(c.tertiary, 0.18),
        "editor.lineHighlightBackground": alpha(c.surface_container_highest, 0.4),
        "editorGutter.background": bg,
        "editorIndentGuide.background1": alpha(c.outline_variant, 0.45),
        "editorIndentGuide.activeBackground1": c.outline,
        "editorBracketMatch.background": alpha(c.primary, 0.22),
        "editorBracketMatch.border": c.primary,
        "editorWidget.background": c.surface_container,
        "editorWidget.foreground": c.on_surface,
        "editorWidget.border": c.outline_variant,
        "editorSuggestWidget.background": c.surface_container,
        "editorSuggestWidget.border": c.outline_variant,
        "editorSuggestWidget.foreground": c.on_surface,
        "editorSuggestWidget.selectedBackground": c.primary_container,
        "editorSuggestWidget.selectedForeground": c.on_primary_container,
        "editorSuggestWidget.highlightForeground": c.primary,
        "editorHoverWidget.background": c.surface_container,
        "editorHoverWidget.border": c.outline_variant,
        "input.background": c.surface_container_high,
        "input.foreground": c.on_surface,
        "input.border": c.outline_variant,
        "focusBorder": c.primary,
        "list.hoverBackground": c.surface_container_high,
        "list.activeSelectionBackground": c.primary_container,
        "list.activeSelectionForeground": c.on_primary_container,
        "scrollbarSlider.background": alpha(c.outline, 0.25),
        "scrollbarSlider.hoverBackground": alpha(c.outline, 0.45),
        "scrollbarSlider.activeBackground": alpha(c.primary, 0.55),
        "minimap.background": bg,
        "editorOverviewRuler.border": c.outline_variant,
        "diffEditor.insertedTextBackground": alpha(c.tertiary, 0.18),
        "diffEditor.removedTextBackground": alpha(c.error, 0.18),
      },
    });
    monaco.editor.setTheme("matugen");
    return "matugen";
  }

  function toast(msg, kind = "info", ms = 2800) {
    const host = document.getElementById("toasts");
    if (!host) return;
    const el = document.createElement("div");
    el.className = "toast " + kind;
    el.textContent = msg;
    host.appendChild(el);
    setTimeout(() => {
      el.classList.add("out");
      setTimeout(() => el.remove(), 200);
    }, ms);
  }

  function fuzzyScore(text, query) {
    if (!query) return 1;
    const t = text.toLowerCase(), q = query.toLowerCase();
    const idx = t.indexOf(q);
    if (idx !== -1) return 1000 - idx - (t.length - q.length) * 0.1;
    let ti = 0, score = 0, prev = -1;
    for (let qi = 0; qi < q.length; qi++) {
      const found = t.indexOf(q[qi], ti);
      if (found === -1) return 0;
      score += found === prev + 1 ? 10 : 1;
      if (found === 0 || "/_-.".includes(t[found - 1])) score += 5;
      prev = found;
      ti = found + 1;
    }
    return score - t.length * 0.05;
  }

  return { detectLang, formatBytes, basename, dirname, relPath, applyCssColors, applyMonacoTheme, toast, fuzzyScore };
})();
