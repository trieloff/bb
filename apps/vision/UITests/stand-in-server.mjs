import http from "node:http";
import net from "node:net";
import { decisionAnswers, decisionImage } from "./stand-in-decisions.mjs";

const [port, upstreamPort] = process.argv.slice(2).map(Number);
if (!port || !upstreamPort) {
  console.error("usage: node stand-in-server.mjs <port> <demo server port>");
  process.exit(1);
}

const PAIRING_CODE = "ABCD-1234";
const CREDENTIAL = "device-secret";
const SESSION = "bbs=signed-in";
const CONNECT_HOST = "localhost";
const PAIRED_HOST = "bee.localhost";

const liveThreads = [
  { title: "Migrate billing to the new API", status: "active", children: 2 },
  { title: "Review the release notes", asks: true },
  { title: "Upgrade the iOS build", status: "error" },
  { title: "Write onboarding docs", isUnread: true },
  { title: "Profile the slow dashboard", status: "active" },
].map((thread, index) => ({ id: `thr_live_${index}`, ...thread }));

const week = [null, 0.4, 0.6, 2.5, 1.2, null, 0.8, 0.5, 3, 9, 14, 6, 21, 40];
const coordinators = [
  {
    title: "Webshop Coordinator",
    status: "active",
    headline: "Triage plan for the open issues waits on two answers",
    openQuestions: 2,
    metrics: [3, 1, 0, 90],
    mttr: week,
  },
  {
    title: "Billing Coordinator",
    isUnread: true,
    headline: "Queue 214 once CI is green",
    openQuestions: 0,
    metrics: [2, 0, 2, 9],
    mttr: week.map((hours) => hours && hours / 20),
  },
  {
    title: "Release Agent",
    headline: "Waiting for the next release",
    openQuestions: 0,
    metrics: [0, 0, 0, 2],
    mttr: [],
  },
].map((thread, index) => ({ id: `thr_coordinator_${index}`, ...thread }));

const pluginAnswers = {
  ...decisionAnswers,
  listCoordinators: () => ({
    coordinators: coordinators.map(
      ({ id, headline, openQuestions, metrics, mttr }) => {
        const [prOpen, prDraft, prFailing, issuesOpen] = metrics;
        return {
          threadId: id,
          headline,
          openQuestions,
          openThreads: 1,
          metrics: { prOpen, prDraft, prFailing, issuesOpen, mttr },
        };
      },
    ),
  }),
  listLifecycle: () => ({ rows: [] }),
};

