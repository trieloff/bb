import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { SIGNS, signOfCommand, signOfTool } from "../src/signs.js";

describe("signOfCommand", () => {
  it.each([
    ["git status --short", "branch"],
    ["git -C /tmp/demo --no-pager diff main", "changes"],
    ["git log --oneline -5", "history"],
    ["git push origin feat/demo", "push"],
    ["gh pr checks 12 --repo demo/demo", "pull"],
    ["gh -R demo/demo run view 7 --log", "checks"],
    ["gh api repos/demo/demo", "github"],
    ["bb thread show thr_demo", "threads"],
    ["python3.13 -m pytest -q", "test"],
    ["node --test test/a.test.mjs", "test"],
    ["node scripts/check.mjs", "javascript"],
    ["npm run lint", "tidy"],
    ["npm test", "test"],
    ["npm view demo version", "package"],
    ["pnpm exec turbo run build", "build"],
    ["npx -y vitest run", "test"],
    ["/usr/bin/xcodebuild -scheme Demo build", "build"],
    ["xcrun simctl list", "device"],
    ["curl -s https://example.test | jq .", "web"],
    ["sed -n 1,20p a.ts", "read"],
    ["sed -i '' 's/a/b/' a.ts", "edit"],
    ["rg -n demo src", "search"],
    ["./scripts/deploy.sh --now", "script"],
    ["sleep 30", "wait"],
    ["docker compose up -d", "container"],
    ["claude -p 'git push'", "claude"],
    ["codex exec 'say hi'", "codex"],
  ])("reads %s", (command, sign) => {
    expect(signOfCommand(command)).toBe(sign);
  });

  it("goes by what is done, not by what is around it", () => {
    expect(
      signOfCommand(
        'cd "/tmp/a b" && export A=1; ls; FOO="x; rm y" sudo nice -n 10 git push 2>&1 | tail -3',
      ),
    ).toBe("push");
    expect(
      signOfCommand("for file in git gh; do\n  cat $file | head -2\ndone"),
    ).toBe("read");
    expect(signOfCommand("ls && rm -rf build")).toBe("list");
  });

  it("does not look into scripts, comments and texts", () => {
    expect(
      signOfCommand("python3 - <<'EOF'\nimport git\ncurl\nEOF\ngit push"),
    ).toBe("python");
    expect(signOfCommand("cat <<EOF > a.txt\ngit push\nEOF")).toBe("read");
    expect(signOfCommand("# git push\necho 'then; git push'")).toBeNull();
  });

  it("has none for what it does not know", () => {
    expect(signOfCommand("")).toBeNull();
    expect(signOfCommand("$TOOL run")).toBeNull();
    expect(signOfCommand("'")).toBeNull();
  });
});

describe("signOfTool", () => {
  it.each([
    ["snooze_this_thread", "later"],
    ["mcp__bb__post_decision_card", "inbox"],
    ["AskUserQuestion", "ask"],
    ["ToolSearch", "search"],
    ["TaskStop", "stop"],
    ["mcp__demo__get_thread", "threads"],
    ["read", "read"],
    ["codemode", "javascript"],
    ["mcp__demo__slack_send_message", "slack"],
    ["mcp__demo__send_message", "message"],
    ["other", null],
  ])("reads %s", (name, sign) => {
    expect(signOfTool(name)).toBe(sign);
  });
});

it("has the signs the app can draw", () => {
  const swift = readFileSync(
    new URL(
      "../../../apps/vision/Sources/Conversation/CallSign.swift",
      import.meta.url,
    ),
    "utf8",
  );
  const known = [...swift.matchAll(/^\s+"(\w+)": /gmu)].map(([, name]) => name);
  expect(known).toEqual([...SIGNS]);
});
