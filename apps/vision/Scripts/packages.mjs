import {
  existsSync,
  lstatSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  realpathSync,
  symlinkSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";

const TIMELINE = "packages/vision-timeline";
const STORE = "/node_modules/.pnpm/";

export function homeOf(repo) {
  const known = path.join(repo, TIMELINE, "node_modules/esbuild");
  const [home, inStore] = existsSync(known)
    ? realpathSync(known).split(STORE)
    : [];
  if (!inStore)
    throw new Error(
      `${repo} has no packages. Run pnpm install, or make a tree with Scripts/tree.mjs.`,
    );
  return home;
}

function namesIn(folder) {
  return readdirSync(folder)
    .filter((name) => !name.startsWith(".") || name === ".bin")
    .flatMap((name) =>
      name.startsWith("@")
        ? readdirSync(path.join(folder, name)).map((rest) => `${name}/${rest}`)
        : [name],
    );
}

function link(target, place) {
  if (lstatSync(place, { throwIfNoEntry: false })) return;
  mkdirSync(path.dirname(place), { recursive: true });
  symlinkSync(target, place);
}

export function linkPackages(home, tree) {
  const folders = new Set(["", TIMELINE]);
  for (const folder of folders) {
    const modules = path.join(home, folder, "node_modules");
    if (!existsSync(modules)) continue;
    for (const name of namesIn(modules)) {
      const target = realpathSync(path.join(modules, name));
      const inside = path.relative(home, target);
      const isOfTheTree = !/^\.\.|(^|\/)node_modules\//u.test(inside);
      const own = path.join(tree, inside);
      if (isOfTheTree && !existsSync(own)) continue;
      if (isOfTheTree) folders.add(inside);
      link(
        isOfTheTree ? own : target,
        path.join(tree, folder, "node_modules", name),
      );
    }
  }
}

export function withPnpm(repo, environment = process.env) {
  const project = readFileSync(path.join(repo, "package.json"), "utf8");
  const [, version] = JSON.parse(project).packageManager.split(/[@+]/u);
  const program = path.join(
    os.homedir(),
    `Library/pnpm/.tools/pnpm/${version}/node_modules/@pnpm`,
    `exe.${process.platform}-${process.arch}`,
  );
  if (!existsSync(path.join(program, "pnpm"))) return environment;
  return { ...environment, PATH: `${program}:${environment.PATH}` };
}
