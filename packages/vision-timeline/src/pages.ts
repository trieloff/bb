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
): string {
  const asked = JSON.parse(look) as PageLook;
  return frameDocument(html, {
    theme: themeOf(asked),
    baseHref,
    ...(asked.isClear ? { fontCss: CLEAR } : {}),
  });
}

export function pageTheme(look: string): string {
  return JSON.stringify(
    frameThemeMessage(themeOf(JSON.parse(look) as PageLook)),
  );
}
