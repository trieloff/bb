import {
  buildProviderPromptActionProps,
  compareCodepoint,
  filterCommandSuggestions,
  groupCommandSuggestions,
  mentionIdentityMatchRank,
  orderCommandSuggestions,
  orderMentionCandidates,
  pathMentionResource,
  promptMentionIconName,
  serializedTextForPromptMentionResource,
  toProviderCommandSuggestion,
  type MentionCandidate,
  type PromptMentionSuggestion,
  type ProviderCommandSuggestion,
} from "@bb/client-core";
import { fuzzyMatchText } from "@bb/fuzzy-match";
import { PERSONAL_PROJECT_ID, type PromptMentionResource } from "@bb/domain";
import type {
  ProviderCommand,
  SidebarBootstrapResponse,
  SystemExecutionOptionsResponse,
  WorkspacePathEntry,
  WorkspaceSearchPathEntry,
} from "@bb/server-contract";

const MOST = 8;

export interface DisplaySuggestion {
  id: string;
  title: string;
  detail: string | null;
  icon: string;
  text: string;
  resource: string;
  submits: boolean;
}

export interface DisplaySuggestions {
  title: string;
  items: DisplaySuggestion[];
}

interface Known {
  threads: SidebarBootstrapResponse["projects"][number]["threads"];
  projects: { id: string; name: string }[];
  sections: { id: string; name: string }[];
}

const known = new Map<string, Known>();

export function learnThreads(server: string, json: string): void {
  const answer = JSON.parse(json) as SidebarBootstrapResponse;
  const projects = [...answer.projects, answer.personalProject];
  known.set(server, {
    threads: projects.flatMap(({ threads }) => threads),
    projects: projects.map(({ id, name }) => ({ id, name })),
    sections: answer.sections.map(({ id, name }) => ({ id, name })),
  });
}

interface PluginGroup {
  pluginId: string;
  providerId: string;
  label: string;
  items: {
    itemId: string;
    title: string;
    subtitle: string | null;
    icon: string | null;
  }[];
}

interface MentionQuestion {
  server: string;
  trigger: string;
  query: string;
  threadId: string | null;
  projectId: string | null;
  environmentId: string | null;
  attachments: { path: string; name: string; type: string }[];
  paths: WorkspaceSearchPathEntry[];
  storage: WorkspacePathEntry[];
  plugins: PluginGroup[];
}

type ThreadEntry = Known["threads"][number];

function threadTitle(thread: ThreadEntry): string {
  return thread.title?.trim() || thread.titleFallback?.trim() || thread.id;
}

function closeness(
  thread: ThreadEntry,
  current: ThreadEntry | undefined,
  question: MentionQuestion,
): number {
  const parent = current?.parentThreadId ?? null;
  if (thread.id === parent) return 0;
  if (thread.parentThreadId !== null) {
    if (thread.parentThreadId === question.threadId) return 0;
    if (thread.parentThreadId === parent) return 1;
  }
  const environment = question.environmentId ?? current?.environmentId ?? null;
  if (environment !== null && thread.environmentId === environment) return 2;
  return thread.projectId === question.projectId ? 3 : 4;
}

function threadCandidates(
  all: Known,
  question: MentionQuestion,
): MentionCandidate[] {
  const current = all.threads.find(({ id }) => id === question.threadId);
  const names = new Map(all.projects.map(({ id, name }) => [id, name]));
  const threads = all.threads.filter(
    ({ id, visibility }) => id !== question.threadId && visibility !== "hidden",
  );
  return fuzzyMatchText({
    items: threads,
    query: question.query,
    getText: threadTitle,
    getAliases: ({ id }) => [id],
    limit: threads.length,
  })
    .map(({ item, score }) => ({
      item,
      score,
      match: mentionIdentityMatchRank(
        [threadTitle(item), item.id],
        question.query,
      ),
      closeness: closeness(item, current, question),
    }))
    .sort(
      (left, right) =>
        left.match - right.match ||
        left.closeness - right.closeness ||
        right.score - left.score ||
        right.item.updatedAt - left.item.updatedAt ||
        compareCodepoint(left.item.id, right.item.id),
    )
    .slice(0, MOST)
    .map(({ item }): MentionCandidate => {
      const isElsewhere =
        item.projectId !== PERSONAL_PROJECT_ID &&
        item.projectId !== question.projectId;
      const project = isElsewhere ? names.get(item.projectId) : undefined;
      return {
        suggestion: {
          kind: "thread",
          path: `thread:${item.id}`,
          replacement: `thread:${item.id}`,
          projectId: item.projectId,
          ...(project === undefined ? {} : { projectName: project }),
          threadId: item.id,
          title: threadTitle(item),
          relation: null,
        },
        visibleTitle: threadTitle(item),
        identityTerms: [item.id],
        supportingTerms: project === undefined ? [] : [project],
        groupKey: "threads",
        groupLabel: "Threads",
      };
    });
}

