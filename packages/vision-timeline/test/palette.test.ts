import { beforeEach, describe, expect, it } from "vitest";
import {
  learnArchived,
  learnPlaces,
  searchPalette,
  searchProjects,
} from "../src/index.js";
import type { DisplayPaletteRow } from "../src/palette.js";

const COMMANDS = [
  { id: "new", title: "New Thread", words: [] },
  { id: "settle", title: "Settle", words: ["Archive"] },
  { id: "pin", title: "Pin", words: [] },
  { id: "settings", title: "Settings…", words: ["Preferences"] },
];

const THREADS = [
  { id: "t-now", title: "Kettle icons in the bar", at: 90 },
  { id: "t-visited", title: "Fix the kettle whistle", at: 1 },
  { id: "t-fresh", title: "Wash the kettle", at: 80 },
  { id: "t-tables", title: "Better tables in messages", at: 50 },
  { id: "t-dough", title: "Coordinator", at: 40, project: "ovens" },
  { id: "t-seeds", title: "Coordinator", at: 60, project: "seeds" },
  { id: "t-pinhole", title: "Pinhole camera", at: 30 },
];

function threadOf({
  id,
  title,
  at,
  project = "bakery",
}: (typeof THREADS)[number]) {
  return { id, title, projectId: project, updatedAt: at };
}

const projectOf = (id: string, name: string, usedAt: number, rest = {}) => ({
  id,
  name,
  usedAt,
  isPersonal: false,
  isArchived: false,
  coordinatorId: null,
  ...rest,
});

function projects(query: string): string[] {
  const rows = JSON.parse(
    searchProjects(JSON.stringify({ server: "demo", query })),
  ) as DisplayPaletteRow[];
  expect(rows.every(({ kind }) => kind === "project")).toBe(true);
  return rows.map(({ id }) => id);
}

function search(query: string, rest = {}): DisplayPaletteRow[] {
  return JSON.parse(
    searchPalette(
      JSON.stringify({
        server: "demo",
        query,
        threadId: "t-now",
        recents: ["t-now", "t-visited"],
        commands: COMMANDS,
        most: 8,
        ...rest,
      }),
    ),
  ) as DisplayPaletteRow[];
}

const ids = (query: string, rest = {}) =>
  search(query, rest).map(({ id }) => id);

beforeEach(() => {
  learnPlaces(
    "demo",
    JSON.stringify({
      threads: THREADS.map(threadOf),
      projects: [
        projectOf("bakery", "Bakery", 90),
        projectOf("ovens", "bb-ovens", 40, { coordinatorId: "t-dough" }),
        projectOf("seeds", "seed-catalog", 60),
        projectOf("tins", "Baking tins", 95, { isArchived: true }),
        projectOf("own", "No project", 0, { isPersonal: true }),
      ],
    }),
  );
  learnArchived(
    "demo",
    JSON.stringify([
      {
        id: "t-old",
        title: "Mend the kettle lid",
        titleFallback: null,
        projectId: "bakery",
        visibility: "visible",
        archivedAt: 99,
        updatedAt: 99,
      },
    ]),
  );
});

describe("the palette", () => {
  it("has the thread one was in above others that match as well", () => {
    expect(ids("the kettle")).toEqual([
      "t-visited",
      "t-fresh",
      "t-now",
      "t-old",
    ]);
  });

  it("has the one in view below its equals, and archived ones last", () => {
    expect(ids("kettle")).toEqual(["t-now", "t-visited", "t-fresh", "t-old"]);
    expect(ids("kettle", { threadId: "t-visited" })).toEqual([
      "t-now",
      "t-fresh",
      "t-visited",
      "t-old",
    ]);
  });

  it.each([
    ["talbes", "t-tables"],
    ["messages tab", "t-tables"],
    ["coord ovens", "t-dough"],
    ["ovens", "ovens"],
    ["archive", "settle"],
    ["new", "new"],
    ["prefrences", "settings"],
  ])("finds what's meant by %s", (query, first) => {
    expect(ids(query)[0]).toBe(first);
  });

  it("has threads and projects before commands", () => {
    expect(ids("pin")).toEqual(["t-pinhole", "pin"]);
  });

  it("has archived threads below commands, and live ones above", () => {
    const commands = [{ id: "mend", title: "Mend…", words: [] }];
    expect(ids("mend", { commands })).toEqual(["mend", "t-old"]);
    learnPlaces(
      "demo",
      JSON.stringify({
        threads: [threadOf({ id: "t-live", title: "Mend the oven", at: 1 })],
        projects: [],
      }),
    );
    expect(ids("mend", { commands })).toEqual(["t-live", "mend", "t-old"]);
    expect(ids("mend", { commands, most: 2 })).toEqual(["t-live", "mend"]);
  });

  it("has a command that was named before threads with only its letters", () => {
    const rows = ids("settle", { threadId: null });
    expect(rows[0]).toBe("settle");
  });

  it("keeps room for commands among many threads", () => {
    learnPlaces(
      "demo",
      JSON.stringify({
        threads: Array.from({ length: 30 }, (_, index) => ({
          id: `n${index}`,
          title: `New pins ${index}`,
          projectId: "bakery",
          updatedAt: index,
        })),
        projects: [],
      }),
    );
    const rows = search("new", { most: 5 });
    expect(rows).toHaveLength(5);
    expect(rows.at(-1)?.id).toBe("new");
  });

  it("says what was found, and where", () => {
    const [row] = search("brulee tab", { commands: [] });
    expect(row).toBeUndefined();
    const [tables] = search("talbes");
    expect(tables).toMatchObject({
      kind: "thread",
      place: "Bakery",
      isArchived: false,
      at: 50,
    });
    expect(tables?.marks[0]?.[0]).toBe(7);
  });

  it("finds nothing for an unknown server, and never the person's own project", () => {
    expect(ids("kettle", { server: "other" })).toEqual([]);
    expect(ids("no project")).toEqual([]);
  });

  it("has an archived project below commands", () => {
    const commands = [{ id: "bake", title: "Bake", words: [] }];
    expect(ids("bak", { commands })).toEqual(["bakery", "bake", "tins"]);
  });

  it("has a project instead of the thread of its coordinator", () => {
    learnPlaces(
      "demo",
      JSON.stringify({
        threads: [
          threadOf({ id: "t-lead", title: "Oven Coordinator", at: 9 }),
          threadOf({ id: "t-oven", title: "Oven doors", at: 5 }),
        ],
        projects: [
          projectOf("oven", "Oven", 9, { coordinatorId: "t-lead" }),
          projectOf("bakery", "Bakery", 90),
        ],
      }),
    );
    expect(ids("oven")).toEqual(["oven", "t-oven"]);
    expect(ids("coordinator")).toEqual(["t-lead"]);
  });
});

describe("the projects a search finds", () => {
  it.each([
    ["bak", ["bakery", "tins"]],
    ["bakrey", ["bakery"]],
    ["catalog seed", ["seeds"]],
    ["ovens", ["ovens"]],
    ["project", []],
    ["kettle", []],
  ])("are for %s: %j", (query, found) => {
    expect(projects(query)).toEqual(found);
  });

  it("has no guess where a thread has the word itself", () => {
    learnPlaces(
      "demo",
      JSON.stringify({
        threads: [threadOf({ id: "t-1", title: "Garden", at: 1 })],
        projects: [projectOf("p", "Gardne", 1)],
      }),
    );
    expect(projects("garden")).toEqual([]);
    expect(projects("gardan")).toEqual(["p"]);
  });
});
