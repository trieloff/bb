import {
  FRAME_THEME_TOKENS,
  frameDocument,
  frameTheme,
  frameThemeMessage,
  type FrameTheme,
} from "bb-plugin-inline-vis/frame";

interface PageLook {
  isDark: boolean;
  tokens: Record<string, string>;
  isClear: boolean;
}

const CLEAR = "html{background:transparent!important}";

function stylesOf({ isClear }: PageLook, fonts: string): { fontCss: string } {
  return { fontCss: (isClear ? CLEAR : "") + fonts };
}

function themeOf({ isDark, tokens }: PageLook): FrameTheme {
  return frameTheme(isDark ? "dark" : "light", (name) => tokens[name] ?? "");
}

export function pageTokens(): string {
  return JSON.stringify([
    ...new Set(FRAME_THEME_TOKENS.map(([, token]) => token)),
  ]);
}

export function pageDocument(
  html: string,
  baseHref: string,
  look: string,
  fonts = "",
): string {
  const asked = JSON.parse(look) as PageLook;
  return frameDocument(html, {
    theme: themeOf(asked),
    baseHref,
    ...stylesOf(asked, fonts),
  });
}

export function pageTheme(look: string): string {
  return JSON.stringify(
    frameThemeMessage(themeOf(JSON.parse(look) as PageLook)),
  );
}

const THEME_STYLE = /<style id="bb-theme">[^<]*<\/style>/;

const FOLLOWS_FILES =
  '<script>document.addEventListener("click",function(e){var l=e.isTrusted?e.composedPath().find(function(t){return t&&t.matches&&t.matches("a[href]");}):null;if(l&&l.protocol==="bb-file:"&&l.getAttribute("href").charAt(0)!=="#")window.parent.postMessage({jsonrpc:"2.0",id:"bb-file",method:"ui/open-link",params:{url:l.href}},"*");},true);</script>';

function isMadeForBB(html: string): boolean {
  if (!/<(?:!doctype|html|head|body)[\s>]/i.test(html)) return true;
  return FRAME_THEME_TOKENS.some(
    ([name]) =>
      new RegExp(`var\\(\\s*${name}\\s*[,)]`).test(html) &&
      !new RegExp(`${name}\\s*:`).test(html),
  );
}

export function filePage(
  html: string,
  baseHref: string,
  look: string,
  fonts = "",
): string {
  const isDressed = isMadeForBB(html);
  const asked = JSON.parse(look) as PageLook;
  const theme = isDressed ? themeOf(asked) : frameTheme("light", () => "");
  const document = frameDocument(html, {
    theme,
    baseHref,
    ...(isDressed ? stylesOf(asked, fonts) : {}),
  }).replace(
    THEME_STYLE,
    (style) =>
      (isDressed ? style : '<style id="bb-theme"></style>') + FOLLOWS_FILES,
  );
  return JSON.stringify({
    document,
    theme: isDressed ? pageTheme(look) : "null",
  });
}
