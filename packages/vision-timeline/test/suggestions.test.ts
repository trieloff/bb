import { describe, expect, it } from "vitest";
import {
  askLooser,
  learnArchived,
  learnThreads,
  suggestMentions,
} from "../src/index.js";
import type {
  DisplaySuggestion,
  SuggestionAnswer,
} from "../src/suggestions.js";

interface Given {
  title: string;
  project?: string;
  ago?: number;
  [field: string]: unknown;
}

const PROJECTS = ["Bakery", "seed-catalog", "bb-ovens", "Lighthouse"];

const ACTIVE: Given[] = [
  { title: "Now" },
  { title: "Kettle icons in the sidebar", ago: 5 },
  { title: "Kettle", ago: 90 },
  { title: "Fix the kettle whistle", ago: 1 },
  { title: "teakettle museum", ago: 2 },
  { title: "Better tables in messages", ago: 8 },
  { title: "Coordinator", project: "bb-ovens", ago: 20 },
  { title: "Coordinator", project: "seed-catalog", ago: 10 },
  { title: "Crème brûlée temperature", ago: 30 },
  { title: "DoughTimer for the lighthouse-keeper", ago: 40 },
  { title: "bb-ovens release notes", project: "bb-ovens", ago: 50 },
  { title: "Answer decisions from the watch", ago: 60 },
  { title: "Dark mode toggle", ago: 70 },
  { title: "Restore the sourdough starter", ago: 80 },
];

const ARCHIVED: Given[] = [
  { title: "Old marzipan recipe", ago: 900, archivedAt: 1 },
  { title: "Fix the kettle lid", ago: 0, archivedAt: 1 },
];

const NOW = 1_000_000;

function threadOf({ title, project, ago = 0, ...rest }: Given, id: string) {
  return {
    id,
    title,
    titleFallback: null,
    projectId: project ?? "Bakery",
    parentThreadId: null,
    environmentId: null,
    visibility: "visible",
    archivedAt: null,
    updatedAt: NOW - ago,
    ...rest,
  };
}

function learn(threads = ACTIVE, archived = ARCHIVED): void {
  const entries = threads.map((one, index) => threadOf(one, `t${index}`));
  learnThreads(
    "demo",
    JSON.stringify({
      sections: [{ id: "s1", name: "Pastry work" }],
      projects: PROJECTS.map((name) => ({
        id: name,
        name,
        threads: entries.filter(({ projectId }) => projectId === name),
      })),
      personalProject: { id: "proj_personal", name: "No project", threads: [] },
    }),
  );
  learnArchived(
    "demo",
    JSON.stringify(archived.map((one, index) => threadOf(one, `a${index}`))),
  );
}

const nothing = { paths: [], storage: [], plugins: [] };

function question(query: string, rest = {}): string {
  return JSON.stringify({
    server: "demo",
    trigger: "@",
    query,
    threadId: "t0",
    projectId: "Bakery",
    environmentId: null,
    attachments: [],
    coordinators: [],
    finds: [{ ...nothing, asked: query.toLowerCase() }],
    shown: [],
    isAll: true,
    ...rest,
  });
}

function suggest(query: string, rest = {}): SuggestionAnswer {
  return JSON.parse(suggestMentions(question(query, rest))) as SuggestionAnswer;
}

function rows(query: string, rest = {}): DisplaySuggestion[] {
  return suggest(query, rest).groups.flatMap(({ items }) => items);
}

const titles = (query: string, rest = {}) =>
  rows(query, rest).map(({ title }) => title);

function marked({ title, marks }: DisplaySuggestion): string[] {
  return marks.map(([from, to]) => title.slice(from, to));
}

const file = (path: string, kind = "file") => ({
  kind,
  path,
  name: path.split("/").at(-1),
  folderPath: null,
  score: 1,
  positions: [],
});

const issue = (title: string, itemId = title) => ({
  itemId,
  title,
  subtitle: "demo/shop",
  icon: null,
});

const plugin = (...items: object[]) => ({
  pluginId: "github",
  providerId: "issue",
  label: "Issues",
  items,
});