const voicePlugin = `<script>
  addEventListener("DOMContentLoaded", function () {
    var toolbar = window.bb && window.bb.native && window.bb.native.toolbar;
    if (!toolbar) return;
    var state = "idle";
    var show = function () {
      var isLive = state !== "idle";
      toolbar.set("voice", {
        title: { idle: "Talk to bb", live: "Mute", muted: "Unmute" }[state],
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

const changes = new Map();

function changeOf(id) {
  if (!changes.has(id)) changes.set(id, {});
  return changes.get(id);
}

function answer(response, body, status = 200) {
  response.writeHead(status, { "content-type": "application/json" });
  response.end(JSON.stringify(body));
}

async function read(stream) {
  const chunks = [];
  for await (const chunk of stream) chunks.push(chunk);
  return Buffer.concat(chunks).toString("utf8");
}

const threadRoutes = {
  "GET child-summary": (id) => {
    const count = liveThreads.find((thread) => thread.id === id)?.children ?? 0;
    return [{ nonDeletedChildCount: count, unarchivedDescendantCount: count }];
  },
  "POST read": (id) => change(id, { lastReadAt: Date.now() }),
  "POST unread": (id) => change(id, { lastReadAt: 0 }),
  "POST pin": (id) => change(id, { pinnedAt: Date.now() }),
  "POST unpin": (id) => change(id, { pinnedAt: null }),
  "POST title/regenerate": () => [
    { code: "unavailable", message: "No title service is available." },
    503,
  ],
  "POST archive-all": (id) => {
    change(id, { isGone: true });
    return [{ ok: true, archivedThreadIds: [id] }];
  },
  "POST unarchive": (id) => change(id, { isGone: false }),
  "PATCH ": (id, body) => change(id, { title: body.title }),
  "DELETE ": (id, body) =>
    body.childThreadsConfirmed === true
      ? change(id, { isGone: true })
      : [{ code: "conflict", message: "Confirm the child threads." }, 409],
};

function change(id, fields) {
  Object.assign(changeOf(id), fields);
  return [{ ok: true }];
}

function withLiveThreads(bootstrap) {
  const [project] = bootstrap.projects;
  const model = project.threads[1];
  project.threads.push(
    ...[...liveThreads, ...coordinators].map(
      ({ id, title, status, asks, isUnread }, index) => ({
        ...model,
        id,
        title,
        hasPendingInteraction: asks === true,
        runtime: { displayStatus: status ?? "idle", failure: null },
        lastReadAt: isUnread ? 0 : model.latestAttentionAt,
        updatedAt: model.updatedAt - index,
      }),
    ),
  );
  for (const { threads } of bootstrap.projects)
    for (const thread of threads) Object.assign(thread, changes.get(thread.id));
  project.threads = project.threads.filter((thread) => !thread.isGone);
  return bootstrap;
}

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

function forward(request, response, isNativeList) {
  const headers = {
    ...request.headers,
    host: `127.0.0.1:${upstreamPort}`,
    "accept-encoding": "identity",
  };
  const { method, url: path } = request;
  const upstream = http.request(
    { host: "127.0.0.1", port: upstreamPort, path, method, headers },
    async (result) => {
      if (isNativeList) {
        answer(response, withLiveThreads(JSON.parse(await read(result))));
        return;
      }
      const isPage = result.headers["content-type"]?.startsWith("text/html");
      if (isPage) delete result.headers["content-length"];
      response.writeHead(result.statusCode, result.headers);
      if (isPage) response.end((await read(result)) + voicePlugin);
      else result.pipe(response);
    },
  );
  upstream.on("error", () => answer(response, { error: "upstream" }, 502));
  request.pipe(upstream);
}

const server = http.createServer(async (request, response) => {
  const host = (request.headers.host ?? "").split(":")[0];
  if (await answerConnect(host, request, response)) return;
  const isApp = request.headers["user-agent"]?.includes("CFNetwork") ?? false;
  const [path] = request.url.split("?");
  const rpc = /^\/api\/v1\/plugins\/decisions\/rpc\/(\w+)$/.exec(path);
  if (isApp && rpc && pluginAnswers[rpc[1]]) {
    const body = await read(request);
    const result = pluginAnswers[rpc[1]](body ? JSON.parse(body) : {});
    answer(response, { ok: true, result });
    return;
  }
  if (isApp && path === "/api/v1/plugins/decisions/http/decision-image") {
    const { searchParams } = new URL(request.url, "http://localhost");
    request.url = decisionImage(Number(searchParams.get("index")));
  }
  const thread = /^\/api\/v1\/threads\/([^/]+)\/?(.*)$/.exec(path);
  if (isApp && thread) {
    const [, id, verb] = thread;
    const route = threadRoutes[`${request.method} ${verb}`];
    const body = await read(request);
    if (route) answer(response, ...route(id, body ? JSON.parse(body) : {}));
    else answer(response, { code: "not_found", message: "Not found" }, 404);
    return;
  }
  forward(request, response, isApp && path === "/api/v1/sidebar-bootstrap");
});

server.on("upgrade", (request, socket, head) => {
  const upstream = net.connect(upstreamPort, "127.0.0.1", () => {
    const headers = { ...request.headers, host: `127.0.0.1:${upstreamPort}` };
    const lines = Object.entries(headers).map(
      ([name, value]) => `${name}: ${value}`,
    );
    upstream.write(
      `${request.method} ${request.url} HTTP/1.1\r\n${lines.join("\r\n")}\r\n\r\n`,
    );
    upstream.write(head);
    upstream.pipe(socket).pipe(upstream);
  });
  upstream.on("error", () => socket.destroy());
  socket.on("error", () => upstream.destroy());
});

server.listen(port, "127.0.0.1", () => {
  console.log(`http://127.0.0.1:${port}, pairing code ${PAIRING_CODE}`);
});
