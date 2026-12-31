import assert from "node:assert/strict";
import { test } from "node:test";
import {
  failedOnScreen,
  followTests,
  hasLostRunner,
  joined,
  lastTestsIn,
  restOf,
  retried,
  withLogged,
} from "./results.mjs";

const NO_PROCESS = "Application 'app.example.shop' does not have a process ID";
const NO_ASSERTION =
  "Failed to get background assertion for target app with pid 4711: No failure details provided";
const NOT_OPEN = "failed - The app doesn't open the server it kept";
const PLATFORM = { unitTests: "ShopTests", screenTests: "ShopUITests" };
const screen = (name) => `ShopUITests/SmokeTests/${name}`;

const logOf = (...tests) =>
  tests
    .map(([name, result, ...messages]) =>
      [
        `Test Case '-[ShopUITests.SmokeTests ${name}]' started.`,
        "    t =     0.04s     Launch app.example.shop",
        ...messages.map(
          (words) =>
            `/shop/UITests/Cart.swift:19: error: -[ShopUITests.SmokeTests ${name}] : ${words}`,
        ),
        ...(result
          ? [
              `Test Case '-[ShopUITests.SmokeTests ${name}]' ${result} (65.019 seconds).`,
              "",
              "Restarting after unexpected exit, crash, or test timeout; summary will include totals from previous launches.",
            ]
          : []),
        "",
      ].join("\n"),
    )
    .join("");

function follow(...tests) {
  const followed = followTests();
  followed.read(logOf(...tests));
  return followed;
}

const unitCase = {
  name: "adds()",
  nodeIdentifier: "CartTests/adds()",
  bundle: "ShopTests",
  result: "Passed",
};
const screenCase = (name, result) => ({
  name: `${name}()`,
  nodeIdentifier: `SmokeTests/${name}()`,
  bundle: "ShopUITests",
  result,
});
const outcomeOf = (tests, cases = [], more = {}) => ({
  tests,
  cases: withLogged(cases, tests),
  boot: 1,
  unit: 0,
  hasFinished: true,
  ...more,
});
const resultsOf = ({ cases }) =>
  Object.fromEntries(cases.map(({ name, result }) => [name, result]));

test("notices two tests in a row for which no app starts", () => {
  const one = follow(["testPays", "failed", NO_PROCESS, NOT_OPEN]);
  assert.ok(!one.startsNoApp);
  one.read(logOf(["testShips", "failed", NO_ASSERTION]));
  assert.ok(one.startsNoApp);
});

test("isn't alarmed by single ones or by other failures", () => {
  const { startsNoApp, blind } = follow(
    ["testPays", "failed", NO_PROCESS],
    ["testShips", "passed"],
    ["testCounts", "failed", NO_PROCESS],
    ["testReturns", "failed", NOT_OPEN],
    ["testSearches", "failed", NOT_OPEN],
    ["testWeighs", "failed", NO_ASSERTION],
  );
  assert.ok(!startsNoApp);
  assert.deepEqual(
    [...blind],
    ["testPays", "testCounts", "testWeighs"].map((name) => `${screen(name)}()`),
  );
});

test("reads a log that comes in any pieces", () => {
  const log = logOf(
    ["testPays", "failed", NO_PROCESS],
    ["testShips", "failed", NO_ASSERTION],
  );
  const followed = followTests();
  for (const letter of log) followed.read(letter);
  assert.ok(followed.startsNoApp);
  assert.equal(followed.ended.size, 2);
});

test("goes on with what hasn't run or found no app, not with the rest", () => {
  const tests = follow(
    ["testAdds", "passed"],
    ["testBuys", "failed", "XCTAssertTrue failed - It's empty"],
    ["testPays", "failed", NO_PROCESS],
    ["testShips", "failed", NO_PROCESS],
    ["testTracks", null],
  );
  const first = outcomeOf(tests, [unitCase], { unit: 7 });
  const done = ["ShopTests", screen("testAdds"), screen("testBuys")];
  assert.deepEqual(restOf({ only: [] }, first, PLATFORM), {
    only: [],
    skip: done,
  });
  const named = ["testAdds", "testPays", "testTracks", "testWraps"].map(screen);
  assert.deepEqual(
    restOf({ only: ["ShopTests/CartTests", ...named] }, first, PLATFORM),
    {
      only: named.slice(1),
      skip: [],
    },
  );
  assert.deepEqual(
    restOf({ only: ["ShopUITests/SmokeTests"] }, first, PLATFORM),
    {
      only: ["ShopUITests/SmokeTests"],
      skip: done.slice(1),
    },
  );
  assert.equal(restOf({ only: [screen("testAdds")] }, first, PLATFORM), null);
});

test("goes on without what another part has", () => {
  const first = outcomeOf(follow(["testAdds", "passed"]));
  const skip = ["ShopTests", screen("testBuys")];
  assert.deepEqual(restOf({ only: [], skip }, first, PLATFORM).skip, [
    ...skip,
    screen("testAdds"),
  ]);
});

test("runs the unit tests again if they didn't end", () => {
  const tests = follow(["testPays", "failed", NO_PROCESS]);
  const cut = outcomeOf(tests, [unitCase], { unit: 0 });
  assert.deepEqual(restOf({ only: [] }, cut, PLATFORM), { only: [], skip: [] });
  const lost = outcomeOf(tests, [], { unit: 7 });
  assert.deepEqual(restOf({ only: [] }, lost, PLATFORM), {
    only: [],
    skip: [],
  });
});