describe("what's found after an @", () => {
  it.each([
    ["kettle", "Kettle", ["Kettle"]],
    ["KETTLE", "Kettle", ["Kettle"]],
    ["kettl", "Kettle icons in the sidebar", ["Kettl"]],
    ["museum", "teakettle museum", ["museum"]],
    ["akett", "teakettle museum", ["akett"]],
    ["btr tbl", "Better tables in messages", ["B", "t", "r", "t", "bl"]],
    ["dmt", "Dark mode toggle", ["D", "m", "t"]],
    ["tables better", "Better tables in messages", ["Better", "tables"]],
    ["messages tab", "Better tables in messages", ["tab", "messages"]],
    ["creme brulee", "Crème brûlée temperature", ["Crème brûlée"]],
    ["dough t", "DoughTimer for the lighthouse-keeper", ["DoughT"]],
    ["dough timer", "DoughTimer for the lighthouse-keeper", ["DoughTimer"]],
    ["lighthousek", "DoughTimer for the lighthouse-keeper", ["lighthouse-k"]],
    ["bbovens", "bb-ovens", ["bb-ovens"]],
    ["catal", "seed-catalog", ["catal"]],
    ["d-cat", "seed-catalog", ["d-cat"]],
    ["bbov", "bb-ovens release notes", ["bb-ov"]],
    ["icnos", "Kettle icons in the sidebar", ["icons"]],
    ["decisoins", "Answer decisions from the watch", ["decisions"]],
    ["sourdogh", "Restore the sourdough starter", ["sourdo", "gh"]],
    ["sourdxugh", "Restore the sourdough starter", ["sourd", "ugh"]],
    ["sourdoough", "Restore the sourdough starter", ["sourdough"]],
    [
      "watch decisoins",
      "Answer decisions from the watch",
      ["decisions", "watch"],
    ],
    ["marzipan", "Old marzipan recipe", ["marzipan"]],
    ["pastry", "Pastry work", ["Pastry"]],
  ])("%s leads to %s", (query, title, letters) => {
    learn();
    const [first] = rows(query);
    expect(first?.title).toBe(title);
    expect(first === undefined ? [] : marked(first)).toEqual(letters);
  });

  it.each([
    "xylophone",
    "zq",
    "tabx",
    "wettle",
    "kettle spoon",
    "wsahtc",
    "2024",
    "-",
    "keep this for later",
  ])("%s leads nowhere", (query) => {
    learn();
    expect(titles(query)).toEqual([]);
  });

  it("puts the better match first, and then the closer and the later one", () => {
    learn();
    expect(titles("kettle")).toEqual([
      "Kettle",
      "Kettle icons in the sidebar",
      "Fix the kettle whistle",
      "teakettle museum",
      "Fix the kettle lid",
    ]);
  });

  it("has archived threads below live ones, however well they match", () => {
    const archived = Array.from({ length: 9 }, (_, index) => ({
      title: `Oven light, part ${index}`,
      archivedAt: 1,
    }));
    const live = { title: "Clean the bread oven", ago: 99 };
    learn([{ title: "Now" }, live], archived);
    const [threads] = suggest("oven").groups;
    expect(threads?.items).toHaveLength(8);
    expect(threads?.items[0]?.title).toBe(live.title);
  });

  it("has projects above threads that are all archived", () => {
    learn([{ title: "Now" }], [{ title: "Lighthouse", archivedAt: 1 }]);
    expect(suggest("lighth").groups.map(({ title }) => title)).toEqual([
      "Projects",
      "Threads",
    ]);
  });

  it("prefers an archived thread to a live one that's only a guess", () => {
    learn(
      [{ title: "Now" }, { title: "Better bread" }],
      [{ title: "Btr mix", archivedAt: 1 }],
    );
    expect(titles("btr")).toEqual(["Btr mix", "Better bread"]);
  });

  it("puts what belongs to the thread before what's later", () => {
    learn([
      { title: "Now", parentThreadId: "t1" },
      { title: "Oven one", ago: 90 },
      { title: "Oven two", ago: 5 },
      { title: "Oven three", ago: 1, project: "Lighthouse" },
      { title: "Oven four", ago: 80, parentThreadId: "t0" },
    ]);
    expect(titles("oven").slice(0, 4)).toEqual([
      "Oven four",
      "Oven one",
      "Oven two",
      "Oven three",
    ]);
  });

  it("finds a thread by its project and a word of its title", () => {
    learn();
    const [first, ...others] = rows("seed coord");
    expect(first).toMatchObject({
      title: "Coordinator",
      detail: "seed-catalog",
      marks: [[0, 5]],
    });
    expect(others).toEqual([]);
    expect(titles("seed catalog")).toEqual(["seed-catalog"]);
  });

  it("says which threads are archived", () => {
    learn();
    expect(rows("marzipan")[0]).toMatchObject({
      detail: null,
      isArchived: true,
    });
  });

  it("knows a thread once that's no longer archived", () => {
    learn(ACTIVE, [{ title: "Kettle", id: "t2" }]);
    expect(titles("kettle").filter((title) => title === "Kettle")).toEqual([
      "Kettle",
    ]);
  });

  it("shows mistakes only if there's nothing without one", () => {
    learn([{ title: "Now" }, { title: "Baker" }, { title: "Baked" }]);
    expect(titles("baker")).toEqual(["Baker", "Bakery"]);
    expect(titles("bakxr")).toContain("Baker");
  });

  it("finds a thread by its ID", () => {
    learn([{ title: "Now" }, { title: "Oven", id: "thr_abc123" }]);
    expect(titles("thr_abc123")).toEqual(["Oven"]);
  });
});