function namedCandidates(
  candidates: Known["projects"],
  query: string,
  kind: "project" | "section",
): MentionCandidate[] {
  return fuzzyMatchText({
    items: candidates,
    query,
    getText: ({ id, name }) => name.trim() || id,
    getAliases: ({ id }) => [id],
    limit: candidates.length,
  })
    .sort(
      (left, right) =>
        right.score - left.score ||
        left.item.name.localeCompare(right.item.name) ||
        compareCodepoint(left.item.id, right.item.id),
    )
    .slice(0, MOST)
    .map(({ item }): MentionCandidate => {
      const name = item.name.trim() || item.id;
      const place = `${kind}:${item.id}`;
      const shared = { path: place, replacement: place, name };
      return {
        suggestion:
          kind === "project"
            ? { kind, projectId: item.id, ...shared }
            : { kind, sectionId: item.id, ...shared },
        visibleTitle: name,
        identityTerms: [item.id],
        supportingTerms: [],
        groupKey: `${kind}s`,
        groupLabel: kind === "project" ? "Projects" : "Sections",
      };
    });
}

function joined(folder: string | null, path: string): string {
  if (!folder) return path;
  const separator = folder.includes("\\") && !folder.includes("/") ? "\\" : "/";
  return `${folder.replace(/[\\/]+$/u, "")}${separator}${path}`;
}

function pathCandidates({
  paths,
  storage,
}: MentionQuestion): MentionCandidate[] {
  const seen = new Set<string>();
  const entries = [
    ...paths.map((entry) => ({
      entry,
      path: joined(entry.folderPath, entry.path),
      source: "workspace" as const,
    })),
    ...storage.map((entry) => ({
      entry,
      path: entry.path,
      source: "thread-storage" as const,
    })),
  ];
  return entries
    .filter(({ path, source }) => {
      const key = `${source}:${path}`;
      return !seen.has(key) && seen.add(key);
    })
    .map((candidate, index) => ({ ...candidate, index }))
    .sort(
      (left, right) =>
        right.entry.score - left.entry.score ||
        Number(left.source !== "workspace") -
          Number(right.source !== "workspace") ||
        Number(left.entry.kind !== "directory") -
          Number(right.entry.kind !== "directory") ||
        left.index - right.index,
    )
    .slice(0, MOST)
    .map(({ entry, path, source }): MentionCandidate => {
      const whole =
        entry.kind === "directory" && !path.endsWith("/") ? `${path}/` : path;
      const isStorage = source === "thread-storage";
      const replacement = isStorage ? `thread-storage:${whole}` : whole;
      return {
        suggestion: {
          kind: "path",
          source,
          entryKind: entry.kind,
          path,
          name: entry.name,
          replacement,
        },
        visibleTitle: entry.name,
        identityTerms: [path, replacement],
        supportingTerms: [],
        groupKey: `path:${source}`,
        groupLabel: isStorage ? "Thread storage" : "Folder",
      };
    });
}

function pluginCandidates({ plugins }: MentionQuestion): MentionCandidate[] {
  return plugins.flatMap(({ pluginId, providerId, label, items }) =>
    items.flatMap((item): MentionCandidate[] => {
      const title = item.title.trim();
      if (title === "") return [];
      return [
        {
          suggestion: {
            kind: "plugin",
            pluginId,
            providerId,
            itemId: item.itemId,
            providerLabel: label,
            title,
            subtitle: item.subtitle,
            icon: item.icon,
            replacement: title,
          },
          visibleTitle: title,
          identityTerms: [],
          supportingTerms: item.subtitle === null ? [] : [item.subtitle],
          groupKey: `plugin:${pluginId}:${providerId}`,
          groupLabel: label,
        },
      ];
    }),
  );
}

function resourceOf(
  suggestion: PromptMentionSuggestion,
): PromptMentionResource {
  switch (suggestion.kind) {
    case "path":
      return pathMentionResource(suggestion);
    case "thread":
      return {
        kind: "thread",
        threadId: suggestion.threadId,
        projectId: suggestion.projectId,
        label: suggestion.title?.trim() || suggestion.threadId,
      };
    case "project":
      return {
        kind: "project",
        projectId: suggestion.projectId,
        label: suggestion.name,
      };
    case "section":
      return {
        kind: "section",
        sectionId: suggestion.sectionId,
        label: suggestion.name,
      };
    case "plugin":
      return {
        kind: "plugin",
        pluginId: suggestion.pluginId,
        icon: suggestion.icon,
        itemId: suggestion.itemId.includes(":")
          ? suggestion.itemId
          : `${suggestion.providerId}:${suggestion.itemId}`,
        label: suggestion.title,
      };
  }
}

