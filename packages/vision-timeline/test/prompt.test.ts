import {
  createThreadRequestSchema,
  sendMessageRequestSchema,
} from "@bb/server-contract";
import { describe, expect, it } from "vitest";
import type { DisplayPlaces } from "../src/places.js";
import type { DisplayOptions, OptionsQuestion } from "../src/prompt.js";
import type { SuggestionAnswer } from "../src/suggestions.js";
import {
  createBody,
  describeHistory,
  describeOptions,
  describePlaces,
  learnThreads,
  mergeUnsent,
  sendBody,
  suggestCommands,
  suggestMentions,
} from "../src/index.js";

const provider = {
  id: "demo",
  pluginId: "demo",
  displayName: "Demo",
  logoUrl: null,
  available: true,
  capabilities: {
    supportsServiceTier: true,
    permissionModes: ["accept-edits", "auto", "full"],
  },
  serviceTiers: [
    { id: "default", label: "Standard" },
    { id: "fast", label: "Fast" },
  ],
  composerActions: [
    { kind: "skills", trigger: "/" },
    {
      kind: "plan",
      command: { trigger: "/", name: "plan", trailingText: " " },
    },
  ],
};

const model = (id: string, rest = {}) => ({
  id,
  model: id,
  displayName: id,
  description: "",
  reasoningDiscovery: "known",
  supportedReasoningEfforts: ["low", "medium", "xhigh"].map((level) => ({
    reasoningEffort: level,
    description: "",
  })),
  defaultReasoningEffort: "medium",
  isDefault: false,
  ...rest,
});

const defaults = {
  model: "gpt-large",
  reasoningLevel: "xhigh",
  permissionMode: "auto",
  serviceTier: "default",
};

function options(rest: Record<string, unknown> = {}): DisplayOptions {
  const question = {
    providerId: "demo",
    defaults,
    chosen: {},
    isPermissionFixed: false,
    allowsTiers: true,
    isNew: false,
    ...rest,
    options: {
      providers: [provider],
      permissionCeiling: "auto",
      models: [model("small", { isDefault: true }), model("gpt-large")],
      selectedOnlyModels: [model("old")],
      modelLoadError: null,
      ...(rest.options as object | undefined),
    },
  };
  return JSON.parse(
    describeOptions(JSON.stringify(question as unknown as OptionsQuestion)),
  ) as DisplayOptions;
}

const parsed = (json: string | null | undefined): unknown =>
  JSON.parse(json ?? "null");

const draft = JSON.stringify({
  text: "  Look at @src/a.ts please ",
  mentions: [
    {
      start: 10,
      end: 19,
      resource: {
        kind: "path",
        source: "workspace",
        entryKind: "file",
        path: "src/a.ts",
        label: "a.ts",
      },
    },
  ],
  attachments: [{ type: "localImage", path: "att/1.png", name: "1.png" }],
});

const send = (rest = {}) =>
  sendBody(
    JSON.stringify({
      draft,
      execution: null,
      steers: false,
      compactsFirst: false,
      sendAt: null,
      ...rest,
    }),
  );