describe("what the server and plugins find", () => {
  const finds = (asked: string, ...paths: object[]) => ({
    ...nothing,
    asked,
    paths,
  });

  it("goes by the same rules for files", () => {
    learn([{ title: "Now" }]);
    const paths = [
      file("src/kiln/heat.ts"),
      file("src/BreadOven.ts"),
      file("docs/a-very-odd-entry-note.md"),
    ];
    const find = (query: string) =>
      titles(query, { finds: [finds(query, ...paths)] });
    expect(find("oven bread")).toEqual(["BreadOven.ts"]);
    expect(find("eadov")).toEqual(["BreadOven.ts"]);
    expect(find("braed")).toEqual(["BreadOven.ts"]);
    expect(find("odd evn")).toEqual([]);
    expect(find("braedoven")).toEqual(["BreadOven.ts"]);
    expect(find("kiln heat")).toEqual(["heat.ts"]);
    expect(find("kiln")).toEqual(["heat.ts"]);
  });

  it("leaves a path to the server", () => {
    learn();
    const paths = [file("src/kiln/heat.ts"), file("src/kiln", "directory")];
    const asked = { finds: [finds("s/ki", ...paths)] };
    expect(titles("s/ki", asked)).toEqual(["kiln", "heat.ts"]);
  });

  it("keeps what a plugin found by something else", () => {
    learn([{ title: "Now" }]);
    const plugins = [plugin(issue("#12 Cold ovens"))];
    const found = { ...nothing, asked: "draft", plugins };
    expect(titles("draft", { finds: [found] })).toEqual(["#12 Cold ovens"]);
    expect(titles("drafty", { finds: [found] })).toEqual([]);
  });

  it("asks for less if they can't have understood", () => {
    learn();
    const looser = (query: string, rest = {}) =>
      JSON.parse(askLooser(question(query, rest))) as string[];
    expect(looser("ovens cold")).toEqual(["ovens", "cold"]);
    expect(looser("decisoins")).toEqual(["decis"]);
    expect(looser("kettle")).toEqual([]);
    expect(looser("ov")).toEqual([]);
    const full = {
      asked: "bread oven",
      paths: [file("BreadOven.ts")],
      storage: [],
      plugins: [plugin(issue("#3 Bread oven"))],
    };
    expect(looser("bread oven", { finds: [full] })).toEqual([]);
  });
});

