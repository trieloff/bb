import { execFileSync } from "node:child_process";
import { existsSync, globSync, statSync } from "node:fs";
import path from "node:path";

const KNOWN = [
  "path",
  "includes",
  "excludes",
  "destinationFilters",
  "buildPhase",
  "compilerFlags",
  "type",
  "group",
  "name",
  "createIntermediateGroups",
  "optional",
];

export function readProject(app) {
  const text = execFileSync("xcodegen", ["dump", "--type", "json"], {
    cwd: app,
    encoding: "utf8",
    env: { ...process.env, AI_ALIGNED_XCODE_DISABLE: "true" },
    maxBuffer: 64 * 1024 ** 2,
    stdio: ["ignore", "pipe", "inherit"],
  });
  return JSON.parse(text);
}

const destinationsOf = ({ supportedDestinations, platform }) =>
  supportedDestinations ?? [platform];

function swiftFilesIn(app, source, target, destination) {
  const { destinationFilters, buildPhase = "sources", type } = source;
  const strange = Object.keys(source).filter((key) => !KNOWN.includes(key));
  if (strange.length > 0)
    throw new Error(
      `${target}: can't read ${strange.join(", ")} of ${source.path}`,
    );
  if (destinationFilters && !destinationFilters.includes(destination))
    return [];
  if (buildPhase !== "sources" || type === "folder") return [];
  const root = path.join(app, source.path);
  if (!existsSync(root)) {
    if (source.optional) return [];
    throw new Error(`${target}: there's nothing at ${source.path}`);
  }
  if (!statSync(root).isDirectory())
    return root.endsWith(".swift") ? [source.path] : [];
  const named = (patterns = []) =>
    patterns.map((pattern) => globSync(pattern, { cwd: root }));
  const isIn = (names) => (file) =>
    names.some((name) => file === name || file.startsWith(`${name}/`));
  const included = named(source.includes);
  const missing = included.findIndex((names) => names.length === 0);
  if (missing >= 0)
    throw new Error(
      `${target}: there's no ${source.includes[missing]} in ${source.path}`,
    );
  const isIncluded = source.includes?.length
    ? isIn(included.flat())
    : () => true;
  const isExcluded = isIn(named(source.excludes).flat());
  return globSync("**/*.swift", { cwd: root })
    .filter((file) => isIncluded(file) && !isExcluded(file))
    .map((file) => path.join(source.path, file));
}

export function filesOf(app, name, { sources = [] }, destination) {
  const files = sources
    .map((source) => (typeof source === "string" ? { path: source } : source))
    .flatMap((source) => swiftFilesIn(app, source, name, destination));
  if (files.length === 0) throw new Error(`${name} has no files`);
  return [...new Set(files.map((file) => path.normalize(file)))].sort();
}

const targetsUnder = ({ dependencies = [] }) =>
  dependencies.map(({ target }) => target).filter(Boolean);

const hasPackages = (targets, target) =>
  (target.dependencies ?? []).some((other) => other.package) ||
  targetsUnder(target).some((name) => hasPackages(targets, targets[name]));

export function targetsFor(project, destination, known) {
  const { targets, settings, options } = project;
  const all = Object.entries(targets);
  const lost = all.find(
    ([, target]) =>
      !destinationsOf(target).some((name) => known.includes(name)),
  );
  if (lost) throw new Error(`Can't check ${lost[0]}: no platform for it here`);
  const isUnitTest = ({ type }) => type === "bundle.unit-test";
  const here = all.filter(([, target]) =>
    destinationsOf(target).includes(destination),
  );
  const tested = here
    .filter(([, target]) => isUnitTest(target))
    .flatMap(([, target]) => targetsUnder(target));
  return here
    .map(([name, target]) => {
      const own = { ...settings.base, ...target.settings?.base };
      return {
        name,
        target,
        module: own.PRODUCT_MODULE_NAME ?? own.PRODUCT_NAME ?? name,
        swift: String(Number.parseInt(own.SWIFT_VERSION, 10)),
        system:
          target.deploymentTarget ??
          options.deploymentTarget[
            destination === "macCatalyst" ? "iOS" : destination
          ],
        isTest: target.type.startsWith("bundle."),
        isExtension: target.type.includes("extension"),
        isTested: tested.includes(name),
        needs: isUnitTest(target) ? targetsUnder(target) : [],
        needsPackages: hasPackages(targets, target),
        modules: [own.SWIFT_INCLUDE_PATHS ?? []]
          .flat()
          .map((folder) => folder.replace("$(SRCROOT)/", "")),
      };
    })
    .sort((a, b) => a.isTest - b.isTest || a.name.localeCompare(b.name));
}
