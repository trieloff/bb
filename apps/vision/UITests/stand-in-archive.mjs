const archived = new Set();
const withoutPlace = new Set();

export const ARCHIVED = ["archived-changed"];
export const MOVED = ["environment-changed"];

export function restoreArchive() {
  archived.clear();
  withoutPlace.clear();
}

export function setArchived(id, isArchived) {
  if (isArchived) archived.add(id);
  else archived.delete(id);
}

export function loseEnvironment(id) {
  setArchived(id, true);
  setPlace(id, false);
}

export function setPlace(id, isThere) {
  if (isThere) withoutPlace.delete(id);
  else withoutPlace.add(id);
}

export function lostEnvironment(path) {
  const id = /^\/api\/v1\/environments\/env_(\w+)$/.exec(path)?.[1];
  if (!withoutPlace.has(id)) return null;
  return {
    id: `env_${id}`,
    name: null,
    projectId: "proj_demo00000001",
    hostId: "host_studio",
    path: null,
    additionalPaths: [],
    isGitRepo: true,
    isWorktree: true,
    branchName: null,
    baseBranch: null,
    defaultBranch: "main",
    mergeBaseBranch: null,
    status: "destroyed",
    statusMessage: null,
    environmentProviderId: null,
    lifecycle: { phase: "destroyed", retireAt: null, teardown: null },
    hostLifecycle: "active",
    environmentProviderSelection: null,
    environmentProviderInstanceKey: null,
    managed: true,
    heldBy: null,
    workspaceProvisionType: null,
    createdAt: 0,
    updatedAt: Date.now(),
  };
}

export function withArchived(value) {
  if (Array.isArray(value)) return value.map(withArchived);
  if (value === null || typeof value !== "object") return value;
  const changes = {
    archivedAt: archived.has(value.id) && value.createdAt,
    environmentId: withoutPlace.has(value.id) && `env_${value.id}`,
  };
  const entries = Object.entries(value).map(([key, inner]) => [
    key,
    changes[key] || withArchived(inner),
  ]);
  return Object.fromEntries(entries);
}
