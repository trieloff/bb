import {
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
import { archivedOf, findId } from "./suggestions.js";

const LEAST_COMMANDS = 3;

export interface DisplayPaletteRow {
  kind: "thread" | "project" | "command";
  id: string;
  title: string;
  marks: [number, number][];
  projectId: string | null;
  place: string | null;
  at: number | null;
  isArchived: boolean;
}

interface PaletteThread {
  id: string;
  title: string;
  projectId: string;
  updatedAt: number;
}

interface PaletteProject {
  id: string;
  name: string;
  usedAt: number;
  isPersonal: boolean;
  isArchived: boolean;
  coordinatorId: string | null;
}

interface PalettePlaces {
  threads: PaletteThread[];
  projects: PaletteProject[];
}

interface PaletteCommand {
  id: string;
  title: string;
  words: string[];
}

interface PaletteQuestion {
  server: string;
  query: string;
  threadId: string | null;
  recents: string[];
  commands: PaletteCommand[];
  most: number;
}

interface KnownThread extends PaletteThread {
  text: Text;
  isArchived: boolean;
}

interface KnownProject extends PaletteProject {
  text: Text;
}

interface Known {
  threads: KnownThread[];
  projects: Map<string, KnownProject>;
}

interface Found {
  tier: number;
  row: DisplayPaletteRow;
}

const known = new Map<string, Known>();

export function learnPlaces(server: string, json: string): void {
  const { threads, projects } = JSON.parse(json) as PalettePlaces;
  known.set(server, {
    threads: threads.map((thread) => ({
      ...thread,
      text: readText(thread.title),
      isArchived: false,
    })),
    projects: new Map(
      projects.map((project) => [
        project.id,
        { ...project, text: readText(project.name) },
      ]),
    ),
  });
}

function allThreads(server: string, { threads }: Known): KnownThread[] {
  const active = new Set(threads.map(({ id }) => id));
  const archived = archivedOf(server).flatMap(({ thread, title, text }) =>
    active.has(thread.id)
      ? []
      : [
          {
            id: thread.id,
            title,
            projectId: thread.projectId,
            updatedAt: thread.archivedAt ?? thread.updatedAt,
            text,
            isArchived: true,
          },
        ],
  );
  return [...threads, ...archived];
}

function findPlaces(
  { server, threadId, recents }: PaletteQuestion,
  query: Query,
  forgives: boolean,
): Found[] {
  const all = known.get(server) ?? { threads: [], projects: new Map() };
  const visits = new Map(recents.map((id, index) => [id, index]));
  const threads = allThreads(server, all)
    .flatMap((thread) => {
      const project = all.projects.get(thread.projectId);
      const beside = project?.isPersonal === false ? project.text : undefined;
      const hit =
        findId(thread.id, query) ?? find(query, thread.text, beside, forgives);
      return hit === null
        ? []
        : [
            {
              thread,
              project,
              hit,
              isHere: thread.id === threadId,
              visit: visits.get(thread.id) ?? recents.length,
            },
          ];
    })
    .sort(
      (left, right) =>
        left.hit.tier - right.hit.tier ||
        Number(left.isHere) - Number(right.isHere) ||
        Number(left.thread.isArchived) - Number(right.thread.isArchived) ||
        left.visit - right.visit ||
        right.thread.updatedAt - left.thread.updatedAt,
    )
    .map(({ thread, project, hit }) => ({
      tier: hit.tier,
      row: {
        kind: "thread" as const,
        id: thread.id,
        title: thread.title,
        marks: marksOf(thread.text, hit.spans),
        projectId: thread.projectId,
        place: project?.isPersonal === false ? project.name : null,
        at: thread.updatedAt,
        isArchived: thread.isArchived,
      },
    }));
  const projects = [...all.projects.values()]
    .flatMap((project) => {
      if (project.isPersonal) return [];
      const hit = find(query, project.text, undefined, forgives);
      return hit === null ? [] : [{ project, hit }];
    })
    .sort(
      (left, right) =>
        left.hit.tier - right.hit.tier ||
        right.project.usedAt - left.project.usedAt,
    )
    .map(({ project, hit }) => ({
      tier: hit.tier,
      coordinatorId: project.coordinatorId,
      row: {
        kind: "project" as const,
        id: project.id,
        title: project.name,
        marks: marksOf(project.text, hit.spans),
        projectId: project.id,
        place: null,
        at: null,
        isArchived: project.isArchived,
      },
    }));
  const listed = new Set<string>();
  return [...threads, ...projects]
    .sort((left, right) => left.tier - right.tier)
    .flatMap(({ tier, row }) => {
      const own =
        row.kind === "thread"
          ? projects.filter(({ coordinatorId }) => coordinatorId === row.id)
          : [];
      const rows = own.length > 0 ? own.map((project) => project.row) : [row];
      return rows.flatMap((one) => {
        const key = `${one.kind} ${one.id}`;
        if (listed.has(key)) return [];
        listed.add(key);
        return [{ tier, row: one }];
      });
    });
}

function findCommand(
  { title, words }: PaletteCommand,
  query: Query,
  forgives: boolean,
): Hit | null {
  const own = find(query, readText(title), undefined, forgives);
  if (own !== null && own.tier <= MIDDLE) return own;
  const others = words.flatMap(
    (word) => find(query, readText(word), undefined, forgives) ?? [],
  );
  const best = Math.min(...others.map(({ tier }) => tier));
  if (own !== null && own.tier <= best) return own;
  return others.length === 0 ? null : { tier: best + 0.5, spans: [] };
}

function findCommands(
  { commands }: PaletteQuestion,
  query: Query,
  forgives: boolean,
): Found[] {
  return commands
    .flatMap((command) => {
      const hit = findCommand(command, query, forgives);
      return hit === null
        ? []
        : [
            {
              tier: hit.tier,
              row: {
                kind: "command" as const,
                id: command.id,
                title: command.title,
                marks: marksOf(readText(command.title), hit.spans),
                projectId: null,
                place: null,
                at: null,
                isArchived: false,
              },
            },
          ];
    })
    .sort((left, right) => left.tier - right.tier);
}

const isSure = ({ tier }: Found) => tier < LETTERS;
const isOld = ({ row }: Found) => row.isArchived;

function findAll(question: PaletteQuestion): {
  places: Found[];
  commands: Found[];
} {
  const query = readQuery(question.query);
  const look = (forgives: boolean) => ({
    places: findPlaces(question, query, forgives),
    commands: findCommands(question, query, forgives),
  });
  const sure = look(false);
  return [...sure.places, ...sure.commands].some(isSure) ? sure : look(true);
}

export function searchPalette(json: string): string {
  const question = JSON.parse(json) as PaletteQuestion;
  const { places, commands } = findAll(question);
  const kept = Math.min(commands.filter(isSure).length, LEAST_COMMANDS);
  const live = places.filter((found) => !isOld(found));
  const found = [
    ...live.slice(0, Math.max(question.most - kept, 0)),
    ...commands,
    ...places.filter(isOld),
  ];
  const rows = [
    ...found.filter(isSure),
    ...found.filter((one) => !isSure(one)),
  ].slice(0, question.most);
  return JSON.stringify(rows.map(({ row }) => row));
}

export function searchProjects(json: string): string {
  const question = JSON.parse(json) as Pick<
    PaletteQuestion,
    "server" | "query"
  >;
  const { places } = findAll({
    ...question,
    threadId: null,
    recents: [],
    commands: [],
    most: 0,
  });
  const projects = places.filter(({ row }) => row.kind === "project");
  const rows = [
    ...projects.filter((found) => !isOld(found)),
    ...projects.filter(isOld),
  ];
  return JSON.stringify(rows.map(({ row }) => row));
}