test("counts each test once, with its last result", () => {
  const first = outcomeOf(
    follow(
      ["testAdds", "passed"],
      ["testBuys", "failed", "XCTAssertTrue failed - It's empty"],
      ["testPays", "failed", NO_PROCESS],
      ["testShips", "failed", NO_PROCESS],
      ["testTracks", null],
    ),
    [unitCase, screenCase("testTracks", "Failed")],
    { unit: 7, hasFinished: false },
  );
  const second = outcomeOf(
    follow(
      ["testPays", "passed"],
      ["testShips", "failed", NO_PROCESS],
      ["testWraps", "skipped"],
    ),
  );
  const both = joined(first, second, PLATFORM);
  assert.deepEqual(resultsOf(both), {
    "adds()": "Passed",
    "testAdds()": "Passed",
    "testBuys()": "Failed",
    "testPays()": "Passed",
    "testShips()": "Failed",
    "testWraps()": "Skipped",
  });
  assert.equal(both.cases.length, 6);
  assert.deepEqual([both.again, both.boot, both.unit], [2, 2, 7]);
  assert.ok(both.hasFinished);
});

test("keeps a failure that the second attempt didn't get to", () => {
  const first = outcomeOf(
    follow(
      ["testPays", "failed", NO_PROCESS],
      ["testShips", "failed", NO_PROCESS],
    ),
  );
  const second = outcomeOf(follow(["testPays", "passed"]));
  const both = joined(first, second, PLATFORM);
  assert.deepEqual(resultsOf(both), {
    "testPays()": "Passed",
    "testShips()": "Failed",
  });
});

test("takes from the log what the result bundle lacks", () => {
  const tests = follow(
    ["testAdds", "passed"],
    ["testBuys", "failed", "XCTAssertTrue failed - It's empty"],
  );
  const known = { ...screenCase("testAdds", "Passed"), children: [] };
  const [adds, buys, ...others] = withLogged([known], tests);
  assert.deepEqual([adds, others], [known, []]);
  assert.equal(buys.result, "Failed");
  assert.deepEqual(buys.children, [
    { nodeType: "Failure Message", name: "XCTAssertTrue failed - It's empty" },
  ]);
});

test("tries only UI tests again, and keeps what they failed on at first", () => {
  const first = outcomeOf(
    follow(
      ["testAdds", "passed"],
      ["testBuys", "failed", "XCTAssertTrue failed - It's empty"],
      ["testPays", "failed", "XCTAssertTrue failed - It's closed"],
    ),
    [{ ...unitCase, result: "Failed" }],
    { hasFinished: false },
  );
  const failed = ["testBuys", "testPays"].map(screen);
  assert.deepEqual(failedOnScreen(first, PLATFORM), failed);
  assert.deepEqual(failedOnScreen({ ...first, cut: "silence" }, PLATFORM), []);
  const second = outcomeOf(
    follow(["testBuys", "passed"], ["testPays", "failed", "It's closed"]),
  );
  const both = retried(first, second, PLATFORM);
  assert.deepEqual(resultsOf(both), {
    "adds()": "Failed",
    "testAdds()": "Passed",
    "testBuys()": "Passed",
    "testPays()": "Failed",
  });
  assert.deepEqual(
    both.secondTries.map(({ name, children }) => [name, children[0].name]),
    [
      ["testBuys()", "XCTAssertTrue failed - It's empty"],
      ["testPays()", "XCTAssertTrue failed - It's closed"],
    ],
  );
});

test("goes on after a lost runner instead of taking it for a test", () => {
  const crash = {
    name: "ShopUITests-Runner (4711) encountered an error",
    bundle: "ShopUITests",
    result: "Failed",
  };
  const tests = follow(["testAdds", "passed"]);
  const first = outcomeOf(tests, [unitCase, crash], { unit: 7 });
  assert.ok(hasLostRunner(first, PLATFORM));
  assert.ok(
    !hasLostRunner({ cases: [screenCase("testPays", "Failed")] }, PLATFORM),
  );
  const only = ["ShopTests", ...["testAdds", "testPays"].map(screen)];
  const rest = restOf({ only }, first, PLATFORM);
  assert.deepEqual(rest.only, [screen("testPays")]);
  const second = outcomeOf(follow(["testPays", "passed"]));
  assert.deepEqual(resultsOf(joined(first, second, PLATFORM)), {
    "adds()": "Passed",
    "testAdds()": "Passed",
    "testPays()": "Passed",
  });
});

test("goes on after a test that hangs, without that one", () => {
  const tests = follow(["testAdds", "passed"], ["testPays", null]);
  tests.read(
    "Test Case '-[ShopUITests.SmokeTests testPays]' exceeded execution time allowance of 6 minutes. The test may have hung\n",
  );
  const first = outcomeOf(tests, [], { cut: "silence" });
  const only = ["testAdds", "testPays", "testShips"].map(screen);
  assert.deepEqual(restOf({ only }, first, PLATFORM).only, [
    screen("testShips"),
  ]);
  const second = outcomeOf(follow(["testShips", "passed"]));
  assert.deepEqual(resultsOf(joined(first, second, PLATFORM)), {
    "testAdds()": "Passed",
    "testPays()": "Failed",
    "testShips()": "Passed",
  });
});

test("says what a run was at", () => {
  const log = [
    "◇ Test run started.",
    "✔ Test lights() passed after 0.1 seconds.",
    "[connection] Connection refused",
    "◇ Test sinks() started.",
    logOf(["testSails"]),
  ].join("\n");
  assert.deepEqual(lastTestsIn(log, 2), [
    "◇ Test sinks() started.",
    "Test Case '-[ShopUITests.SmokeTests testSails]' started.",
  ]);
});
