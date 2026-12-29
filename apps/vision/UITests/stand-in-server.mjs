import http from "node:http";
import net from "node:net";
import { setTimeout } from "node:timers/promises";
import {
  ARCHIVED,
  loseEnvironment,
  lostEnvironment,
  MOVED,
  restoreArchive,
  setArchived,
  setPlace,
  withArchived,
} from "./stand-in-archive.mjs";
import {
  coverAnswers,
  coverPicture,
  restoreCovers,
} from "./stand-in-covers.mjs";
import {
  beginCrowd,
  crowdAnswers,
  readInCrowd,
  saidInCrowd,
  stepInCrowd,
  threadInCrowd,
  withCrowd,
} from "./stand-in-crowd.mjs";
import {
  decisionAnswers,
  decisionImage,
  leaveCardOut,
  notesOf,
  outputOf,
  restoreDecisions,
} from "./stand-in-decisions.mjs";
import { addFailure, fails, setFailures } from "./stand-in-failures.mjs";
import { folder } from "./stand-in-folders.mjs";
import { homeSection } from "./stand-in-home.mjs";
import { holdLine, isLine, restoreLine } from "./stand-in-line.mjs";
import {
  answerOf,
  contextPath,
  hasPlugin,
  hasVoice,
  setWaiting,
} from "./stand-in-queue.mjs";
import {
  endRun,
  answerPending,
  hasRows,
  hear,
  heardAnswers,
  isPending,
  restorePending,
  setPending,
  outputAt,
  startOfJob,
  timelineChange,
  withBusy,
} from "./stand-in-pending.mjs";
import {
  isPrompt,
  keptFile,
  promptAnswer,
  restorePrompts,
  withCheckouts,
} from "./stand-in-prompts.mjs";
import {
  awaitOrder,
  forgetting,
  reportBegun,
  startOver,
} from "./stand-in-rehearsal.mjs";
import { linkAnswers, pageAt } from "./stand-in-links.mjs";
import { GONE, PUT_AWAY } from "./stand-in-looks.mjs";
import { pictureAt } from "./stand-in-pictures.mjs";
import { takeShots } from "./stand-in-shots.mjs";
import { restoreSurfaces, surfaceCalls } from "./stand-in-surfaces.mjs";
import {
  isAboutProjects,
  projectAnswer,
  projectAnswers,
  restoreProjects,
  withProjects,
} from "./stand-in-projects.mjs";
import {
  projectPicture,
  projectPictureAnswers,
} from "./stand-in-project-pictures.mjs";
import { rexSession, withRex } from "./stand-in-rex.mjs";
import { detailOf, previews, quietTimeline } from "./stand-in-rows.mjs";
import {
  listIssues,
  restoreSearch,
  searchPaths,
  searchWork,
} from "./stand-in-search.mjs";
import {
  besideThread,
  changeTabs,
  gitAnswers,
  openElsewhere,
  restoreSide,
} from "./stand-in-side.mjs";
import {
  queueAnswer,
  setTalk,
  talkContextPath,
  talkPlugin,
} from "./stand-in-talk.mjs";
import { hasWater, restoreWater, setWater } from "./stand-in-water.mjs";
import {
  aboutThread,
  archivedThreads,
  foundThreads,
  gitStatus,
  leaveUnread,
  listedThread,
  makeLatest,
  noteSent,
  notificationAnswers,
  pullRequestAnswers,
  restoreThreads,
  setAtWork,
  setParent,
  sentMessages,
  shelfAnswers,
  shelfSettings,
  pin,
  refusePins,
  threadRoutes,
  withChanges,
  withPlace,
  withThreads,
} from "./stand-in-threads.mjs";
import { topicAnswers } from "./stand-in-topics.mjs";

const [port, upstreamPort] = process.argv.slice(2).map(Number);
if (!port || !upstreamPort) {
  console.error("usage: node stand-in-server.mjs <port> <demo server port>");
  process.exit(1);
}

let visits = 0;
const widths = [];
function newVisitor() {
  visits += 1;
  return `stand-in-${port}-${Date.now()}-${visits}`;
}

const DEMO = {
  host: `127.0.0.1:${upstreamPort}`,
  "cf-connecting-ip": newVisitor(),
};