describe("options", () => {
  it("knows which agents choose where they run", () => {
    expect(options().choosesPlace).toBe(false);
    const cloud = { ...provider, placement: "server" };
    expect(options({ options: { providers: [cloud] } }).choosesPlace).toBe(
      true,
    );
  });

  it("starts out with what the thread has", () => {
    const shown = options();
    expect(shown).toMatchObject({
      model: "gpt-large",
      effort: "xhigh",
      mode: "auto",
      tier: "default",
      triggers: ["/"],
    });
    expect(shown.models.map(({ title }) => title)).toEqual([
      "Small",
      "GPT-Large",
    ]);
    expect(shown.efforts.map(({ title }) => title)).toEqual([
      "Low",
      "Medium",
      "Extra High",
    ]);
    expect(parsed(shown.selection)).toMatchObject({
      executionInputSources: {},
    });
  });

  it("offers no permissions above the machine's", () => {
    const modes = options({ chosen: { permissionMode: "full" } });
    expect(modes.mode).toBe("auto");
    expect(modes.modes.map(({ isDisabled }) => isDisabled)).toEqual([
      false,
      false,
      true,
    ]);
  });

  it("says that everything is chosen once something is", () => {
    const shown = options({ chosen: { model: "small" } });
    expect(parsed(shown.selection)).toMatchObject({
      model: "small",
      executionInputSources: {
        model: "explicit",
        reasoningLevel: "explicit",
        permissionMode: "explicit",
        serviceTier: "explicit",
      },
    });
  });

  it("replaces a model that's gone, and says so", () => {
    const shown = options({ defaults: { ...defaults, model: "gone" } });
    expect(shown.model).toBe("small");
    expect(parsed(shown.selection)).toMatchObject({
      executionInputSources: { model: "explicit" },
    });
  });

  it("has the project's usual model where the chosen one isn't", () => {
    const described = options({
      chosen: { model: "elsewhere", reasoningLevel: "low" },
    });
    expect(described).toMatchObject({ model: "gpt-large", effort: "low" });
  });

  it("keeps the model while the list can't be loaded", () => {
    const shown = options({
      options: {
        models: [],
        selectedOnlyModels: [],
        modelLoadError: {
          providerId: "demo",
          code: "auth_required",
          detail: null,
        },
      },
    });
    expect(shown.model).toBe("gpt-large");
    expect(shown.problem).toBe("Demo needs you to sign in.");
  });

  it("sends nothing of it without the thread's own", () => {
    expect(options({ defaults: null }).selection).toBeNull();
    const shown = options({ defaults: null, isNew: true });
    expect(parsed(shown.selection)).toMatchObject({ model: "small" });
  });

  it("leaves a thread's fixed permissions alone", () => {
    const shown = options({
      isPermissionFixed: true,
      defaults: { ...defaults, permissionMode: "full" },
      chosen: { permissionMode: "accept-edits" },
    });
    expect(shown.modes).toEqual([]);
    expect(parsed(shown.selection)).toMatchObject({ permissionMode: "full" });
  });
});

describe("sending", () => {
  it("sends what the server takes", () => {
    const body = sendMessageRequestSchema.parse(
      JSON.parse(send({ execution: parsed(options().selection) }) ?? ""),
    );
    expect(body.mode).toBe("queue-if-active");
    expect(body.model).toBe("gpt-large");
    expect(body.input).toMatchObject([
      {
        type: "text",
        text: "Look at @src/a.ts please",
        mentions: [{ start: 8, end: 17 }],
      },
      { type: "localImage", path: "att/1.png" },
    ]);
  });

  it("steers, and sends later", () => {
    expect(JSON.parse(send({ steers: true }) ?? "")).toMatchObject({
      mode: "steer-if-active",
    });
    const later = JSON.parse(
      send({ sendAt: 1_800_000_000_000, compactsFirst: true }) ?? "",
    );
    expect(sendMessageRequestSchema.parse(later).sendAt).toBe(
      1_800_000_000_000,
    );
    expect(later.compactFirst).toBeUndefined();
    expect(JSON.parse(send({ compactsFirst: true }) ?? "").compactFirst).toBe(
      true,
    );
  });

  it("has nothing to send without words or files", () => {
    expect(send({ draft: '{"text":" "}' })).toBeNull();
    expect(send({ draft: '{"text":" "}', steers: true })).toBeNull();
  });

  it("puts what wasn't sent before what was written since", () => {
    const merged = JSON.parse(
      mergeUnsent('{"text":"First"}', '{"text":"Second"}') ?? "",
    );
    expect(merged.text).toBe("First\n\nSecond");
  });

  it("goes through earlier messages, each once in a row", () => {
    const entry = (text: string) => ({
      input: [{ type: "text", text, mentions: [] }],
    });
    const drafts = JSON.parse(
      describeHistory(
        JSON.stringify([entry("a"), entry("a"), entry(" "), entry("b")]),
      ),
    ) as string[];
    expect(drafts.map((json) => JSON.parse(json).text)).toEqual(["a", "b"]);
  });
});

