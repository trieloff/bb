import { readFile } from "node:fs/promises";
import { build } from "esbuild";

const localesStub = {
  name: "zod-locales-stub",
  setup({ onLoad }) {
    onLoad({ filter: /zod\/v4\/locales\/[^/]+\.js$/ }, ({ path }) =>
      /\/(en|index)\.js$/u.test(path)
        ? undefined
        : { contents: "export default () => ({})", loader: "js" },
    );
  },
};

const license = await readFile("node_modules/highlight.js/LICENSE", "utf8");

const bundles = [
  { entry: "index", name: "timeline", globalName: "BBTimeline", banner: "" },
  {
    entry: "code",
    name: "code",
    globalName: "BBCode",
    banner: `/*! highlight.js\n${license}*/`,
  },
];

await Promise.all(
  bundles.map(({ entry, name, globalName, banner }) =>
    build({
      entryPoints: [`src/${entry}.ts`],
      outfile: `dist/${name}.js`,
      bundle: true,
      format: "iife",
      globalName,
      minify: true,
      target: "safari18",
      legalComments: "none",
      banner: { js: banner },
      plugins: [localesStub],
    }),
  ),
);