function restoreAll() {
  widths.length = 0;
  DEMO["cf-connecting-ip"] = newVisitor();
  restoreArchive();
  restoreCovers();
  restoreDecisions();
  restorePending();
  restoreProjects();
  restorePrompts();
  restoreThreads();
  setWaiting();
  restoreSearch();
  restoreSide();
  restoreSurfaces();
  restoreWater();
  setTalk(false);
}

const commands = [
  ...Array.from({ length: 30 }, (_, index) => ({
    name: `recipe-${index + 1}`,
    source: "skill",
    description: `Bake the cake number ${index + 1}`,
  })),
  { name: "review", source: "command", description: "Review local changes" },
].map((command) => ({
  origin: "user",
  argumentHint: null,
  submitOnSelect: false,
  ...command,
}));
const PARENT = "thr_demo00000002";
const CHILD = "thr_demo00000003";
const CANNOT_BE_SENT = "Deploy a preview";
const PAIRING_CODE = "ABCD-1234";
const CREDENTIAL = "device-secret";
const SESSION = "bbs=signed-in";
const CONNECT_HOST = "localhost";
const PAIRED_HOST = "bee.localhost";

const automations_overview = () => ({
  automations: [
    ["Nightly look", "agent", 3, "thr_demo00000002"],
    ["Measure again", "agent", 4, PUT_AWAY],
    ["Water the plants", "agent", 5, GONE],
    ["Collect the numbers", "agent", 26, undefined],
    ["Tidy the caches", "script", 1, undefined],
  ].map(([name, mode, hours, targetThreadId], index) => ({
    automation: {
      id: `auto_next${index}`,
      name,
      enabled: true,
      nextRunAt: Date.now() + hours * 3600e3,
      execution: { mode, targetThreadId },
    },
    project: { id: "proj_demo00000001", name: "Demo" },
  })),
});

const listShares = () =>
  [4631, 5173].map((port) => ({
    hostId: "host_studio",
    hostName: "Studio",
    port,
    createdAt: 1,
    url: `https://demo--${port}.example.com`,
  }));

const pluginAnswers = {
  "bb--git": { status: gitStatus, ...gitAnswers },
  "bb--github-pr-status": pullRequestAnswers,
  "inline-vis": previews,
  "push-notifications": notificationAnswers,
  unfurl: linkAnswers,
  rex: { open: rexSession },
  connect: { listShares },
  a2ui: surfaceCalls,
  decisions: {
    ...decisionAnswers,
    ...shelfAnswers,
    ...coverAnswers,
    ...projectAnswers,
    ...projectPictureAnswers,
    ...topicAnswers,
    searchWork,
    listIssues,
  },
  automations: {
    automations_overview,
    automations_list: ({ targetThreadId }) =>
      targetThreadId === "thr_demo00000002"
        ? [{ id: "auto_demo1", name: "Nightly look", enabled: false }]
        : [],
  },
};

const threadLists = {
  "/api/v1/threads": archivedThreads,
  "/api/v1/threads/search": foundThreads,
};
let isCrowded = false;
let patience = 0;
const callOf = (plugin, method) => {
  if (method === "listWork" && !hasWater()) return undefined;
  return (
    (isCrowded && crowdAnswers[plugin]?.[method]) ||
    pluginAnswers[plugin]?.[method]
  );
};

const voicePlugin = `<script>
  addEventListener("DOMContentLoaded", function () {
    var toolbar = window.bb && window.bb.native && window.bb.native.toolbar;
    if (!toolbar) return;
    var state = "idle";
    var show = function () {
      var isLive = state !== "idle";
      toolbar.set("voice", {
        title: { idle: "Talk to DoubbleV", live: "Mute", muted: "Unmute" }[state],
        symbol: { idle: "waveform", live: "mic.fill", muted: "mic.slash.fill" }[state],
        isOn: isLive,
        menu: isLive ? [{ id: "stop", title: "Hang up", symbol: "phone.down", isDestructive: true }] : [],
        onSelect: function (choice) {
          state = choice === "stop" ? "idle" : state === "live" ? "muted" : "live";
          show();
        },
      });
    };
    show();
  });
</script>`;

