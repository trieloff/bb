import { surfaceFiles } from "./stand-in-surfaces.mjs";

const ROOT = "/home/dev/demo-app";
const HOST = "host_studio";

const theme = `import { useEffect, useState } from "react";

const KEY = "theme";

export type Theme = "light" | "dark";

export function useTheme() {
  const [theme, setTheme] = useState<Theme>(() => read() ?? system());

  useEffect(() => {
    document.documentElement.dataset.theme = theme;
    localStorage.setItem(KEY, theme);
  }, [theme]);

  return { theme, toggle: () => setTheme(theme === "dark" ? "light" : "dark") };
}

function read(): Theme | null {
  const kept = localStorage.getItem(KEY);
  return kept === "light" || kept === "dark" ? kept : null;
}

function system(): Theme {
  return matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
}
`;

const themePatch = `diff --git a/src/theme.ts b/src/theme.ts
index 1f2e3d4..5a6b7c8 100644
--- a/src/theme.ts
+++ b/src/theme.ts
@@ -6,9 +6,14 @@ export type Theme = "light" | "dark";
 
 /** Follows the system until someone chooses. */
 export function useTheme() {
-  const [theme, setTheme] = useState<Theme>("light");
+  const [theme, setTheme] = useState<Theme>(() => read() ?? system());
+
+  useEffect(() => {
+    document.documentElement.dataset.theme = theme;
+    localStorage.setItem(KEY, theme);
+  }, [theme]);
 
-  return { theme };
+  return { theme, toggle: () => setTheme(theme === "dark" ? "light" : "dark") };
 }
 
 function read(): Theme | null {
@@ -18,3 +23,3 @@ function read(): Theme | null {
 function system(): Theme {
-  return "light";
+  return matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
 }
`;

const css = `:root {
  --ground: #ffffff;
  --words: #1c1c1e;
}

[data-theme="dark"] {
  --ground: #101014;
  --words: #f2f2f7;
}
`;

const guide = `---
title: Dark mode
status: draft
---

# Dark mode

The toggle is in the **settings screen**, under *Appearance*. See [the tokens](#tokens) and [the report](contrast.html).

![The toggle](toggle.png)

1. Follow the system by default
2. Remember what was chosen
3. Change the colors at once

\`\`\`ts
// Follows the system until someone chooses.
const [theme, setTheme] = useState<Theme>(() => read() ?? system());
\`\`\`

## Tokens

| Token | Light | Dark |
| --- | --- | --- |
| Ground | #ffffff | #101014 |
| Words | #1c1c1e | #f2f2f7 |

See [the hook](../src/theme.ts#L10) for how it works.
`;

const report = `<!doctype html>
<html lang="en">
  <head>
    <title>Contrast report</title>
    <link rel="stylesheet" href="contrast.css">
    <script type="module" src="contrast.js"></script>
  </head>
  <body>
    <h1>Contrast report</h1>
    <p id="result">Not measured yet</p>
    <img src="toggle.png" alt="The toggle">
    <p><a href="dark-mode.md">Read the guide</a></p>
  </body>
</html>
`;

const reportStyle = `body {
  margin: 0;
  padding: 32px;
  font: 18px/1.5 ui-rounded, system-ui;
  color: #1c1c1e;
  background: linear-gradient(#fdf6e3, #f5e2c0);
}
img { width: 96px; border-radius: 24px; image-rendering: pixelated; }
`;

const reportScript = `const [light, dark] = [16.1, 14.9];
document.querySelector("#result").textContent = \`Light \${light}, dark \${dark}\`;
`;

const pdf = (() => {
  const words = "BT /F1 24 Tf 60 700 Td (Contrast report) Tj ET";
  const parts = [
    "<< /Type /Catalog /Pages 2 0 R >>",
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
    `<< /Length ${words.length} >>\nstream\n${words}\nendstream`,
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
  ];
  let file = "%PDF-1.4\n%\u0000\n";
  const places = parts.map((part, index) => {
    const place = file.length;
    file += `${index + 1} 0 obj\n${part}\nendobj\n`;
    return String(place).padStart(10, "0");
  });
  const start = file.length;
  file += `xref\n0 ${parts.length + 1}\n0000000000 65535 f \n`;
  file += places.map((place) => `${place} 00000 n \n`).join("");
  return `${file}trailer\n<< /Size ${parts.length + 1} /Root 1 0 R >>\nstartxref\n${start}\n%%EOF\n`;
})();

const picture = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFklEQVR4nGNgYGD4z4AH/P//H58CAKYvA/3l5CkZAAAAAElFTkSuQmCC",
  "base64",
);

const files = {
  "src/theme.ts": theme,
  "src/theme.css": css,
  "src/theme/dark.css": css,
  "docs/dark-mode.md": guide,
  "docs/contrast.pdf": pdf,
  "docs/contrast.html": report,
  "docs/contrast.css": reportStyle,
  "docs/contrast.js": reportScript,
  "docs/toggle.png": picture,
  "package.json": '{\n  "name": "demo-app",\n  "version": "1.4.0"\n}\n',
};
const stored = { "plan.md": "# Plan\n\n- [x] Colors\n- [ ] Settings screen\n" };

const changed = [
  ["src/theme.ts", "modified", 8, 3, "auto"],
  ["src/theme.css", "added", 9, 0, "auto"],
  ["docs/toggle.png", "added", 0, 0, "auto"],
  ["src/colors.js", "deleted", 0, 41, "auto"],
  ["pnpm-lock.yaml", "modified", 2140, 1986, "too_large"],
];

