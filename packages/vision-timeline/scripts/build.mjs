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

await build({
  entryPoints: ["src/index.ts"],
  outfile: "dist/timeline.js",
  bundle: true,
  format: "iife",
  globalName: "BBTimeline",
  minify: true,
  target: "safari18",
  legalComments: "none",
  plugins: [localesStub],
});