function answer(response, body, status = 200) {
  if (Buffer.isBuffer(body)) {
    response.writeHead(status, { "content-type": "application/octet-stream" });
    response.end(body);
    return;
  }
  response.writeHead(status, { "content-type": "application/json" });
  response.end(JSON.stringify(body));
}

async function readBytes(stream) {
  const chunks = [];
  for await (const chunk of stream) chunks.push(chunk);
  return Buffer.concat(chunks);
}

const read = async (stream) => (await readBytes(stream)).toString("utf8");

async function answerConnect(host, request, response) {
  if (host === CONNECT_HOST && request.url === "/api/connect/redeem-machine") {
    const { code } = JSON.parse(await read(request));
    if (code !== PAIRING_CODE) answer(response, { error: "invalid" }, 404);
    else
      answer(response, {
        credential: CREDENTIAL,
        machineId: "machine",
        serverUrl: `http://${PAIRED_HOST}:${port}`,
      });
    return true;
  }
  if (host !== PAIRED_HOST) return false;
  if (request.url === "/api/connect/desktop-session") {
    if (request.headers["x-bb-connect-machine"] !== CREDENTIAL)
      answer(response, {}, 401);
    else {
      const [name, value] = SESSION.split("=");
      const expiresAt = Date.now() + 60 * 60 * 1000;
      answer(response, {
        cookie: { domain: PAIRED_HOST, expiresAt, name, value },
      });
    }
    return true;
  }
  if (request.url === "/api/connect/servers") {
    answer(response, { servers: [{ handle: "bee", name: "Bee", live: true }] });
    return true;
  }
  if (request.headers.cookie?.includes(SESSION)) return false;
  answer(response, { error: "sign in" }, 401);
  return true;
}

function forward(request, response, change, body) {
  const headers = {
    ...request.headers,
    ...DEMO,
    "accept-encoding": "identity",
  };
  delete headers["if-none-match"];
  const { method, url: path } = request;
  const upstream = http.request(
    { host: "127.0.0.1", port: upstreamPort, path, method, headers },
    async (result) => {
      if (change && result.statusCode === 200) {
        answer(response, change(JSON.parse(await read(result))));
        return;
      }
      const isPage = result.headers["content-type"]?.startsWith("text/html");
      if (isPage) delete result.headers["content-length"];
      if (path.startsWith("/assets/"))
        result.headers["cache-control"] = "public, max-age=31536000, immutable";
      response.writeHead(result.statusCode, result.headers);
      if (isPage) {
        const page = await read(result);
        response.end(
          page.replace("<head>", `<head>${forgetting()}`) +
            (talkPlugin() ?? voicePlugin) +
            homeSection,
        );
      } else result.pipe(response);
    },
  );
  upstream.on("error", () => answer(response, { error: "upstream" }, 502));
  if (body === undefined) request.pipe(upstream);
  else upstream.end(body);
}

const sockets = new Set();

function announce(id, changes) {
  const text = JSON.stringify({
    type: "changed",
    entity: "thread",
    id,
    changes,
  });
  const frame = Buffer.concat([
    Buffer.from([0x81, 126, text.length >> 8, text.length & 255]),
    Buffer.from(text),
  ]);
  for (const socket of sockets) socket.write(frame);
}