const patchOf = (path) => {
  if (path === "src/theme.ts") return themePatch;
  const lines = (files[path] ?? "module.exports = {};\n").trimEnd().split("\n");
  const [sign, place] =
    path === "src/colors.js"
      ? ["-", `-1,${lines.length} +0,0`]
      : ["+", `-0,0 +1,${lines.length}`];
  return `diff --git a/${path} b/${path}\n--- a/${path}\n+++ b/${path}\n@@ ${place} @@\n${lines.map((line) => sign + line).join("\n")}\n`;
};

export const gitAnswers = {
  files: ({ environmentId }) => ({
    outcome: "available",
    files: changed.map(
      ([path, changeKind, additions, deletions, loadMode]) => ({
        path,
        previousPath: null,
        changeKind,
        additions,
        deletions,
        binary: path.endsWith(".png"),
        origin: "tracked",
        loadMode,
        revision: `${environmentId}:${path}`,
      }),
    ),
    truncated: false,
    shortstat: "",
    mergeBaseRef: "5a6b7c8",
    initialPatches: [],
    repos: [],
  }),
  patches: ({ keys }) =>
    Object.fromEntries(
      keys.map((key) => {
        const path = JSON.parse(key)[3];
        const patch = { path, patch: patchOf(path), truncated: false };
        return [key, { outcome: "available", patch }];
      }),
    ),
};

const TOGGLE = "thr_demo00000001";
const fixed = (pluginId, tabId) => ({
  id: `plugin-fixed:${pluginId}:${tabId}`,
  kind: "plugin-fixed",
  pluginId,
  tabId,
});
const fileTab = (thread, path) => ({
  id: `workspace-file-preview:${encodeURIComponent(path)}:env_${thread}`,
  kind: "workspace-file-preview",
  environmentId: `env_${thread}`,
  projectId: null,
  path,
  source: { kind: "working-tree" },
  statusLabel: null,
  lineRange: null,
});

let tabs = new Map();
export function restoreSide() {
  const first = [
    fixed("bb--core", "info"),
    fixed("bb--git", "diff"),
    fileTab(TOGGLE, "docs/dark-mode.md"),
    fileTab(TOGGLE, "src/theme.ts"),
  ];
  tabs = new Map([[TOGGLE, { revision: 3, tabs: first }]]);
}
restoreSide();

const tabsOf = (thread) => tabs.get(thread) ?? { revision: 0, tabs: [] };

export function openElsewhere(thread, path) {
  const now = tabsOf(thread);
  tabs.set(thread, {
    revision: now.revision + 1,
    tabs: [...now.tabs, fileTab(thread, path)],
  });
}

export function changeTabs(thread, { expectedRevision, tabs: next }) {
  const now = tabsOf(thread);
  if (expectedRevision !== now.revision)
    return [{ code: "thread_tabs_conflict", message: "Tabs changed" }, 409];
  tabs.set(thread, { revision: now.revision + 1, tabs: next });
  return [tabsOf(thread), 200];
}

const missing = [{ code: "not_found", message: "Not found" }, 404];

export function besideThread(path, params) {
  const own = /^\/api\/v1\/threads\/([^/]+)\/tabs$/.exec(path);
  if (own) return [tabsOf(own[1]), 200];
  if (/^\/api\/v1\/threads\/[^/]+\/thread-storage\/files$/.test(path)) {
    const names = Object.keys(stored).map((name) => ({ path: name, name }));
    return [{ files: names, truncated: false, storageRootPath: "/home" }, 200];
  }
  const file =
    /^\/api\/v1\/(?:environments\/[^/]+|threads\/[^/]+\/(thread-storage))\/files\/(.+)$/.exec(
      path,
    );
  if (file) {
    const place = file[1] ? { ...stored, ...surfaceFiles } : files;
    const content = place[decodeURIComponent(file[2])];
    return content === undefined ? missing : [Buffer.from(content), 200];
  }
  if (/^\/api\/v1\/environments\/[^/]+\/paths$/.test(path)) {
    const words = params.get("query")?.toLowerCase() ?? "";
    const paths = Object.keys(files)
      .filter((name) => name.toLowerCase().includes(words))
      .map((name) => ({
        kind: "file",
        path: name,
        name: name.split("/").at(-1),
        folderPath: null,
        score: 1,
        positions: [],
      }));
    return [{ paths, truncated: false }, 200];
  }
  if (path === `/api/v1/hosts/${HOST}/directory`)
    return params.get("path")?.startsWith(ROOT) ? listing(params) : null;
  return null;
}

function listing(params) {
  const directory = params.get("path") ?? ROOT;
  const inside = Object.keys(files)
    .map((name) => `${ROOT}/${name}`)
    .filter((name) => name.startsWith(`${directory}/`))
    .map((name) => name.slice(directory.length + 1).split("/"));
  const names = new Map(
    inside.map(([name, ...rest]) => [
      name,
      rest.length > 0 ? "directory" : "file",
    ]),
  );
  const entries = [...names]
    .map(([name, kind]) => ({ kind, name, path: `${directory}/${name}` }))
    .sort(
      (a, b) => a.kind.localeCompare(b.kind) || a.name.localeCompare(b.name),
    );
  return [{ directory, parent: null, entries, roots: ["/"] }, 200];
}

export const place = { path: ROOT };
