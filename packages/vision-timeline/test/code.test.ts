import { describe, expect, it } from "vitest";
import { CODE_KINDS, codeRuns, languageOf } from "../src/code.js";

function parts(code: string, name: string): [string, string][] {
  const runs = JSON.parse(codeRuns(code, name)) as number[];
  const found: [string, string][] = [];
  let at = 0;
  for (let index = 0; index < runs.length; index += 2) {
    const length = runs[index] ?? 0;
    found.push([
      CODE_KINDS[runs[index + 1] ?? 0] ?? "",
      code.slice(at, at + length),
    ]);
    at += length;
  }
  expect(at === code.length || runs.length === 0).toBe(true);
  return found;
}

describe("languageOf", () => {
  it.each([
    ["src/a.ts", "ts"],
    ["Dockerfile", "dockerfile"],
    ["Dockerfile.dev", "dockerfile"],
    ["CMakeLists.txt", "cmake"],
    [".zshrc", "bash"],
    [".env.local", "bash"],
    ["tsconfig.jsonc", "json"],
    ["swift", "swift"],
    ["notes.txt", null],
    ["LICENSE", null],
    ["text", null],
    ["", null],
  ])("reads %s as %s", (name, language) => {
    expect(languageOf(name)).toBe(language);
  });
});

describe("codeRuns", () => {
  it("tells what the parts of some code are", () => {
    const found = parts('const a = "b"; // c\nf(1);', "a.ts");
    expect(found).toContainEqual(["keyword", "const"]);
    expect(found).toContainEqual(["string", '"b"']);
    expect(found).toContainEqual(["comment", "// c"]);
    expect(found).toContainEqual(["value", "1"]);
  });

  it("reads the scripts and styles of a page as what they are", () => {
    const found = parts(
      '<p id="a">😀</p><style>p{color:red}</style><script>let b = null</script>',
      "a.html",
    );
    expect(found).toContainEqual(["tag", "p"]);
    expect(found).toContainEqual(["attribute", "color"]);
    expect(found).toContainEqual(["keyword", "let"]);
  });

  it("takes what is in a string's placeholder for code", () => {
    const found = parts("`a ${b} c`", "a.js");
    expect(found.map(([kind]) => kind)).toEqual(["string", "plain", "string"]);
  });

  it("leaves what it does not know alone", () => {
    expect(codeRuns("anything", "a.unknown")).toBe("[]");
  });
});