function controlOf(request, response) {
  if (request.url === "/stand-in/next") {
    return async () => awaitOrder(response);
  }
  if (request.url === "/stand-in/start-over" && request.method === "POST") {
    return async () => {
      const {
        pending,
        leftOut,
        crowded,
        dry,
        pinned = [],
        waiting,
        talks,
        failing,
        ...order
      } = JSON.parse(await read(request));
      restoreAll();
      restoreLine(talks);
      patience = 0;
      setFailures(failing);
      setTalk(talks === true, waiting === "pictures");
      setWaiting(waiting ?? undefined);
      isCrowded = crowded;
      setWater(dry !== true);
      if (isCrowded) beginCrowd();
      for (const [id, names] of Object.entries(pending)) {
        if (names.rows?.length > 0) leaveUnread(id);
        if (names.work?.includes("running")) setAtWork(id);
        if (names.work?.includes("child")) setParent(CHILD, id);
        setPending(id, names);
      }
      for (const id of leftOut) leaveCardOut(id);
      for (const id of pinned.toReversed()) pin(id);
      answer(response, { hasBegun: await startOver(order) });
    };
  }
  const crowd = /^\/stand-in\/crowd\/(on|off)$/.exec(request.url);
  if (crowd && request.method === "POST") {
    return async () => {
      isCrowded = crowd[1] === "on";
      if (isCrowded) beginCrowd();
      answer(response, { ok: true });
    };
  }
  if (request.url === "/stand-in/refuse-pins" && request.method === "POST") {
    return async () => {
      refusePins();
      answer(response, { ok: true });
    };
  }
  if (request.url === "/stand-in/shots" && request.method === "POST") {
    return async () => {
      await takeShots(JSON.parse(await read(request)));
      answer(response, { ok: true });
    };
  }
  if (request.url === "/stand-in/begun" && request.method === "POST") {
    return async () => {
      reportBegun();
      answer(response, { ok: true });
    };
  }
  const place = /^\/stand-in\/pending\/(\w+)$/.exec(request.url);
  if (place && request.method === "POST") {
    return async () => {
      const changes = setPending(place[1], JSON.parse(await read(request)));
      announce(place[1], changes);
      answer(response, { ok: true });
    };
  }
  const archive = /^\/stand-in\/(archive|lose)\/(\w+)$/.exec(request.url);
  if (archive && request.method === "POST") {
    return async () => {
      const [, change, id] = archive;
      if (change === "lose") loseEnvironment(id);
      else setArchived(id, true);
      announce(id, ARCHIVED);
      answer(response, { ok: true });
    };
  }
  const site = /^\/stand-in\/place\/(\w+)\/(gone|back)$/.exec(request.url);
  if (site && request.method === "POST") {
    return async () => {
      setPlace(site[1], site[2] === "back");
      announce(site[1], MOVED);
      answer(response, { ok: true });
    };
  }
  if (request.url === "/stand-in/fail" && request.method === "POST") {
    return async () => {
      addFailure(JSON.parse(await read(request)));
      answer(response, { ok: true });
    };
  }
  if (request.url === "/stand-in/recover" && request.method === "POST") {
    return async () => {
      setFailures();
      answer(response, { ok: true });
    };
  }
  if (request.url.startsWith("/stand-in/pages/")) {
    return async () => {
      const page = pageAt(request.url.slice("/stand-in/pages/".length));
      const type = { "content-type": "text/html; charset=utf-8" };
      response.writeHead(page ? 200 : 404, type).end(page ?? "Not found");
    };
  }
  if (request.url === "/stand-in/sent") {
    return async () => answer(response, sentMessages());
  }
  const opened = /^\/stand-in\/open\/(\w+)\/(.+)$/.exec(request.url);
  if (opened && request.method === "POST") {
    return async () => {
      openElsewhere(opened[1], decodeURIComponent(opened[2]));
      announce(opened[1], ["tabs-changed"]);
      answer(response, { ok: true });
    };
  }
  const latest = /^\/stand-in\/latest\/(\w+)$/.exec(request.url);
  if (latest && request.method === "POST") {
    return async () => {
      makeLatest(latest[1]);
      answer(response, { ok: true });
    };
  }
  const seen = /^\/stand-in\/read\/(\w+)$/.exec(request.url);
  if (seen && request.method === "POST") {
    return async () => {
      readInCrowd(seen[1]);
      announce(seen[1], ["read-state-changed"]);
      answer(response, { ok: true });
    };
  }
  const slow = /^\/stand-in\/slow\/(\d+)$/.exec(request.url);
  if (slow && request.method === "POST") {
    return async () => {
      patience = Number(slow[1]);
      answer(response, { ok: true });
    };
  }
  const queue = /^\/stand-in\/queue\/(\w+)$/.exec(request.url);
  if (queue && request.method === "POST") {
    return async () => {
      const decide = queueAnswer(queue[1]);
      answer(response, decide(JSON.parse(await read(request))));
    };
  }
  if (request.url === "/stand-in/opened" && request.method === "POST") {
    return async () => {
      hear({ opened: await read(request) });
      answer(response, { ok: true });
    };
  }
  if (request.url === "/stand-in/widths") {
    return async () => {
      if (request.method === "POST")
        widths.push(JSON.parse(await read(request)));
      answer(response, widths);
    };
  }
  if (request.url === "/stand-in/heard") {
    return async () => answer(response, heardAnswers());
  }
  return null;
}