function detailOf(suggestion: PromptMentionSuggestion): string | null {
  switch (suggestion.kind) {
    case "path":
      return suggestion.path === suggestion.name ? null : suggestion.path;
    case "thread":
      return suggestion.projectName ?? null;
    case "plugin":
      return suggestion.subtitle;
    case "project":
    case "section":
      return null;
  }
}

function attached({
  attachments,
  query,
}: MentionQuestion): DisplaySuggestions[] {
  const wanted = query.toLowerCase();
  const items = attachments
    .filter(
      ({ name, type }) =>
        type !== "localImage" && name.toLowerCase().includes(wanted),
    )
    .map(({ path, name }): DisplaySuggestion => ({
      id: JSON.stringify(["attachment", path]),
      title: name,
      detail: null,
      icon: "Paperclip",
      text: `@${name}`,
      resource: JSON.stringify({ kind: "attachment", path, label: name }),
      submits: false,
    }));
  return items.length === 0 ? [] : [{ title: "Attachments", items }];
}

export function suggestMentions(json: string): string {
  const question = JSON.parse(json) as MentionQuestion;
  question.query = question.query.trim();
  const { query, trigger } = question;
  const all = known.get(question.server);
  const hasThreads = query !== "" && all !== undefined;
  const isUsual = trigger === "@";
  const threads =
    hasThreads && (isUsual || trigger === "#")
      ? threadCandidates(all, question)
      : [];
  const named =
    hasThreads && isUsual
      ? [
          ...namedCandidates(all.projects, query, "project"),
          ...namedCandidates(all.sections, query, "section"),
        ]
      : [];
  const paths = isUsual ? pathCandidates(question) : [];
  const { groups } = orderMentionCandidates(
    [
      ...(query.includes("/")
        ? [...paths, ...threads, ...named]
        : [...threads, ...named, ...paths]),
      ...pluginCandidates(question),
    ],
    query,
  );
  const shown = groups.map(({ label, suggestions }): DisplaySuggestions => ({
    title: label,
    items: suggestions.map((suggestion): DisplaySuggestion => {
      const resource = resourceOf(suggestion);
      return {
        id: JSON.stringify([suggestion.kind, suggestion.replacement]),
        title: resource.label,
        detail: detailOf(suggestion),
        icon: promptMentionIconName(resource),
        text:
          resource.kind === "plugin"
            ? resource.label.startsWith(trigger)
              ? resource.label
              : `${trigger}${resource.label}`
            : serializedTextForPromptMentionResource(resource),
        resource: JSON.stringify(resource),
        submits: false,
      };
    }),
  }));
  return JSON.stringify([...(isUsual ? attached(question) : []), ...shown]);
}

interface CommandQuestion {
  trigger: "/" | "$";
  query: string;
  isNew: boolean;
  commands: ProviderCommand[];
  options: Pick<SystemExecutionOptionsResponse, "providers"> | null;
  providerId: string | null;
}

export function suggestCommands(json: string): string {
  const { trigger, query, isNew, commands, options, providerId } = JSON.parse(
    json,
  ) as CommandQuestion;
  const provider = options?.providers.find(({ id }) => id === providerId);
  const own = buildProviderPromptActionProps(
    provider?.composerActions ?? [],
  ).promptActions.flatMap(({ command }): ProviderCommandSuggestion[] =>
    command?.trigger === trigger
      ? [
          {
            kind: "command",
            name: command.name,
            source: "command",
            origin: "user",
            description: null,
            argumentHint: null,
            submitOnSelect: false,
          },
        ]
      : [],
  );
  const found = commands
    .map(toProviderCommandSuggestion)
    .filter(
      ({ name, source, origin }) =>
        (trigger !== "$" || source === "skill") &&
        !(
          isNew &&
          source === "command" &&
          origin === "builtin" &&
          name === "compact"
        ),
    );
  const seen = new Set<string>();
  const merged = filterCommandSuggestions([...own, ...found], query).filter(
    ({ source, name }) => {
      const key = `${source}:${name}`;
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    },
  );
  const groups = groupCommandSuggestions(
    orderCommandSuggestions(merged, query),
  );
  return JSON.stringify(
    groups.map(({ label, suggestions }): DisplaySuggestions => ({
      title: label,
      items: suggestions.map((command): DisplaySuggestion => {
        const resource: PromptMentionResource = {
          kind: "command",
          trigger,
          name: command.name,
          source: command.source,
          origin: command.origin,
          label: command.name,
          argumentHint: command.argumentHint,
        };
        return {
          id: JSON.stringify([command.source, command.origin, command.name]),
          title: `${trigger}${command.name}`,
          detail: command.description ?? command.argumentHint,
          icon: promptMentionIconName(resource),
          text: serializedTextForPromptMentionResource(resource),
          resource: JSON.stringify(resource),
          submits: command.submitOnSelect,
        };
      }),
    })),
  );
}