const thread = (id: string, title: string, rest = {}) => ({
  id,
  title,
  titleFallback: null,
  projectId: "p1",
  parentThreadId: null,
  environmentId: null,
  environmentName: null,
  environmentBranchName: null,
  environmentHostId: null,
  visibility: "visible",
  archivedAt: null,
  updatedAt: 1,
  latestAttentionAt: 1,
  ...rest,
});

const bootstrap = {
  sections: [{ id: "s1", name: "Theme work" }],
  projects: [
    {
      id: "p1",
      name: "Shop",
      gitRemoteUrl: "https://example.com/shop.git",
      sources: [
        { type: "local_path", hostId: "h1", path: "/shop" },
        { type: "local_path", hostId: "h2", path: "/shop" },
      ],
      threads: [
        thread("t1", "Now"),
        thread("t2", "Theme toggle", {
          environmentId: "e2",
          environmentName: "theme",
        }),
        thread("t3", "Dark theme", { parentThreadId: "t1" }),
        thread("t4", "Theme secret", { visibility: "hidden" }),
      ],
    },
  ],
  personalProject: {
    id: "proj_personal",
    name: "No project",
    gitRemoteUrl: null,
    sources: [],
    threads: [],
  },
};

interface MentionRest {
  paths?: object[];
  trigger?: string;
  query?: string;
  attachments?: object[];
}

function mentions({ paths = [], ...rest }: MentionRest = {}) {
  learnThreads("demo", JSON.stringify(bootstrap));
  const answer = JSON.parse(
    suggestMentions(
      JSON.stringify({
        server: "demo",
        trigger: "@",
        query: "theme",
        threadId: "t1",
        projectId: "p1",
        environmentId: null,
        attachments: [],
        finds: [{ asked: "theme", paths, storage: [], plugins: [] }],
        shown: [],
        isAll: true,
        ...rest,
      }),
    ),
  ) as SuggestionAnswer;
  return answer.groups;
}

describe("suggestions", () => {
  it("finds threads, sections and files", () => {
    const groups = mentions({
      paths: [
        {
          kind: "directory",
          path: "src/theme",
          name: "theme",
          folderPath: null,
          score: 9,
          positions: [],
        },
      ],
    });
    expect(groups.map(({ title }) => title)).toEqual([
      "Folder",
      "Threads",
      "Sections",
    ]);
    expect(groups[0]?.items[0]).toMatchObject({
      text: "@src/theme/",
    });
    expect(parsed(groups[0]?.items[0]?.resource)).toMatchObject({
      kind: "path",
      path: "src/theme",
      label: "theme",
    });
    expect(groups[1]?.items.map(({ text }) => text)).toEqual([
      "@thread:t2",
      "@thread:t3",
    ]);
  });

  it("lists a file once, from a server that knows no folders", () => {
    const file = {
      kind: "file",
      path: "src/theme.ts",
      name: "theme.ts",
      score: 1,
      positions: [],
    };
    const groups = mentions({ paths: [file, file] });
    const files = groups.find(({ title }) => title === "Folder");
    expect(files?.items.map(({ text }) => text)).toEqual(["@src/theme.ts"]);
  });

  it("finds only threads for a #", () => {
    const groups = mentions({ trigger: "#" });
    expect(groups.map(({ title }) => title)).toEqual(["Threads"]);
  });

  it("suggests what's attached before anything is written", () => {
    const attachments = [
      { type: "localFile", path: "a/notes.txt", name: "notes.txt" },
    ];
    expect(mentions({ query: "", attachments })).toMatchObject([
      { title: "Attachments", items: [{ text: "@notes.txt" }] },
    ]);
  });

  it("knows the agent's commands and skills", () => {
    const commands = ["compact", "release"].map((name) => ({
      name,
      source: name === "release" ? "skill" : "command",
      origin: name === "release" ? "project" : "builtin",
      description: null,
      argumentHint: null,
      submitOnSelect: name === "compact",
    }));
    const suggest = (rest: object) =>
      (
        JSON.parse(
          suggestCommands(
            JSON.stringify({
              trigger: "/",
              query: "",
              isNew: false,
              commands,
              options: { providers: [provider] },
              providerId: "demo",
              ...rest,
            }),
          ),
        ) as SuggestionAnswer
      ).groups
        .flatMap(({ items }) => items)
        .map(({ title }) => title);
    expect(suggest({}).sort()).toEqual(["/compact", "/plan", "/release"]);
    expect(suggest({ isNew: true }).sort()).toEqual(["/plan", "/release"]);
    expect(suggest({ trigger: "$" })).toEqual(["$release"]);
    expect(suggest({ query: "relaese" })).toEqual(["/release"]);
  });
});