function answerListed(id, rest, params) {
  const thread = (isCrowded && threadInCrowd(id)) || listedThread(id);
  if (!thread) return null;
  if (rest === "") {
    const status = thread.runtime.displayStatus;
    return { ...thread, status, canEditMessages: false };
  }
  if (rest === "interactions" || rest === "queued-messages") return [];
  if (rest !== "timeline" || params.has("segmentLimit")) return null;
  const said = isCrowded ? saidInCrowd(id) : outputOf(id).output;
  const timeline = quietTimeline(thread, said);
  const { rows = [], ...step } = (isCrowded && stepInCrowd(id, 0)) || {};
  return { ...timeline, ...step, rows: [...timeline.rows, ...rows] };
}

async function respond(request, response) {
  const isApp = request.headers["user-agent"]?.includes("CFNetwork") ?? false;
  const isControl = request.url.startsWith("/stand-in/");
  if (!isControl && fails(request, response, isApp)) return;
  const host = (request.headers.host ?? "").split(":")[0];
  if (await answerConnect(host, request, response)) return;
  const control = controlOf(request, response);
  if (control) {
    await control();
    return;
  }
  if (isApp && patience > 0) await setTimeout(patience);
  const [path] = request.url.split("?");
  const { searchParams } = new URL(request.url, "http://localhost");
  const rpc = /^\/api\/v1\/plugins\/([\w-]+)\/rpc\/([\w.]+)$/.exec(path);
  const usual = rpc && callOf(rpc[1], rpc[2]);
  const call =
    rpc?.[1] === "decisions"
      ? (queueAnswer(rpc[2]) ?? answerOf(rpc[2], usual))
      : usual;
  if (isApp && call) {
    const body = await read(request);
    answer(response, {
      ok: true,
      result: await call(body ? JSON.parse(body) : {}),
    });
    return;
  }
  if (isApp && rpc) {
    answer(response, { code: "not_found", message: "No such method" }, 404);
    return;
  }
  if (isApp && hasPlugin() && path === "/api/v1/plugins/decisions/settings") {
    answer(response, shelfSettings);
    return;
  }
  if (isApp && path === "/api/v1/plugins/shell-summary") {
    forward(request, response, withRex);
    return;
  }
  const beside = request.method === "GET" && besideThread(path, searchParams);
  if (beside) {
    answer(response, ...beside);
    return;
  }
  if (/^\/api\/v1\/projects\/[^/]+\/commands$/.test(path)) {
    answer(response, { commands });
    return;
  }
  if (/^\/api\/v1\/hosts\/[^/]+\/directory$/.test(path)) {
    answer(response, folder(searchParams.get("path") ?? undefined));
    return;
  }
  if (path === "/api/v1/threads/cascade") {
    const { threadIds } = JSON.parse(await read(request));
    const cascade = (id) => (id === PARENT ? [CHILD] : []);
    answer(response, {
      threads: threadIds.map((threadId) => ({
        threadId,
        cascadeThreadIds: cascade(threadId),
      })),
    });
    return;
  }
  if (isApp && path === "/api/v1/system/voice-transcription") {
    hear({ voice: (await read(request)).includes('name="file"') });
    if (hasVoice()) answer(response, { text: "Rather the darker one." });
    else answer(response, { code: "not_configured" }, 501);
    return;
  }
  if (isApp && isAboutProjects(request.method, path)) {
    const body = await read(request);
    answer(response, ...projectAnswer(request.method, path, body));
    return;
  }
  if (isApp && isPrompt(request.method, path)) {
    const body = await readBytes(request);
    answer(response, ...promptAnswer(request.method, path, searchParams, body));
    return;
  }
  if (isApp && threadLists[path]) {
    answer(response, threadLists[path](searchParams));
    return;
  }
  const paths = /^\/api\/v1\/projects\/([^/]+)\/paths$/.exec(path);
  if (isApp && paths) {
    answer(response, searchPaths(paths[1], searchParams));
    return;
  }
  const kept =
    path.endsWith("/attachments/content") && keptFile(searchParams.get("path"));
  if (kept) {
    response.writeHead(200, { "content-type": kept.mimeType });
    response.end(kept.content);
    return;
  }
  if (path === "/api/v1/threads") {
    forward(request, response, (threads) =>
      withBusy(withArchived(threads)).map((child) =>
        child.id === CHILD ? { ...child, parentThreadId: PARENT } : child,
      ),
    );
    return;
  }
  if (isApp && path === "/api/v1/plugins/decisions/http/decision-image") {
    const index = searchParams.get("contextIndex");
    if (index !== null) {
      const [threadId, itemId] = ["threadId", "itemId"].map((name) =>
        searchParams.get(name),
      );
      const place = [threadId, itemId, Number(index)];
      const picture = pictureAt(
        talkContextPath(...place) ?? contextPath(...place),
      );
      if (!picture) answer(response, { code: "not_found" }, 404);
      else response.writeHead(200, { "content-type": "image/*" }).end(picture);
      return;
    }
    request.url = decisionImage(Number(searchParams.get("index")));
  }
  if (isApp && path === "/api/v1/plugins/decisions/http/cover-picture") {
    const hash = searchParams.get("hash");
    const picture = projectPicture(hash) ?? coverPicture(hash);
    response.writeHead(200, { "content-type": "image/png" }).end(picture);
    return;
  }
  if (path === "/api/v1/plugins/unfurl/http/img") {
    const picture = pictureAt(searchParams.get("u"));
    response.writeHead(200, { "content-type": "image/png" }).end(picture);
    return;
  }
  const thread = /^\/api\/v1\/threads\/([^/]+)\/?(.*)$/.exec(path);
  if (thread?.[2] === "stop" && hasRows(thread[1])) {
    endRun(thread[1]);
    answer(response, ...threadRoutes["POST stop"](thread[1]));
    announce(thread[1], ["status-changed"]);
    return;
  }
  if (thread && isPending(thread[1], thread[2])) {
    const body = await read(request);
    const [, id, rest] = thread;
    const reply = answerPending(
      request.method,
      id,
      rest,
      body ? JSON.parse(body) : {},
    );
    if (reply) answer(response, reply.body, reply.status);
    else answer(response, { code: "not_found", message: "Not found" }, 404);
    if (reply?.changes) announce(id, reply.changes);
    return;
  }
  if (isApp && thread?.[2] === "output") {
    const said = isCrowded && saidInCrowd(thread[1]);
    answer(response, said ? { output: said } : outputOf(thread[1]));
    return;
  }
  if (isApp && thread?.[2] === "plugin-metadata") {
    answer(response, notesOf(thread[1]));
    return;
  }
  if (request.method === "PUT" && thread?.[2] === "tabs") {
    const [body, status] = changeTabs(
      thread[1],
      JSON.parse(await read(request)),
    );
    answer(response, body, status);
    if (status === 200) announce(thread[1], ["tabs-changed"]);
    return;
  }
  const about = lostEnvironment(path) ?? (isApp && aboutThread(path));
  if (about) {
    answer(response, about);
    return;
  }
  if (isApp && thread?.[2] === "send") {
    const body = await read(request);
    const message = JSON.parse(body);
    if (message.input[0].text === CANNOT_BE_SENT) {
      answer(
        response,
        { code: "offline", message: "The host is offline" },
        503,
      );
      return;
    }
    noteSent(thread[1], message);
    if (message.sendAt && thread[1].startsWith("thr_flock")) {
      hear({ held: message.input[0].text, thread: thread[1] });
      const queuedMessage = { id: `qmsg_${message.sendAt}` };
      answer(response, { ok: true, delivery: "queued", queuedMessage });
      return;
    }
    if (thread[1].startsWith("thr_demo"))
      forward(request, response, null, body);
    else answer(response, { ok: true, delivery: "sent" });
    return;
  }
  const isTakenBack =
    request.method === "DELETE" && thread?.[2].startsWith("queued-messages/");
  if (isApp && isTakenBack && thread[1].startsWith("thr_flock")) {
    hear({ takenBack: thread[1] });
    answer(response, { ok: true });
    return;
  }
  const route = thread && threadRoutes[`${request.method} ${thread[2]}`];
  if (isApp && thread && (route || request.method !== "GET")) {
    const id = thread[1];
    const body = await read(request);
    if (route) answer(response, ...route(id, body ? JSON.parse(body) : {}));
    else answer(response, { code: "not_found", message: "Not found" }, 404);
    return;
  }
  if (thread && request.method === "POST" && thread[2] === "unarchive") {
    setArchived(thread[1], false);
    announce(thread[1], ARCHIVED);
    answer(response, { ok: true });
    return;
  }
  if (thread && request.method === "PATCH") {
    hear({ thread: thread[1], ...JSON.parse(await read(request)) });
    answer(response, { ok: true });
    return;
  }
  const printed =
    thread?.[2].startsWith("host-files/") &&
    outputAt(thread[2].slice("host-files".length));
  if (printed) {
    response.writeHead(200, { "content-type": "text/plain" }).end(printed);
    return;
  }
  const file = thread && /^host-files(\/demo\/pictures\/.*)$/.exec(thread[2]);
  if (file) {
    const picture = pictureAt(decodeURIComponent(file[1]));
    if (!picture) answer(response, { code: "not_found" }, 404);
    else response.writeHead(200, { "content-type": "image/png" }).end(picture);
    return;
  }
  const isOwn =
    isApp && request.method === "GET" && !thread?.[1].startsWith("thr_demo");
  const listed =
    isOwn && thread && answerListed(thread[1], thread[2], searchParams);
  if (listed) {
    answer(response, listed);
    return;
  }
  const detail =
    thread?.[2] === "timeline/turn-summary-details" &&
    (startOfJob(thread[1], searchParams.get("turnId")) ??
      detailOf(searchParams.get("itemId")));
  if (detail) {
    answer(response, detail);
    return;
  }
  const step =
    isCrowded && thread?.[2] === "timeline"
      ? stepInCrowd(thread[1], Number(searchParams.get("segmentLimit")))
      : null;
  if (step) {
    answer(response, step);
    return;
  }
  if (thread?.[2] === "timeline" && hasRows(thread[1])) {
    const { searchParams } = new URL(request.url, "http://localhost");
    searchParams.delete("afterTag");
    request.url = `${path}?${searchParams}`;
    forward(request, response, timelineChange(thread[1]));
    return;
  }
  const isList = path === "/api/v1/sidebar-bootstrap";
  const isAbout = isList || (request.method === "GET" && thread?.[2] === "");
  const list = isCrowded ? withCrowd : withThreads;
  const withParent = (about) =>
    about.id === CHILD ? { ...about, parentThreadId: PARENT } : about;
  const change = (about) => {
    if (!isApp)
      return withBusy(
        withArchived(isList ? about : withParent(withPlace(about))),
      );
    if (isList) return withBusy(withCheckouts(list(withProjects(about))));
    return withBusy(withChanges(withArchived(about)));
  };
  forward(request, response, isAbout ? change : null);
}

const server = http.createServer(async (request, response) => {
  try {
    await respond(request, response);
  } catch (error) {
    if (error.code !== "ECONNRESET") throw error;
  }
});

process.on("unhandledRejection", (error) => console.error(error));

server.on("upgrade", (request, socket, head) => {
  if (isLine(request)) {
    holdLine(request, socket, head, hear);
    return;
  }
  const upstream = net.connect(upstreamPort, "127.0.0.1", () => {
    const headers = { ...request.headers, ...DEMO };
    const lines = Object.entries(headers).map(
      ([name, value]) => `${name}: ${value}`,
    );
    upstream.write(
      `${request.method} ${request.url} HTTP/1.1\r\n${lines.join("\r\n")}\r\n\r\n`,
    );
    upstream.write(head);
    upstream.pipe(socket).pipe(upstream);
    upstream.once("data", () => sockets.add(socket));
  });
  socket.on("close", () => sockets.delete(socket));
  upstream.on("error", () => socket.destroy());
  socket.on("error", () => upstream.destroy());
});

server.listen(port, "127.0.0.1", () => {
  console.log(`http://127.0.0.1:${port}, pairing code ${PAIRING_CODE}`);
});
