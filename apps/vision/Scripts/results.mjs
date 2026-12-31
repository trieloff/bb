const ENDS =
  /Test Case '-\[(\w+)\.(\w+) (\w+)\]' (passed|failed|skipped) \(([\d.]+)/u;
const TOO_LONG =
  /Test Case '-\[(\w+)\.(\w+) (\w+)\]' exceeded execution time allowance/u;
const TROUBLE = /error: -\[(\w+)\.(\w+) (\w+)\] : (.*)$/u;
const NO_START =
  /does not have a process ID|Failed to get background assertion for target app/u;
const RESULTS = { passed: "Passed", failed: "Failed", skipped: "Skipped" };
const ENOUGH = 2;

const idOf = ({ bundle, nodeIdentifier, name }) =>
  `${bundle}/${nodeIdentifier ?? name}`;

export function followTests() {
  const ended = new Map();
  const troubles = new Map();
  const blind = new Set();
  let inARow = 0;
  let open = "";
  function readLine(line) {
    const trouble = TROUBLE.exec(line);
    if (trouble) {
      const [, bundle, suite, test, words] = trouble;
      const id = `${bundle}/${suite}/${test}()`;
      troubles.set(id, [...(troubles.get(id) ?? []), words]);
    }
    const late = TOO_LONG.exec(line);
    if (late) {
      const [, bundle, suite, test] = late;
      const name = `${test}()`;
      const words = { nodeType: "Failure Message", name: "It took too long" };
      ended.set(`${bundle}/${suite}/${name}`, {
        ...{ name, nodeIdentifier: `${suite}/${name}`, bundle },
        ...{ result: RESULTS.failed, children: [words] },
      });
    }
    const end = ENDS.exec(line);
    if (!end) return;
    const [, bundle, suite, test, result, seconds] = end;
    const id = `${bundle}/${suite}/${test}()`;
    const said = troubles.get(id) ?? [];
    ended.set(id, {
      name: `${test}()`,
      nodeIdentifier: `${suite}/${test}()`,
      bundle,
      result: RESULTS[result],
      durationInSeconds: Number(seconds),
      children: said.map((name) => ({ nodeType: "Failure Message", name })),
    });
    const isBlind =
      result === "failed" && said.some((words) => NO_START.test(words));
    if (isBlind) blind.add(id);
    inARow = isBlind ? inARow + 1 : 0;
    if (inARow >= ENOUGH) tests.startsNoApp = true;
  }
  const tests = {
    ended,
    blind,
    startsNoApp: false,
    read(chunk) {
      const lines = `${open}${chunk}`.split("\n");
      open = lines.pop();
      lines.forEach(readLine);
    },
  };
  return tests;
}

export const lastTestsIn = (log, count = 5) =>
  log
    .split("\n")
    .filter((line) => /Test Case '-\[|[◇✔✘] Test (?!run)/u.test(line))
    .slice(-count)
    .map((line) => line.trim().slice(0, 200));

export function withLogged(cases, { ended }) {
  const known = new Set(cases.map(idOf));
  const others = [...ended].filter(([id]) => !known.has(id));
  return [...cases, ...others.map(([, test]) => test)];
}

export function restOf(
  { only, skip: others = [] },
  { cases, tests, unit },
  { unitTests },
) {
  const hasUnits = unit > 0 && cases.some(({ bundle }) => bundle === unitTests);
  const done = [
    ...(hasUnits ? [unitTests] : []),
    ...[...tests.ended.keys()]
      .filter((id) => !tests.blind.has(id))
      .map((id) => id.replace(/\(\)$/u, "")),
  ];
  const isWithin = (one, other) => one === other || one.startsWith(`${other}/`);
  const left = only.filter((test) => !done.some((end) => isWithin(test, end)));
  if (only.length > 0 && left.length === 0) return null;
  const skip =
    only.length === 0
      ? [...others, ...done]
      : [
          ...others,
          ...done.filter((end) => left.some((test) => isWithin(end, test))),
        ];
  return { only: left, skip };
}

export function joined(first, second, { screenTests }) {
  const isLater = new Set(second.cases.map(idOf));
  const kept = first.cases.filter(
    (test) =>
      !isLater.has(idOf(test)) &&
      (test.bundle !== screenTests || first.tests.ended.has(idOf(test))),
  );
  return {
    ...second,
    cases: [...kept, ...second.cases],
    boot: first.boot + second.boot,
    unit: first.unit + second.unit,
    again: first.tests.blind.size,
  };
}

const failedIn = ({ cases }, { screenTests }) =>
  cases.filter(
    ({ bundle, result }) => bundle === screenTests && result === "Failed",
  );

const isTest = ({ name }) => /^test\w+\(/u.test(name);

export const hasLostRunner = (outcome, platform) =>
  failedIn(outcome, platform).some((test) => !isTest(test));

export const failedOnScreen = (outcome, platform) =>
  outcome.cut
    ? []
    : failedIn(outcome, platform)
        .filter(isTest)
        .map((test) => idOf(test).replace(/\(\)$/u, ""));

export function retried(first, second, platform) {
  const failed = failedOnScreen(first, platform);
  return {
    ...joined(first, second, platform),
    again: first.again,
    secondTries: first.cases.filter((test) =>
      failed.includes(idOf(test).replace(/\(\)$/u, "")),
    ),
  };
}