describe("coordinators", () => {
  const threads: Given[] = [
    { title: "Now" },
    { title: "Oven doors", ago: 1 },
    { title: "Oven Coordinator", project: "bb-ovens", ago: 90 },
    { title: "Clean the oven Coordinator", ago: 5, archivedAt: 1 },
  ];
  const groups = (query: string, coordinators: string[]) =>
    suggest(query, { coordinators })
      .groups.filter(({ title }) => title !== "Projects")
      .map(({ title, items }) => [title, ...items.map((item) => item.title)]);

  it("come first among what matches as well", () => {
    learn(threads, []);
    expect(groups("oven", ["t2", "t3"])).toEqual([
      ["Coordinators", "Oven Coordinator"],
      ["Threads", "Oven doors", "Clean the oven Coordinator"],
    ]);
  });

  it("aren't any once they're archived", () => {
    learn(threads, []);
    const items = suggest("oven", {
      coordinators: ["t2", "t3"],
    }).groups.flatMap((group) => group.items);
    expect(
      items.filter((item) => item.isCoordinator).map(({ title }) => title),
    ).toEqual(["Oven Coordinator"]);
  });

  it("come below what matches better", () => {
    learn(threads, []);
    expect(groups("oven doors", ["t2"])[0]).toEqual(["Threads", "Oven doors"]);
    learn(
      [{ title: "Now" }, { title: "Oven" }, { title: "Big oven Coordinator" }],
      [],
    );
    expect(groups("oven", ["t2"]).map(([title]) => title)).toEqual([
      "Threads",
      "Coordinators",
    ]);
  });

  it("leave room for threads", () => {
    const names = ["Ash", "Beech", "Cedar", "Dogwood"];
    learn(
      [
        { title: "Now" },
        ...names.map((name) => ({ title: `Oven ${name}` })),
        { title: "Oven doors" },
      ],
      [],
    );
    const [first, second] = groups("oven", ["t1", "t2", "t3", "t4"]);
    expect(first).toHaveLength(4);
    expect(second).toEqual(["Threads", "Oven doors"]);
  });

  it("are threads where nobody says who they are", () => {
    learn(threads, []);
    expect(groups("oven", []).map(([title]) => title)).toContain("Threads");
    expect(groups("oven", []).map(([title]) => title)).not.toContain(
      "Coordinators",
    );
  });
});

describe("while the rest is on its way", () => {
  it("waits with a guess until all is in", () => {
    learn();
    const waiting = suggest("decisoins", { isAll: false });
    expect(waiting).toEqual({ groups: [], isLate: true });
    expect(suggest("xylophone", { isAll: false }).isLate).toBe(false);
    expect(suggest("kettle", { isAll: false }).groups).not.toEqual([]);
  });

  it("leaves what's shown where it is", () => {
    learn(ACTIVE, []);
    const before = rows("kettle wh", { isAll: false });
    learn();
    const paths = [file("kettle-wh"), file("docs/kettle-whisk.md")];
    const after = rows("kettle wh", {
      finds: [{ ...nothing, asked: "kettle wh", paths }],
      shown: before.map(({ id }) => id),
    });
    expect(before.map(({ title }) => title)).toEqual([
      "Fix the kettle whistle",
    ]);
    expect(after.map(({ title }) => title)).toEqual([
      "Fix the kettle whistle",
      "kettle-wh",
      "kettle-whisk.md",
    ]);
  });

  it("puts what comes later below all that's shown", () => {
    const threads = [{ title: "Now" }, { title: "Bakery" }];
    learn(threads, []);
    const before = suggest("bakery", { isAll: false }).groups;
    expect(before.map(({ title }) => title)).toEqual(["Threads", "Projects"]);
    learn(threads, [{ title: "Bakery signs", archivedAt: 1 }]);
    const shown = before.flatMap(({ items }) => items.map(({ id }) => id));
    const paths = [file("bakery")];
    const finds = [{ ...nothing, asked: "bakery", paths }];
    const after = suggest("bakery", { finds, shown }).groups;
    expect(after.slice(0, 2)).toEqual(before);
    expect(after.slice(2).map(({ title }) => title)).toEqual([
      "Folder",
      "Threads",
    ]);
    const ids = after.flatMap(({ items }) => items.map(({ id }) => id));
    expect(suggest("bakery", { finds, shown: ids }).groups).toEqual(after);
  });

  it("has what was found a letter ago", () => {
    learn();
    const paths = [file("src/spatula.ts"), file("src/spoon.ts")];
    const finds = [{ ...nothing, asked: "sp", paths }];
    expect(titles("spa", { finds, isAll: false })).toEqual(["spatula.ts"]);
  });
});
