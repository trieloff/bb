const call = (workKind, rest) => ({
  kind: "work",
  workKind,
  status: "completed",
  callId: `call_${workKind}`,
  completedAt: Date.now(),
  ...rest,
});

const command = (text, output, rest = {}) =>
  call("command", {
    command: text,
    description: null,
    cwd: "/demo",
    source: null,
    output,
    exitCode: 0,
    approvalStatus: null,
    activityIntents: [],
    ...rest,
  });

const thought = (detail) => ({
  kind: "system",
  systemKind: "operation",
  operationKind: "reasoning",
  title: "Thought",
  detail,
  status: "completed",
  completedAt: Date.now(),
});

const picture = (name) =>
  call("image-view", { path: `/demo/pictures/${name}.png` });

const diff = `--- a/src/chart.ts
+++ b/src/chart.ts
@@ -12,7 +12,8 @@ export function drawLabels(chart: Chart) {
   const context = chart.context;
-  context.fillStyle = "#333333";
+  const tokens = readTokens(chart.canvas);
+  context.fillStyle = tokens.text;
   for (const label of chart.labels) {
     context.fillText(label.text, label.x, label.y);
   }`;

const green = (text) => `\u001B[32m${text}\u001B[39m`;
const dim = (text) => `\u001B[2m${text}\u001B[22m`;
const pages = ["home", "cart", "checkout", "help", "account", "orders"];
const checks = pages
  .map((page) => ` ${green("✓")} src/${page}.test.ts ${dim("(12 tests)")}`)
  .join("\n");

const failure = ` \u001B[31mFAIL\u001B[39m src/header.test.ts > keeps the icon's contrast
\u001B[31mAssertionError: expected 3.1 to be at least 4.5\u001B[39m
 ❯ src/header.test.ts:41:28
     39|   const icon = render("header").icon;
     40|
   \u001B[33m> 41|\u001B[39m   expect(contrast(icon)).toBeAtLeast(4.5);

 Tests  \u001B[31m1 failed\u001B[39m | ${green("71 passed")}`;

export const calls = {
  steps: [
    thought("**Looking for fixed colours**\n\nThe charts may have their own."),
    call("search", {
      mode: "content",
      query: "#333",
      path: "/demo/src",
      cmd: null,
    }),
    call("file-read", { path: "/demo/src/chart.ts", cmd: null }),
    call("file-change", {
      change: {
        path: "/demo/src/chart.ts",
        kind: "update",
        movePath: null,
        diff,
        diffStats: { added: 2, removed: 1 },
      },
      stdout: null,
      stderr: null,
      approvalStatus: null,
    }),
    command(
      "cd /demo && pnpm test",
      `\u001B[1mRUN\u001B[22m  v4.0.0 /demo\n\n${checks}\n${failure}`,
      {
        status: "error",
        exitCode: 1,
        callId: "call_tests",
        contentDeferred: true,
      },
    ),
    call("tool", {
      toolName: "mcp__browser__open",
      toolArgs: { url: "http://localhost:4000/orders", width: 1200 },
      output: "Opened “Orders” in 0.4 s",
      approvalStatus: null,
    }),
    command(
      "pnpm test header",
      ` ${green("✓")} src/header.test.ts\n\n Tests  ${green("12 passed")}`,
    ),
  ],
  running: [
    command(
      "pnpm build",
      "building for production...\ntransforming (214) src/chart.ts",
      {
        status: "pending",
        exitCode: null,
        completedAt: null,
      },
    ),
  ],
  broken: [
    command(
      "pnpm build",
      "building for production...\nerror: src/chart.ts has no export “ink”",
      {
        status: "error",
        exitCode: 2,
      },
    ),
  ],
  pictures: [
    picture("home-light"),
    picture("gone"),
    picture("phone-dark"),
    picture("home-dark"),
    picture("phone-light"),
  ],
  gone: [picture("gone")],
};
