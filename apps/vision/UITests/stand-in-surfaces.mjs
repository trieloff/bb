import { readFileSync } from "node:fs";
import { hear } from "./stand-in-pending.mjs";
import { pictureAt } from "./stand-in-pictures.mjs";

const sample = (name) =>
  readFileSync(
    new URL(`../Tests/Surfaces/${name}.a2ui.json`, import.meta.url),
    "utf8",
  );
const written = (surface) => `\`\`\`a2ui\n${surface.trim()}\n\`\`\``;

const pages = JSON.stringify({
  createSurface: {
    surfaceId: "pages",
    components: [
      {
        id: "root",
        component: "Column",
        children: ["home", "words", "settings"],
      },
      {
        id: "home",
        component: "Image",
        url: "thread-storage:shots/home.png",
        description: "The home page",
      },
      {
        id: "words",
        component: "Text",
        variant: "caption",
        text: "The home page has the new colors. Drag across the settings to compare them.",
      },
      {
        id: "settings",
        component: "Compare",
        before: { url: "thread-storage:shots/before.png", label: "Before" },
        after: { url: "thread-storage:shots/after.png", label: "After" },
        description: "Settings, before and after",
      },
    ],
  },
});

export const surfaceAnswers = {
  options: `Both can do it. The difference is what you have to look after.\n\n${written(sample("options"))}`,
  form: `Three things on the start page are left to decide.\n\n${written(sample("form"))}`,
  measured: `The builds are faster since Tuesday.\n\n${written(sample("report"))}\n\nAll of it, step by step:\n\n::a2ui{file=reports/build-times.a2ui.json title="Build times"}`,
  calculator: `Move the sliders to see what becomes of it.\n\n${written(sample("calculator"))}`,
  pages: `This is how the pages look now.\n\n${written(pages)}`,
};

export const surfaceFiles = {
  "reports/build-times.a2ui.json": sample("report"),
  "shots/home.png": pictureAt("/demo/pictures/home-light.png"),
  "shots/before.png": pictureAt("/demo/pictures/phone-light.png"),
  "shots/after.png": pictureAt("/demo/pictures/phone-dark.png"),
};

let taps = [];
export const restoreSurfaces = () => {
  taps = [];
};

const isAt = (one, other) =>
  ["threadId", "messageId", "index"].every((key) => one[key] === other[key]);

export const surfaceCalls = {
  send: ({ place, action, data }) => {
    taps.push({ place, component: action.sourceComponentId, data });
    hear({ surface: action.name, context: action.context, data });
    return { delivery: "sent", sent: null };
  },
  sent: (place) => ({
    sent: taps
      .filter((tap) => isAt(tap.place, place))
      .map(({ component, data }) => ({ component, data })),
  }),
};
