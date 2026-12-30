import {
  GIT_WORKTREE_ENVIRONMENT_PROVIDER_ID,
  PERSONAL_WORKSPACE_ENVIRONMENT_PROVIDER_ID,
  PROJECT_CHECKOUT_ENVIRONMENT_PROVIDER_ID,
} from "@bb/client-core";
import {
  findLocalPathProjectSourceForHost,
  PERSONAL_PROJECT_ID,
  type Host,
} from "@bb/domain";
import type {
  CreateThreadRequest,
  ProjectWithThreadsResponse,
  SidebarBootstrapResponse,
  SystemEnvironmentProvider,
} from "@bb/server-contract";
import type { DisplayOption } from "./prompt.js";

const REUSE = "reuse";

interface PlacesQuestion {
  projectId: string;
  bootstrap: SidebarBootstrapResponse;
  providers: SystemEnvironmentProvider[];
  hosts: Host[];
  primaryHostId: string | null;
  isWithoutPlace: boolean;
  chosen: {
    place?: string;
    hostId?: string;
    branch?: string;
    environmentId?: string;
  };
}

export interface DisplayPlaces {
  place: string | null;
  places: DisplayOption[];
  machine: string | null;
  machines: DisplayOption[];
  worktree: string | null;
  worktrees: DisplayOption[];
  hasBranch: boolean;
  environment: string | null;
}

function fits(
  provider: SystemEnvironmentProvider,
  project: ProjectWithThreadsResponse | undefined,
): boolean {
  const { machineProviderId, requires, inputs } = provider;
  if (machineProviderId !== null) return false;
  const isOwn = provider.id === GIT_WORKTREE_ENVIRONMENT_PROVIDER_ID;
  if (inputs !== null && !provider.acceptsEmptyInputs && !isOwn) return false;
  if (project === undefined || project.id === PERSONAL_PROJECT_ID) {
    return !requires.projectCheckout && !requires.gitRemote;
  }
  return (
    !requires.projectless &&
    (!requires.gitRemote || project.gitRemoteUrl !== null)
  );
}

function hostsFor(
  provider: SystemEnvironmentProvider,
  { hosts }: PlacesQuestion,
  project: ProjectWithThreadsResponse | undefined,
): Host[] {
  const { projectCheckout, gitCheckout } = provider.requires;
  return hosts.filter(
    (host) =>
      host.type === "persistent" &&
      (!(projectCheckout || gitCheckout) ||
        findLocalPathProjectSourceForHost(project?.sources ?? [], host.id) !==
          undefined),
  );
}

function worktreesOf(
  project: ProjectWithThreadsResponse | undefined,
  hosts: Host[],
): DisplayOption[] {
  const latest = [...(project?.threads ?? [])].sort(
    (left, right) => right.latestAttentionAt - left.latestAttentionAt,
  );
  const names = new Map(hosts.map(({ id, name }) => [id, name]));
  const found = new Map<string, DisplayOption>();
  for (const thread of latest) {
    const id = thread.environmentId;
    if (id === null || found.has(id)) continue;
    const machine =
      hosts.length > 1 ? names.get(thread.environmentHostId ?? "") : undefined;
    found.set(id, {
      id,
      title:
        thread.environmentName ??
        thread.environmentBranchName ??
        thread.title ??
        thread.titleFallback ??
        id,
      detail: machine ?? thread.title ?? thread.titleFallback ?? null,
      isDisabled: false,
    });
  }
  return [...found.values()];
}

export function describePlaces(json: string): string {
  const question = JSON.parse(json) as PlacesQuestion;
  const { bootstrap, chosen, primaryHostId, projectId } = question;
  const project = [...bootstrap.projects, bootstrap.personalProject].find(
    ({ id }) => id === projectId,
  );
  const providers = question.providers
    .filter((provider) => fits(provider, project))
    .map((provider) => ({
      provider,
      hosts: hostsFor(provider, question, project),
    }))
    .filter(({ hosts }) => hosts.length > 0);
  const worktrees = worktreesOf(project, question.hosts);
  const usual =
    projectId === PERSONAL_PROJECT_ID
      ? PERSONAL_WORKSPACE_ENVIRONMENT_PROVIDER_ID
      : PROJECT_CHECKOUT_ENVIRONMENT_PROVIDER_ID;
  const byId = (id: string | undefined) =>
    providers.find(({ provider }) => provider.id === id);
  const canServe = ({ provider, hosts }: (typeof providers)[number]) =>
    hosts.some(
      ({ id }) => provider.machineAvailability[id]?.status !== "unavailable",
    );
  const reuses = chosen.place === REUSE && worktrees.length > 0;
  const current = reuses
    ? undefined
    : ([byId(chosen.place), byId(usual)].find(
        (place) => place !== undefined && canServe(place),
      ) ??
      byId(chosen.place) ??
      byId(usual) ??
      providers[0]);

  const reasonAgainst = (host: Host): string | null => {
    const availability = current?.provider.machineAvailability[host.id];
    if (availability?.status === "unavailable") return availability.message;
    return host.status === "connected" ? null : "Offline";
  };
  const machines = (current?.hosts ?? []).map((host): DisplayOption => {
    const reason = reasonAgainst(host);
    return {
      id: host.id,
      title: host.name,
      detail: reason,
      isDisabled: reason !== null && reason !== "Offline",
    };
  });
  const usable = machines.filter(({ isDisabled }) => !isDisabled);
  const machine =
    usable.find(({ id }) => id === chosen.hostId) ??
    usable.find(({ id }) => id === primaryHostId) ??
    usable[0];
  const worktree = reuses
    ? (worktrees.find(({ id }) => id === chosen.environmentId) ?? worktrees[0])
    : undefined;
  const hasBranch =
    current?.provider.id === GIT_WORKTREE_ENVIRONMENT_PROVIDER_ID;

  const environmentOf = (): CreateThreadRequest["environment"] | null => {
    if (question.isWithoutPlace) return { type: "project-default" };
    if (worktree !== undefined) {
      return { type: "reuse", environmentId: worktree.id };
    }
    if (current === undefined || machine === undefined) return null;
    return {
      type: "provider",
      environmentProviderId: current.provider.id,
      machine: { type: "existing", hostId: machine.id },
      inputs: hasBranch
        ? {
            branch:
              chosen.branch === undefined
                ? { kind: "default" }
                : { kind: "named", name: chosen.branch },
            folders: [],
          }
        : current.provider.inputs === null
          ? null
          : {},
    };
  };

  const environment = environmentOf();
  const described: DisplayPlaces = {
    place: question.isWithoutPlace
      ? null
      : reuses
        ? REUSE
        : (current?.provider.id ?? null),
    places: question.isWithoutPlace
      ? []
      : [
          ...providers.map(({ provider }): DisplayOption => ({
            id: provider.id,
            title: provider.displayName,
            detail: null,
            isDisabled: false,
          })),
          ...(worktrees.length === 0
            ? []
            : [
                {
                  id: REUSE,
                  title: "Where a thread was",
                  detail: null,
                  isDisabled: false,
                },
              ]),
        ],
    machine: machine?.id ?? null,
    machines: question.isWithoutPlace ? [] : machines,
    worktree: worktree?.id ?? null,
    worktrees: reuses && !question.isWithoutPlace ? worktrees : [],
    hasBranch: hasBranch && !question.isWithoutPlace,
    environment: environment === null ? null : JSON.stringify(environment),
  };
  return JSON.stringify(described);
}