const place = (id: string, requires = {}, rest = {}) => ({
  id,
  displayName: id,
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

const host = (id: string, rest = {}) => ({
  id,
  name: id,
  type: "persistent",
  status: "connected",
  ...rest,
});

function places(
  rest = {},
): Omit<DisplayPlaces, "environment"> & { environment: unknown } {
  const shown = JSON.parse(
    describePlaces(
      JSON.stringify({
        projectId: "p1",
        bootstrap,
        primaryHostId: "h1",
        isWithoutPlace: false,
        chosen: {},
        hosts: [host("h1"), host("h2"), host("h3")],
        providers: [
          place("project-checkout", { projectCheckout: true }),
          place(
            "git-worktree",
            { gitCheckout: true },
            { inputs: {}, acceptsEmptyInputs: false },
          ),
          place("personal-workspace", { projectless: true }),
          place("strange", {}, { inputs: {}, acceptsEmptyInputs: false }),
          place("cloud", {}, { machineProviderId: "cloud" }),
        ],
        ...rest,
      }),
    ),
  ) as DisplayPlaces;
  return { ...shown, environment: parsed(shown.environment) };
}

describe("places", () => {
  it("starts in the project's folder on the usual machine", () => {
    const shown = places();
    expect(shown.places.map(({ id }) => id)).toEqual([
      "project-checkout",
      "git-worktree",
      "reuse",
    ]);
    expect(shown.machines.map(({ id }) => id)).toEqual(["h1", "h2"]);
    expect(shown.environment).toEqual({
      type: "provider",
      environmentProviderId: "project-checkout",
      machine: { type: "existing", hostId: "h1" },
      inputs: null,
    });
  });

  it("makes a worktree from a branch", () => {
    const chosen = { place: "git-worktree", hostId: "h2", branch: "next" };
    const shown = places({ chosen });
    expect(shown.hasBranch).toBe(true);
    expect(shown.environment).toMatchObject({
      machine: { hostId: "h2" },
      inputs: { branch: { kind: "named", name: "next" } },
    });
  });

  it("has the usual place where the chosen one can't be", () => {
    const unavailable = { status: "unavailable", message: "No git branch" };
    const shown = places({
      chosen: { place: "git-worktree" },
      providers: [
        place("project-checkout", { projectCheckout: true }),
        place(
          "git-worktree",
          { gitCheckout: true },
          { machineAvailability: { h1: unavailable, h2: unavailable } },
        ),
      ],
    });
    expect(shown).toMatchObject({
      place: "project-checkout",
      environment: { environmentProviderId: "project-checkout" },
    });
  });

  it("goes on where a thread was", () => {
    expect(places({ chosen: { place: "reuse" } })).toMatchObject({
      worktree: "e2",
      environment: { type: "reuse", environmentId: "e2" },
    });
  });

  it("has a place of its own without a project", () => {
    expect(places({ projectId: "proj_personal" })).toMatchObject({
      place: "personal-workspace",
      environment: { environmentProviderId: "personal-workspace" },
    });
  });

  it("starts a thread the server takes", () => {
    const shown = options({ defaults: null, isNew: true });
    const body = createBody(
      JSON.stringify({
        draft,
        projectId: "p1",
        providerId: "demo",
        execution: parsed(shown.selection),
        chosen: { reasoningLevel: "low" },
        environment: places().environment,
        sendAt: null,
      }),
    );
    expect(
      createThreadRequestSchema.parse(JSON.parse(body ?? "")),
    ).toMatchObject({
      projectId: "p1",
      model: "small",
      executionInputSources: { reasoningLevel: "explicit" },
    });
  });
});
