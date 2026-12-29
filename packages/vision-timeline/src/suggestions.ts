import {
  buildProviderPromptActionProps,
  compareCodepoint,
  groupCommandSuggestions,
  pathMentionResource,
  promptMentionIconName,
  serializedTextForPromptMentionResource,
  toProviderCommandSuggestion,
  type PromptMentionSuggestion,
  type ProviderCommandSuggestion,
} from "@bb/client-core";
import { PERSONAL_PROJECT_ID, type PromptMentionResource } from "@bb/domain";
import {
  providerCommandSectionRank,
  type ProviderCommand,
  type SidebarBootstrapResponse,
  type SystemExecutionOptionsResponse,
  type WorkspacePathEntry,
  type WorkspaceSearchPathEntry,
} from "@bb/server-contract";
import {
  BEGINS,
  EXACT,
  find,
  LETTERS,
  marksOf,
  MIDDLE,
  readQuery,
  readText,
  type Hit,
  type Query,
  type Text,
} from "./finding.js";

const MOST = 8;
const MOST_COORDINATORS = 3;
const LEAST_OF_AN_ID = 6;

export interface DisplaySuggestion {
  id: string;
  title: string;
  marks: [number, number][];
  detail: string | null;
  icon: string;
  text: string;
  resource: string;
  submits: boolean;
  isCoordinator: boolean;
  isArchived: boolean;
}

export interface DisplaySuggestions {
  title: string;
  items: DisplaySuggestion[];
}

export interface SuggestionAnswer {
  groups: DisplaySuggestions[];
  isLate: boolean;
}

type ThreadEntry =
  SidebarBootstrapResponse["projects"][number]["threads"][number];

interface KnownThread {
  thread: ThreadEntry;
  title: string;
  text: Text;
}

interface Named {
  id: string;
  name: string;
  text: Text;
  usedAt: number;
}

interface Known {
  threads: KnownThread[];
  archived: KnownThread[];
  projects: Map<string, Named>;
  sections: Named[];
}

const known = new Map<string, Known>();

function knownOf(server: string): Known {
  const all = known.get(server) ?? {
    threads: [],
    archived: [],
    projects: new Map(),
    sections: [],
  };
  known.set(server, all);
  return all;
}

function readThreads(threads: readonly ThreadEntry[]): KnownThread[] {
  return threads
    .filter(({ visibility }) => visibility !== "hidden")
    .map((thread) => {
      const title =
        thread.title?.trim() || thread.titleFallback?.trim() || thread.id;
      return { thread, title, text: readText(title) };
    });
}

function readName(id: string, given: string, usedAt: number): Named {
  const name = given.trim() || id;
  return { id, name, text: readText(name), usedAt };
}

export function learnThreads(server: string, json: string): void {
  const answer = JSON.parse(json) as SidebarBootstrapResponse;
  const projects = [...answer.projects, answer.personalProject];
  const all = knownOf(server);
  all.threads = readThreads(projects.flatMap(({ threads }) => threads));
  all.projects = new Map(
    projects.map(({ id, name, threads }) => [
      id,
      readName(id, name, Math.max(0, ...threads.map((one) => one.updatedAt))),
    ]),
  );
  all.sections = answer.sections.map(({ id, name }) => readName(id, name, 0));
}

export function learnArchived(server: string, json: string): void {
  knownOf(server).archived = readThreads(JSON.parse(json) as ThreadEntry[]);
}

