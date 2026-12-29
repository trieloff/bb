import { globSync, readFileSync } from "node:fs";
import path from "node:path";

export function readPart(text) {
  const [, part, of] = (/^(\d+)\/(\d+)$/u.exec(text) ?? []).map(Number);
  if (!(part >= 1 && part <= of))
    throw new Error(`${text} is no part. The first of three is 1/3.`);
  return { part, of };
}

export const screenTestsIn = (folder) =>
  globSync("*.swift", { cwd: folder })
    .flatMap((file) => [
      ...readFileSync(path.join(folder, file), "utf8").matchAll(
        /^\s*func (test\w+)\(/gmu,
      ),
    ])
    .map(([, name]) => `SmokeTests/${name}`)
    .sort();

export function selectionOf({ named, all, leftOut = [], part, unitTests }) {
  const isOurs = (_, index) => !part || index % part.of === part.part - 1;
  const isLeft = (test) => !leftOut.includes(test);
  if (named.length > 0) {
    const only = named.filter(isLeft).filter(isOurs);
    if (only.length === 0) throw new Error("There's no test in this part.");
    return { only, skip: leftOut };
  }
  const isWithoutUnits = part && part.part > 1;
  const alsoOut = isWithoutUnits
    ? leftOut.filter((test) => all.includes(test))
    : leftOut;
  const ours = part ? all.filter(isLeft).filter(isOurs) : all;
  return {
    only: [],
    skip: [
      ...(isWithoutUnits ? [unitTests] : []),
      ...new Set([...alsoOut, ...all.filter((test) => !ours.includes(test))]),
    ],
  };
}
