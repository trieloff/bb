import { hear } from "./stand-in-pending.mjs";
import { addFolder } from "./stand-in-folders.mjs";

const PERSONAL = "proj_personal";
const DAY = 24 * 60 * 60 * 1000;

const extra = [
  ["proj_garden", "Garden planner", "https://github.com/example/garden.git", 3],
  ["proj_kites", "Kites", null, 40],
  ["proj_blog", "Old blog", "https://github.com/example/blog.git", 90],
];
let added = [];
const named = new Map();

export function restoreProjects() {
  added = [];
}

const project = (template, id, name, gitRemoteUrl, createdAt) => ({
  ...template,
  id,
  name,
  gitRemoteUrl,
  createdAt,
  threads: [],
});

export function withProjects(bootstrap) {
  const [template] = bootstrap.projects;
  bootstrap.projects.push(
    ...extra.map(([id, name, remote, days]) =>
      project(template, id, name, remote, Date.now() - days * DAY),
    ),
    ...added.map(({ id, name, createdAt }) =>
      project(template, id, name, null, createdAt),
    ),
  );
  for (const { id, name } of bootstrap.projects) named.set(id, name);
  return bootstrap;
}

export const projectAnswers = {
  listProjectStates: () => ({
    projects: extra.map(([projectId]) => ({
      projectId,
      archivedThreadUsedAt: null,
      isArchived: projectId === "proj_blog",
    })),
  }),
  coordinatorSetup: ({ projectId }) => ({
    title: `${named.get(projectId)} Coordinator`,
    brief: `You look after ${named.get(projectId)}.`,
    coordinators: projectId === PERSONAL ? ["thr_other"] : [],
  }),
  startCoordinator({ threadId }) {
    hear({ coordinator: threadId });
    return { ok: true, hasCheck: true };
  },
};

const repositories = [
  { path: "/home/dev/storefront", name: "storefront", projectId: null },
  {
    path: "/home/dev/demo-app",
    name: "demo-app",
    projectId: "proj_demo00000001",
  },
];

export function projectAnswer(method, path, body) {
  if (
    method === "GET" &&
    /^\/api\/v1\/hosts\/[^/]+\/discovered-repos$/u.test(path)
  )
    return [{ repos: repositories, truncated: false, unreadableCount: 0 }];
  if (method !== "POST") return null;
  if (path === "/api/v1/files/mkdir") {
    addFolder(JSON.parse(body).path);
    return [{ ok: true }];
  }
  if (path === "/api/v1/projects") {
    const { name, source } = JSON.parse(body);
    const id = `proj_added${added.length + 1}`;
    added.push({ id, name, createdAt: Date.now() });
    hear({ added: name, path: source.path });
    return [{ id, name }, 201];
  }
  return null;
}

export const isAboutProjects = (method, path) =>
  method === "GET"
    ? path.endsWith("/discovered-repos")
    : method === "POST" && /^\/api\/v1\/(projects|files\/mkdir)$/u.test(path);
