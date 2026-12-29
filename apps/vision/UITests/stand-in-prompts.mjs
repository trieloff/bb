import { hear } from "./stand-in-pending.mjs";

const HOST = "host_studio";
const BRANCHES = [
  "main",
  "dark-theme",
  "checkout-retries",
  "search-index",
  "release/7.2",
];

const place = (id, displayName, requires, rest = {}) => ({
  id,
  pluginId: null,
  displayName,
  machineProviderId: null,
  requires: {
    projectCheckout: false,
    gitCheckout: false,
    gitRemote: false,
    projectless: false,
    ...requires,
  },
  inputs: null,
  acceptsEmptyInputs: true,
  machineAvailability: {},
  ...rest,
});

const places = [
  place("project-checkout", "Working locally", { projectCheckout: true }),
  place(
    "git-worktree",
    "New worktree",
    { gitCheckout: true },
    { inputs: {}, acceptsEmptyInputs: false },
  ),
  place("personal-workspace", "No project folder", { projectless: true }),
];

const usual = {
  providerId: "codex",
  model: "gpt-5.6-luna",
  reasoningLevel: "high",
  permissionMode: "accept-edits",
  serviceTier: "default",
};

const files = new Map();
const past = [
  "Compare both themes page by page",
  "Which tokens does the header use?",
];

export function restorePrompts() {
  files.clear();
}

export function withCheckouts(bootstrap) {
  for (const project of bootstrap.projects) {
    project.sources = [
      {
        id: `src_${project.id}`,
        type: "local_path",
        hostId: HOST,
        path: "/demo",
      },
    ];
  }
  return bootstrap;
}

function branchesFor(searchParams) {
  const query = searchParams.get("query") ?? "";
  return { branches: BRANCHES.filter((name) => name.includes(query)) };
}

const history = past.map((text, index) => ({
  id: `past_${index}`,
  createdAt: index,
  input: [{ type: "text", text, mentions: [] }],
}));

function keep(body) {
  const text = body.toString("latin1");
  const [, name] = /name="file"; filename="([^"]*)"/u.exec(text);
  const [, mimeType] = /Content-Type: (\S+)/u.exec(text);
  const from = text.indexOf("\r\n\r\n") + 4;
  const content = body.subarray(from, text.lastIndexOf("\r\n--"));
  const path = `/kept/${files.size + 1}-${name}`;
  files.set(path, { mimeType, content });
  hear({ attached: name, bytes: content.length });
  const type = mimeType.startsWith("image/") ? "localImage" : "localFile";
  return { type, path, name, mimeType, sizeBytes: content.length };
}

export const keptFile = (path) => files.get(path);

export function promptAnswer(method, path, searchParams, body) {
  const [, area, id, rest = ""] =
    /^\/api\/v1\/(\w+)(?:\/([^/]+)(?:\/(.+))?)?$/u.exec(path) ?? [];
  if (method === "GET") {
    if (area === "system" && id === "environment-providers")
      return [{ providers: places }];
    if (area === "projects" && rest === "branches")
      return [branchesFor(searchParams)];
    if (rest === "prompt-history") return [history];
    if (id === "proj_personal") return [usual];
    return null;
  }
  if (method !== "POST") return null;
  if (area === "projects" && rest === "attachments") return [keep(body), 201];
  if (area === "threads" && id === undefined) {
    const { projectId, environment, input, title, permissionMode } = JSON.parse(
      body.toString(),
    );
    const text = input.map((piece) => piece.text ?? "").join("");
    hear({ began: text, projectId, environment, title, permissionMode });
    return [{ id: "thr_demo00000003", projectId: "proj_demo00000001" }, 201];
  }
  return null;
}

export const isPrompt = (method, path) =>
  method === "GET"
    ? /\/(environment-providers|branches|prompt-history)$/u.test(path) ||
      /\/proj_personal\/(new-thread-execution|default-execution-options)$/u.test(
        path,
      )
    : method === "POST" && /\/(attachments|v1\/threads)$/u.test(path);