export function archivedOf(server: string): readonly KnownThread[] {
  return knownOf(server).archived;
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

interface Finds {
  asked: string;
  paths: WorkspaceSearchPathEntry[];
  storage: WorkspacePathEntry[];
  plugins: PluginGroup[];
}

interface MentionQuestion {
  server: string;
  trigger: string;
  query: string;
  threadId: string | null;
  projectId: string | null;
  environmentId: string | null;
  attachments: { path: string; name: string; type: string }[];
  coordinators: string[];
  finds: Finds[];
  shown: string[];
  isAll: boolean;
}

interface Candidate extends Hit {
  isArchived?: boolean;
  id: string;
  item: () => Omit<DisplaySuggestion, "marks">;
  text: Text;
  group: string;
  label: string;
}

export function findId(id: string, { raw }: Query): Hit | null {
  if (raw.length < LEAST_OF_AN_ID || !id.toLowerCase().includes(raw)) {
    return null;
  }
  return { tier: raw === id.toLowerCase() ? EXACT : BEGINS, spans: [] };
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
  query: Query,
  forgives: boolean,
): Candidate[] {
  const active = new Set(all.threads.map(({ thread }) => thread.id));
  const threads = [
    ...all.threads,
    ...all.archived.filter(({ thread }) => !active.has(thread.id)),
  ];
  const current = threads.find(({ thread }) => thread.id === question.threadId);
  const coordinators = new Set(question.coordinators);
  return threads
    .flatMap((one) => {
      const { thread, text } = one;
      if (thread.id === question.threadId) return [];
      const project =
        thread.projectId === PERSONAL_PROJECT_ID
          ? undefined
          : all.projects.get(thread.projectId);
      const hit =
        findId(thread.id, query) ?? find(query, text, project?.text, forgives);
      if (hit === null) return [];
      const distance = closeness(thread, current?.thread, question);
      const isArchived = thread.archivedAt !== null;
      const isCoordinator = !isArchived && coordinators.has(thread.id);
      return [{ ...one, hit, distance, project, isArchived, isCoordinator }];
    })
    .sort(
      (left, right) =>
        Number(right.isCoordinator) - Number(left.isCoordinator) ||
        left.hit.tier - right.hit.tier ||
        left.distance - right.distance ||
        right.thread.updatedAt - left.thread.updatedAt ||
        compareCodepoint(left.thread.id, right.thread.id),
    )
    .map(({ thread, title, text, hit, project, isArchived, isCoordinator }) => {
      const detail =
        project === undefined || thread.projectId === question.projectId
          ? null
          : project.name;
      return {
        ...hit,
        ...rowOf(
          {
            kind: "thread",
            path: `thread:${thread.id}`,
            replacement: `thread:${thread.id}`,
            projectId: thread.projectId,
            threadId: thread.id,
            title,
            relation: null,
          },
          question.trigger,
          detail,
          { isCoordinator, isArchived },
        ),
        text,
        isArchived,
        group: isCoordinator ? "coordinators" : "threads",
        label: isCoordinator ? "Coordinators" : "Threads",
      };
    });
}

function namedCandidates(
  all: Iterable<Named>,
  kind: "project" | "section",
  { trigger, projectId }: MentionQuestion,
  query: Query,
  forgives: boolean,
): Candidate[] {
  return [...all]
    .flatMap((named) => {
      const hit =
        findId(named.id, query) ?? find(query, named.text, undefined, forgives);
      return hit === null ? [] : [{ named, hit }];
    })
    .sort(
      (left, right) =>
        left.hit.tier - right.hit.tier ||
        Number(right.named.id === projectId) -
          Number(left.named.id === projectId) ||
        right.named.usedAt - left.named.usedAt ||
        left.named.name.localeCompare(right.named.name) ||
        compareCodepoint(left.named.id, right.named.id),
    )
    .map(({ named: { id, name, text }, hit }) => {
      const place = `${kind}:${id}`;
      const shared = { path: place, replacement: place, name };
      return {
        ...hit,
        ...rowOf(
          kind === "project"
            ? { kind, projectId: id, ...shared }
            : { kind, sectionId: id, ...shared },
          trigger,
          null,
        ),
        text,
        group: `${kind}s`,
        label: kind === "project" ? "Projects" : "Sections",
      };
    });
}

function joined(folder: string | null, path: string): string {
  if (!folder) return path;
  const separator = folder.includes("\\") && !folder.includes("/") ? "\\" : "/";
  return `${folder.replace(/[\\/]+$/u, "")}${separator}${path}`;
}

function findPath(
  path: string,
  name: Text,
  query: Query,
  forgives: boolean,
): Hit | null {
  const whole = readText(path);
  const own = find(query, name, whole, forgives);
  if (own !== null && own.tier <= LETTERS) return own;
  const inside = find(query, whole, undefined, forgives);
  if (inside === null || (own !== null && own.tier <= inside.tier)) return own;
  return { tier: Math.max(LETTERS, inside.tier), spans: [] };
}

function pathCandidates(
  { finds, trigger }: MentionQuestion,
  query: Query,
  forgives: boolean,
): Candidate[] {
  const seen = new Set<string>();
  const isPlace = query.raw.includes("/");
  const last = readQuery(query.raw.slice(query.raw.lastIndexOf("/") + 1));
  return finds
    .flatMap(({ asked, paths, storage }, age) => {
      const isReady = isPlace && asked === query.raw;
      return [
        ...paths.map((entry) => ({
          entry,
          path: joined(entry.folderPath, entry.path),
          source: "workspace" as const,
          isReady,
          age,
        })),
        ...storage.map((entry) => ({
          entry,
          path: entry.path,
          source: "thread-storage" as const,
          isReady,
          age,
        })),
      ];
    })
    .flatMap(({ entry, path, source, isReady, age }, index) => {
      const key = `${source}:${path}`;
      if (seen.has(key)) return [];
      seen.add(key);
      const text = readText(entry.name);
      const hit = isReady
        ? {
            tier: BEGINS,
            spans: find(last, text, undefined, false)?.spans ?? [],
          }
        : findPath(path, text, query, forgives);
      return hit === null
        ? []
        : [{ entry, path, source, text, hit, age, index }];
    })
    .sort(
      (left, right) =>
        left.hit.tier - right.hit.tier ||
        left.age - right.age ||
        right.entry.score - left.entry.score ||
        Number(left.source !== "workspace") -
          Number(right.source !== "workspace") ||
        Number(left.entry.kind !== "directory") -
          Number(right.entry.kind !== "directory") ||
        left.index - right.index,
    )
    .map(({ entry, path, source, text, hit }) => {
      const whole =
        entry.kind === "directory" && !path.endsWith("/") ? `${path}/` : path;
      const isStorage = source === "thread-storage";
      return {
        ...hit,
        ...rowOf(
          {
            kind: "path",
            source,
            entryKind: entry.kind,
            path,
            name: entry.name,
            replacement: isStorage ? `thread-storage:${whole}` : whole,
          },
          trigger,
          path === entry.name ? null : path,
        ),
        text,
        group: `path:${source}`,
        label: isStorage ? "Thread storage" : "Folder",
      };
    });
}

function pluginCandidates(
  { finds, trigger }: MentionQuestion,
  query: Query,
  forgives: boolean,
): Candidate[] {
  const seen = new Set<string>();
  return finds.flatMap(({ asked, plugins }) =>
    plugins.flatMap(({ pluginId, providerId, label, items }) =>
      items.flatMap((item): Candidate[] => {
        const title = item.title.trim();
        const key = JSON.stringify([pluginId, providerId, item.itemId]);
        if (title === "" || seen.has(key)) return [];
        const text = readText(title);
        const beside = item.subtitle === null ? "" : item.subtitle;
        const hit =
          find(query, text, readText(beside), forgives) ??
          (asked === query.raw ? { tier: LETTERS, spans: [] } : null);
        if (hit === null) return [];
        seen.add(key);
        return [
          {
            ...hit,
            ...rowOf(
              {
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
              trigger,
              item.subtitle,
            ),
            text,
            group: `plugin:${pluginId}:${providerId}`,
            label,
          },
        ];
      }),
    ),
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

function rowOf(
  suggestion: PromptMentionSuggestion,
  trigger: string,
  detail: string | null,
  { isCoordinator, isArchived } = { isCoordinator: false, isArchived: false },
): Pick<Candidate, "id" | "item"> {
  const id = JSON.stringify([suggestion.kind, suggestion.replacement]);
  return {
    id,
    item() {
      const resource = resourceOf(suggestion);
      const { label } = resource;
      return {
        id,
        title: label,
        detail,
        icon: promptMentionIconName(resource),
        text:
          resource.kind !== "plugin"
            ? serializedTextForPromptMentionResource(resource)
            : label.startsWith(trigger)
              ? label
              : `${trigger}${label}`,
        resource: JSON.stringify(resource),
        submits: false,
        isCoordinator,
        isArchived,
      };
    },
  };
}

function attached(
  { attachments }: MentionQuestion,
  query: Query,
  forgives: boolean,
): Candidate[] {
  return attachments.flatMap(({ path, name, type }): Candidate[] => {
    if (type === "localImage") return [];
    const text = readText(name);
    const hit =
      query.raw === ""
        ? { tier: EXACT, spans: [] }
        : find(query, text, undefined, forgives);
    if (hit === null) return [];
    const item = {
      id: JSON.stringify(["attachment", path]),
      title: name,
      detail: null,
      icon: "Paperclip",
      text: `@${name}`,
      resource: JSON.stringify({ kind: "attachment", path, label: name }),
      submits: false,
      isCoordinator: false,
      isArchived: false,
    };
    return [
      {
        ...hit,
        id: item.id,
        item: () => item,
        text,
        group: "attachments",
        label: "Attachments",
      },
    ];
  });
}

function candidates(question: MentionQuestion, forgives: boolean): Candidate[] {
  const query = readQuery(question.query);
  const isUsual = question.trigger === "@";
  const files = isUsual ? attached(question, query, forgives) : [];
  if (query.terms.length === 0) return files;
  const all = knownOf(question.server);
  const threads =
    isUsual || question.trigger === "#"
      ? threadCandidates(all, question, query, forgives)
      : [];
  const plugins = pluginCandidates(question, query, forgives);
  if (!isUsual) return [...threads, ...plugins];
  const named = [
    ...namedCandidates(
      all.projects.values(),
      "project",
      question,
      query,
      forgives,
    ),
    ...namedCandidates(all.sections, "section", question, query, forgives),
  ];
  const paths = pathCandidates(question, query, forgives);
  return query.raw.includes("/")
    ? [...files, ...paths, ...threads, ...named, ...plugins]
    : [...files, ...threads, ...named, ...paths, ...plugins];
}

function rankOf({ tier, isArchived }: Candidate): number {
  return isArchived ? Math.max(tier, MIDDLE) + 0.5 : tier;
}

function grouped(
  found: readonly Candidate[],
  shown: readonly string[],
): DisplaySuggestions[] {
  const rest = [...found];
  const groups: Candidate[][] = [];
  const counts = new Map<string, number>();
  for (const id of shown) {
    const index = rest.findIndex((candidate) => candidate.id === id);
    const [candidate] = index < 0 ? [] : rest.splice(index, 1);
    if (candidate === undefined) continue;
    const last = groups.at(-1);
    if (last?.[0]?.group === candidate.group) last.push(candidate);
    else groups.push([candidate]);
    counts.set(candidate.group, (counts.get(candidate.group) ?? 0) + 1);
  }
  const later = new Map<string, Candidate[]>();
  for (const candidate of rest) {
    const group = later.get(candidate.group);
    if (group === undefined) later.set(candidate.group, [candidate]);
    else group.push(candidate);
  }
  const added = [...later]
    .map(([name, group]) =>
      group
        .sort((left, right) => rankOf(left) - rankOf(right))
        .slice(
          0,
          (name === "coordinators" ? MOST_COORDINATORS : MOST) -
            (counts.get(name) ?? 0),
        ),
    )
    .filter(({ length }) => length > 0)
    .sort(
      (left, right) =>
        Math.min(...left.map(rankOf)) - Math.min(...right.map(rankOf)),
    );
  const last = groups.at(-1);
  const more = added.findIndex(([first]) => first?.group === last?.[0]?.group);
  if (last !== undefined && more >= 0)
    last.push(...added.splice(more, 1).flat());
  return [...groups, ...added].map((items) => ({
    title: items[0]?.label ?? "",
    items: items.map(({ item, text, spans }) => ({
      ...item(),
      marks: marksOf(text, spans),
    })),
  }));
}

export function suggestMentions(json: string): string {
  const question = JSON.parse(json) as MentionQuestion;
  const sure = candidates(question, false);
  const isGood = sure.some(({ tier }) => tier <= MIDDLE);
  const found = isGood ? sure : candidates(question, true);
  const isLate = !isGood && !question.isAll && found.length > 0;
  return JSON.stringify({
    groups: isLate ? [] : grouped(found, question.shown),
    isLate,
  });
}

export function askLooser(json: string): string {
  const question = JSON.parse(json) as MentionQuestion;
  const { terms } = readQuery(question.query);
  const words = terms
    .map(({ letters }) => letters)
    .filter(({ length }) => length > 2)
    .sort((left, right) => right.length - left.length);
  const sure = candidates(question, false);
  const has = (kind: string) =>
    sure.some(({ group }) => group.startsWith(kind));
  if (terms.length > 1) {
    const isEnough = has("path:") && has("plugin:");
    return JSON.stringify(isEnough ? [] : words.slice(0, 2));
  }
  const [word] = words;
  const isEnough =
    word === undefined ||
    word.length < 5 ||
    sure.some(({ tier }) => tier <= MIDDLE);
  return JSON.stringify(
    isEnough ? [] : [word.slice(0, Math.ceil(word.length / 2))],
  );
}

interface CommandQuestion {
  trigger: "/" | "$";
  query: string;
  isNew: boolean;
  commands: ProviderCommand[];
  options: Pick<SystemExecutionOptionsResponse, "providers"> | null;
  providerId: string | null;
}

function findCommand(
  { name, source, description, argumentHint }: ProviderCommandSuggestion,
  text: Text,
  query: Query,
  forgives: boolean,
): Hit | null {
  if (query.terms.length === 0) return { tier: EXACT, spans: [] };
  const hit = find(query, text, undefined, forgives);
  const parts = source === "skill" ? name.split(":") : [name];
  const last = parts.at(-1) ?? name;
  const own =
    parts.length > 1 ? find(query, readText(last), undefined, false) : null;
  if (own !== null && own.tier <= BEGINS) {
    return { tier: BEGINS, spans: hit?.spans ?? [] };
  }
  if (hit !== null && hit.tier <= LETTERS) return hit;
  return [description, argumentHint].some((words) =>
    words?.toLowerCase().includes(query.raw),
  )
    ? { tier: LETTERS + 0.5, spans: [] }
    : hit;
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
  const wanted = readQuery(query);
  const merged = [...own, ...found]
    .filter(({ source, name }) => {
      const key = `${source}:${name}`;
      return !seen.has(key) && seen.add(key);
    })
    .map((command) => ({ command, text: readText(command.name) }));
  const matching = (forgives: boolean) =>
    merged.flatMap(({ command, text }) => {
      const hit = findCommand(command, text, wanted, forgives);
      return hit === null ? [] : [{ command, text, hit }];
    });
  const sure = matching(false);
  const matches = (
    sure.some(({ hit }) => hit.tier <= MIDDLE) ? sure : matching(true)
  ).sort(
    (left, right) =>
      left.hit.tier - right.hit.tier ||
      providerCommandSectionRank(left.command) -
        providerCommandSectionRank(right.command),
  );
  const hits = new Map(matches.map((match) => [match.command, match]));
  const groups = groupCommandSuggestions([...hits.keys()]);
  return JSON.stringify({
    groups: groups.map(({ label, suggestions }): DisplaySuggestions => ({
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
        const match = hits.get(command);
        const marks =
          match === undefined ? [] : marksOf(match.text, match.hit.spans);
        return {
          id: JSON.stringify([command.source, command.origin, command.name]),
          title: `${trigger}${command.name}`,
          marks: marks.map(([from, to]) => [from + 1, to + 1]),
          detail: command.description ?? command.argumentHint,
          icon: promptMentionIconName(resource),
          text: serializedTextForPromptMentionResource(resource),
          resource: JSON.stringify(resource),
          submits: command.submitOnSelect,
          isCoordinator: false,
          isArchived: false,
        };
      }),
    })),
    isLate: false,
  });
}
