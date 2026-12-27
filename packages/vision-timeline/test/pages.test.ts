import { describe, expect, it } from "vitest";
import { filePage } from "../src/pages.js";

const LOOK = JSON.stringify({
  isDark: true,
  tokens: { "--background": "#000", "--foreground": "#fff" },
  isClear: false,
});

const FONTS = '@font-face{font-family:"A"}';

function made(html: string) {
  return JSON.parse(filePage(html, "bb-file://here/docs/", LOOK, FONTS)) as {
    document: string;
    theme: string;
  };
}

describe("filePage", () => {
  it("leaves a page with a look of its own as it is", () => {
    const page = made(
      '<!doctype html><html><head><title>A</title></head><body style="color:var(--mine)">Hi</body></html>',
    );
    expect(page.theme).toBe("null");
    expect(page.document).toContain('<base href="bb-file://here/docs/">');
    expect(page.document).toContain('<style id="bb-theme"></style>');
    expect(page.document).toContain('"ui/open-link"');
    expect(page.document).not.toContain(FONTS);
  });

  it.each([
    ["a part of a page", "<p>Hi</p>"],
    [
      "one with bb's colours",
      '<!doctype html><body style="color:var(--foreground)">Hi</body>',
    ],
  ])("dresses %s", (_, html) => {
    const page = made(html);
    expect(page.document).toContain("--foreground:#fff;");
    expect(page.document).toContain(`<style>${FONTS}</style>`);
    expect(JSON.parse(page.theme)).toMatchObject({ params: { theme: "dark" } });
  });

  it("leaves one alone that names its own colours as bb does", () => {
    const page = made(
      "<!doctype html><style>:root{--card:#fff}p{background:var(--card)}</style><p>Hi</p>",
    );
    expect(page.theme).toBe("null");
  });
});
