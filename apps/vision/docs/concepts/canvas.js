import {
  CAPTIONS,
  PLACES,
  NODES,
  SCREENS,
  OUTSIDE,
  WAITING,
  KINDS,
  KIND_ROWS,
  STATES,
  STATE_ROWS,
  PLACED,
  THREAD,
  FINDINGS,
  SIZES,
  COVER,
} from "./data.js";
import { RELATIONS, LINES, NETS } from "./diagrams.js";

const $ = (s, r = document) => r.querySelector(s);
const el = (tag, props = {}, ...kids) => {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) {
    if (v == null) continue;
    if (k === "class") e.className = v;
    else if (k === "style") e.style.cssText = v;
    else if (k.startsWith("on")) e.addEventListener(k.slice(2), v);
    else e.setAttribute(k, v);
  }
  e.append(...kids.filter((k) => k != null));
  return e;
};
const stage = $("#stage"),
  world = $("#world"),
  edges = $("#edges"),
  side = $("#side");
const reduced = matchMedia("(prefers-reduced-motion: reduce)");
const boxes = new Map();

const sign = (s) =>
  el(
    "span",
    { class: "sg", style: `color:${s.c ?? "var(--ink)"}` },
    el("i", { style: `--s:url(sign/${s.s}.png)` }),
    s.t ? el("small", {}, s.t) : null,
  );
const pin = (n) =>
  el(
    "button",
    {
      class: "pin",
      "aria-label": `Finding ${n}`,
      onclick: (e) => {
        e.stopPropagation();
        go("f" + n);
      },
    },
    String(n),
  );

function figure(v, { pins = true, max } = {}) {
  if (v.hole) {
    return el(
      "figure",
      { class: "hole", "data-place": v.p, "data-f": (v.f ?? []).join(" ") },
      el("div", { class: "pic" }, v.hole),
      pins && v.f?.length
        ? el("div", { class: "pins" }, ...v.f.map(pin))
        : null,
    );
  }
  const [w, h] = SIZES[v.i] ?? [300, 200];
  const k = v.k ?? 1,
    W = Math.round(Math.min(w * k, max ?? 1e4)),
    H = Math.round((h / w) * W);
  const fig = el(
    "figure",
    {
      class: v.bare ? "bare" : "",
      "data-place": v.p,
      "data-f": (v.f ?? []).join(" "),
      style: `--w:${Math.max(W, 190)}px`,
    },
    el(
      "button",
      {
        class: "pic",
        "aria-label": `${v.t ?? ""}, larger`,
        onclick: () => frame(fig, 0.86),
      },
      el("img", {
        src: `img/${v.i}.webp`,
        width: W,
        height: H,
        alt: v.t ?? "",
        loading: "lazy",
        decoding: "async",
        draggable: "false",
      }),
    ),
    v.t || v.old
      ? el(
          "figcaption",
          {},
          v.t ?? "",
          v.old ? el("em", {}, `${v.t ? " " : ""}(${v.old})`) : "",
        )
      : null,
    pins && v.f?.length ? el("div", { class: "pins" }, ...v.f.map(pin)) : null,
  );
  return fig;
}

const shotsById = new Map();
for (const n of [...SCREENS, ...OUTSIDE, WAITING, THREAD, ...NODES])
  for (const v of n.views)
    if (v.i && !shotsById.has(v.i)) shotsById.set(v.i, v);
for (const n of [...KINDS, ...STATES, ...PLACED])
  for (const v of n.cells)
    if (v.i && !shotsById.has(v.i)) shotsById.set(v.i, { ...v, t: n.name });

const title = (n, wide, big = false) => {
  const b = el(
    "button",
    {
      class: "name" + (big ? " big" : ""),
      style: `--fit:${Math.round((wide - 70) / Math.max(4, n.name.length * 0.56))}px`,
      onclick: () => go(n.id),
    },
    n.name,
  );
  return b;
};
const head = (n) =>
  el(
    "div",
    { class: "head" },
    n.signs?.length
      ? el("dl", {}, el("dt", {}, "Signs"), el("dd", {}, ...n.signs.map(sign)))
      : null,
    n.words?.length
      ? el("dl", {}, el("dt", {}, "Words"), el("dd", {}, n.words.join(" · ")))
      : null,
  );
function rows(n) {
  const by = new Map();
  for (const v of n.views) {
    if (!by.has(v.p)) by.set(v.p, []);
    by.get(v.p).push(v);
  }
  return Object.keys(PLACES)
    .filter((p) => by.has(p))
    .map((p) =>
      el(
        "div",
        { class: "place" },
        el("h3", {}, PLACES[p]),
        el("div", { class: "shots" }, ...by.get(p).map((v) => figure(v))),
      ),
    );
}

const node = (n, kind = "") =>
  el(
    "section",
    {
      class: `node ${kind}`,
      id: n.id,
      style: `width:${n.w}px`,
      "aria-label": n.name,
    },
    title(n, n.w),
    n.signs?.length || n.words?.length ? head(n) : null,
    ...(kind === "agent"
      ? [el("div", { class: "shots" }, ...n.views.map((v) => figure(v)))]
      : rows(n)),
  );

const column = (n, names) =>
  el(
    "section",
    {
      class: "node col",
      id: n.id,
      style: `width:${n.w}px;grid-row:span ${n.cells.length + 1}`,
      "aria-label": n.name,
    },
    el("div", {}, title(n, n.w), head(n)),
    ...n.cells.map((c, i) =>
      el(
        "div",
        { class: "cell" },
        el("h3", {}, names[i]),
        c.say ? el("p", {}, c.say) : figure(c, { max: 402 }),
      ),
    ),
  );
const enclosure = (id, name, kind, ...kids) => {
  const f = el(
    "section",
    { class: `node frame ${kind}`, id, "aria-label": name },
    name ? title({ id, name }, 5000, true) : null,
    ...kids,
  );
  return f;
};
const grid = (cols, ...kids) =>
  el(
    "div",
    {
      class: "grid",
      style: `grid-template-columns:repeat(${cols},max-content)`,
    },
    ...kids,
  );
const plain = (id, name, w, more = "", kind = "agent") =>
  el(
    "section",
    {
      class: `node small ${kind}`,
      id,
      style: `width:${w}px`,
      "aria-label": name,
    },
    title({ id, name }, w),
    more ? el("p", {}, more) : null,
  );

function finding(f) {
  return el(
    "section",
    {
      class: `node find ${f.issue ? "" : "new"}`,
      id: "f" + f.n,
      style: `width:${innerWidth <= 640 ? 760 : (f.w ?? 1400)}px`,
    },
    el("h2", {}, el("span", { class: "pin" }, String(f.n)), f.title),
    el("p", {}, f.text),
    f.signs
      ? el(
          "div",
          { class: "head" },
          el("dl", {}, el("dd", {}, ...f.signs.map(sign))),
        )
      : null,
    f.show?.length
      ? el(
          "div",
          { class: "shots" },
          ...f.show.map((s) => {
            const base =
              typeof s === "string"
                ? { ...(shotsById.get(s) ?? { i: s }) }
                : { ...(shotsById.get(s.i) ?? {}), ...s };
            const [from, about] = CAPTIONS[base.i] ?? [PLACES[base.p], base.t];
            return figure(
              {
                ...base,
                t: [from, about]
                  .filter((w, i, all) => w && all.indexOf(w) === i)
                  .join(": "),
                f: undefined,
              },
              { max: f.max },
            );
          }),
        )
      : null,
    el(
      "p",
      { class: "do" },
      f.done ?? f.ask,
      f.issue
        ? el(
            "a",
            {
              href: `https://github.com/trieloff/bb/issues/${f.issue}`,
              target: "_blank",
              rel: "noopener",
            },
            `#${f.issue}`,
          )
        : null,
    ),
  );
}
function matrix() {
  const cell = (n, p) => {
    const has = n.on.split(" ").includes(p),
      hole = n.miss.split(" ").includes(p);
    if (!has && !hole) return el("td");
    return el(
      "td",
      {},
      el(
        "button",
        {
          "aria-label": `${n.name}, ${COVER[p]}: ${has ? "shown" : "missing"}`,
          onclick: () => go(n.id),
        },
        el("i", { class: has ? "" : "o" }),
      ),
    );
  };
  return el(
    "section",
    { class: "node find", id: "cover", style: "width:1400px" },
    el("h2", {}, "What is shown where"),
    el(
      "table",
      {},
      el(
        "thead",
        {},
        el(
          "tr",
          {},
          el("th"),
          ...Object.values(COVER).map((t) => el("th", {}, t)),
        ),
      ),
      el(
        "tbody",
        {},
        ...[THREAD, WAITING, ...NODES]
          .filter((n) => n.on)
          .map((n) =>
            el(
              "tr",
              {},
              el("th", {}, n.name),
              ...Object.keys(COVER).map((p) => cell(n, p)),
            ),
          ),
      ),
    ),
    el(
      "div",
      { class: "key" },
      el("span", {}, el("i"), "Shown"),
      el("span", {}, el("i", { class: "o" }), "Missing"),
    ),
  );
}

const G = 640,
  NS = "http://www.w3.org/2000/svg";
const tops = new Map();
function put(box, x, y) {
  box.style.left = x + "px";
  box.style.top = y + "px";
  if (box.parentNode !== world) world.append(box);
  for (const e of [box, ...box.querySelectorAll("[id]")]) {
    boxes.set(e.id, e);
    tops.set(e.id, box.id);
  }
  return box;
}

function at(id) {
  let e = boxes.get(id),
    x = 0,
    y = 0;
  const w = e.offsetWidth,
    h = e.offsetHeight;
  for (; e && e !== world; e = e.offsetParent) {
    x += e.offsetLeft;
    y += e.offsetTop;
  }
  return { x, y, w, h, r: x + w, b: y + h, mx: x + w / 2, my: y + h / 2 };
}
const add = (box) => {
  world.append(box);
  return box;
};
const svg = (tag, props, text) => {
  const e = document.createElementNS(NS, tag);
  for (const k in props) e.setAttribute(k, props[k]);
  if (text != null) e.textContent = text;
  return e;
};

function line(points, r = 46) {
  const pts = points.filter(
    (p, i) => !i || p[0] !== points[i - 1][0] || p[1] !== points[i - 1][1],
  );
  let d = `M${pts[0]}`;
  for (let i = 1; i < pts.length; i++) {
    const [x, y] = pts[i],
      n = pts[i + 1],
      p = pts[i - 1];
    if (!n) {
      d += `L${x} ${y}`;
      break;
    }
    const a = Math.hypot(x - p[0], y - p[1]),
      b = Math.hypot(n[0] - x, n[1] - y),
      k = Math.min(r, a / 2, b / 2);
    d += `L${x - ((x - p[0]) / a) * k} ${y - ((y - p[1]) / a) * k}Q${x} ${y} ${x + ((n[0] - x) / b) * k} ${y + ((n[1] - y) / b) * k}`;
  }
  return svg("path", { d });
}
function tip(from, to, s = 26) {
  const a = Math.atan2(to[1] - from[1], to[0] - from[0]),
    p = (t, o) =>
      `${to[0] - Math.cos(a) * t + Math.sin(a) * o} ${to[1] - Math.sin(a) * t - Math.cos(a) * o}`;
  return svg("path", {
    class: "tip",
    d: `M${to}L${p(s, s * 0.42)}L${p(s, -s * 0.42)}Z`,
  });
}
const text = (x, y, words, anchor = "middle", kind = "") =>
  svg("text", { x, y, "text-anchor": anchor, class: kind }, words);

function route(a, b, t = 0.5) {
  const A = at(a),
    B = at(b),
    TA = at(tops.get(a)),
    TB = at(tops.get(b)),
    same = tops.get(a) === tops.get(b);
  const OA = same ? A : TA,
    OB = same ? B : TB;
  const over = (p, q) => Math.min(A[q], B[q]) - Math.max(A[p], B[p]);
  const flat = OA.r <= OB.x || OB.r <= OA.x;
  if (flat) {
    const right = OA.r <= OB.x,
      x1 = right ? A.r : A.x,
      x2 = right ? B.x : B.r,
      g = right ? (OA.r + OB.x) / 2 : (OA.x + OB.r) / 2;
    if (over("y", "b") > 120) {
      const lo = Math.max(A.y, B.y) + 60,
        hi = Math.min(A.b, B.b) - 60,
        y = lo + (hi - lo) * t;
      return {
        flat,
        pts: [
          [x1, y],
          [x2, y],
        ],
        mid: [g, y],
        dir: right ? 1 : -1,
      };
    }
    const y1 = Math.min(A.b - 60, Math.max(A.y + 60, B.my)),
      y2 = Math.min(B.b - 60, Math.max(B.y + 60, A.my));
    return {
      flat: false,
      pts: [
        [x1, y1],
        [g, y1],
        [g, y2],
        [x2, y2],
      ],
      mid: [g, (y1 + y2) / 2],
      dir: y2 > y1 ? 1 : -1,
    };
  }
  const down = OA.b <= OB.y + 1,
    y1 = down ? A.b : A.y,
    y2 = down ? B.y : B.b,
    g = down ? (OA.b + OB.y) / 2 : (OA.y + OB.b) / 2;
  if (over("x", "r") > 120) {
    const lo = Math.max(A.x, B.x) + 60,
      hi = Math.min(A.r, B.r) - 60,
      x = lo + (hi - lo) * t;
    return {
      flat,
      pts: [
        [x, y1],
        [x, y2],
      ],
      mid: [x, g],
      dir: down ? 1 : -1,
    };
  }
  const x1 = Math.min(A.r - 60, Math.max(A.x + 60, B.mx)),
    x2 = Math.min(B.r - 60, Math.max(B.x + 60, A.mx));
  return {
    flat: true,
    pts: [
      [x1, y1],
      [x1, g],
      [x2, g],
      [x2, y2],
    ],
    mid: [(x1 + x2) / 2, g],
    dir: x2 > x1 ? 1 : -1,
  };
}
const group = (a, b) => {
  const g = svg("g", {});
  g.dataset.a = a;
  g.dataset.b = b;
  edges.append(g);
  return g;
};

function relations() {
  for (const [a, b, word, one, { t = 0.5, ends } = {}] of RELATIONS) {
    const {
        flat,
        pts,
        mid: [x, y],
        dir,
      } = route(a, b, t),
      g = group(a, b),
      W = flat ? 180 : 120,
      H = flat ? 120 : 180;
    g.append(
      line(pts),
      svg("rect", {
        class: "box",
        x: x - W / 2,
        y: y - H / 2,
        width: W,
        height: H,
      }),
    );
    if (one) {
      const s = one === "b" ? -dir : dir,
        p = [x - (flat ? 55 * s : 0), y - (flat ? 0 : 55 * s)],
        q = [x + (flat ? 55 * s : 0), y + (flat ? 0 : 55 * s)];
      g.append(line([p, q]), tip(p, q));
      if (one === "both") g.append(tip(q, p));
    }
    g.append(
      flat ? text(x, y - 84, word) : text(x + 84, y + 14, word, "start"),
    );
    if (ends)
      for (const [i, e] of ends.entries())
        if (e) {
          const s = (i ? 1 : -1) * dir;
          g.append(
            flat
              ? text(x + s * 130, y + 56, e, s > 0 ? "start" : "end", "end")
              : text(x - 24, y + s * 150 + 14, e, "end", "end"),
          );
        }
  }
}
function lines() {
  for (const [a, b, kind, word, { t = 0.5, left, dy = 0 } = {}] of LINES) {
    const {
        flat,
        pts,
        mid: [x, y],
        dir,
      } = route(a, b, t),
      g = group(a, b),
      first = pts[0],
      last = pts[pts.length - 1];
    if (kind === "rw") {
      const o = 44,
        bow = (s) =>
          flat
            ? `M${first[0]} ${y + s * o}Q${x} ${y + s * o * 2.2} ${last[0]} ${y + s * o}`
            : `M${x + s * o} ${first[1]}Q${x + s * o * 2.2} ${y} ${x + s * o} ${last[1]}`;
      g.append(svg("path", { d: bow(1) }), svg("path", { d: bow(-1) }));
      if (flat)
        g.append(
          tip([x, y + o * 1.7], [last[0], y + o]),
          tip([x, y - o * 1.7], [first[0], y - o]),
        );
      else
        g.append(
          tip([x + o * 1.7, y], [x + o, last[1]]),
          tip([x - o * 1.7, y], [x - o, first[1]]),
        );
    } else if (kind === "r" || kind === "w" || kind === "to") {
      g.append(line(pts));
      g.append(
        kind === "r" ? tip(pts[1], first) : tip(pts[pts.length - 2], last),
      );
      if (kind === "to")
        g.append(svg("circle", { class: "box", cx: x, cy: y, r: 30 }));
    } else {
      g.append(line(pts), svg("circle", { class: "box", cx: x, cy: y, r: 34 }));
      if (kind === "R")
        g.append(
          text(
            flat ? x - 14 : x - 62,
            flat ? y - 54 : y + 4,
            "R",
            "end",
            "end",
          ),
          flat
            ? tip([x, y - 66], [x + 34 * dir, y - 66], 30)
            : tip([x - 74, y + 20], [x - 74, y + 54 * dir], 30),
        );
    }
    if (word)
      g.append(
        flat
          ? text(x, y + 92, word)
          : left
            ? text(x - 64, y + 14 + dy, word, "end")
            : text(
                x + 64 + (kind === "rw" ? 40 : 0),
                y + 14 + dy,
                word,
                "start",
              ),
      );
  }
}

function partition(from, x0, kids) {
  const T = at(from),
    ks = kids.map(at),
    top = ks[0].y - 130,
    l = Math.min(...ks.map((k) => k.mx)) - 90,
    r = Math.max(...ks.map((k) => k.mx)) + 90,
    cx = (l + r) / 2,
    g = group(from, kids[0]);
  g.append(
    line([
      [cx, T.b],
      [cx, top - 110],
    ]),
    svg("path", { class: "box", d: `M${cx} ${top - 110}L${r} ${top}H${l}Z` }),
  );
  for (const [i, k] of ks.entries()) {
    const p = group(from, kids[i]);
    p.append(
      line([
        [k.mx, top],
        [k.mx, k.y],
      ]),
    );
  }
}
function net(n, X, Y) {
  const box = el(
    "section",
    {
      class: "net",
      id: n.id,
      style: `width:${n.w}px;height:${n.h}px`,
      "aria-label": n.name,
    },
    title(n, 4000, true),
  );
  put(box, X, Y);
  const y0 = Y + 420,
    g = group(n.id, n.id),
    P = ([x, y]) => [X + x, y0 + y];
  box.style.height = n.h + 420 + "px";
  n.lanes.forEach(([name, x], i) => {
    const end = n.lanes[i + 1]?.[1] ?? n.w;
    g.append(text(X + (x + end) / 2, Y + 330, name, "middle", "lane"));
    if (i)
      g.append(
        svg("path", { class: "divide", d: `M${X + x} ${Y + 260}V${y0 + n.h}` }),
      );
  });
  for (const a of n.arcs) {
    const p = a.map(P);
    g.append(line(p), tip(p[p.length - 2], p[p.length - 1]));
  }
  for (const [, x, y, word, o = {}] of n.steps) {
    const [cx, cy] = P([x, y]);
    g.append(
      svg("rect", {
        class: "box",
        x: cx - 220,
        y: cy - 70,
        width: 440,
        height: 140,
      }),
      text(cx, cy + 20, word, "middle", "step"),
    );
    if (o.f) {
      const p = el(
        "div",
        {
          class: "pins",
          style: `left:${cx + 200}px;top:${cy - 90}px;right:auto`,
        },
        ...o.f.map(pin),
      );
      world.append(p);
    }
  }
  for (const [, x, y, o] of n.places) {
    const [cx, cy] = P([x, y]);
    g.append(svg("circle", { class: "box", cx, cy, r: 64 }));
    if (o.token) g.append(svg("circle", { class: "token", cx, cy, r: 26 }));
    if (o.sign)
      world.append(
        el(
          o.go ? "button" : "span",
          {
            class: "state",
            style: `left:${cx - 64}px;top:${cy - 64}px;--s:url(sign/${o.sign}.png)`,
            "aria-label": o.name,
            onclick: o.go ? () => go(o.go) : null,
          },
          el("i"),
        ),
      );
    if (o.pins)
      world.append(
        el(
          "div",
          {
            class: "pins",
            style: `left:${cx + 40}px;top:${cy + 24}px;right:auto`,
          },
          ...o.pins.map(pin),
        ),
      );
    if (o.name) {
      const [dx, dy, an] = {
        r: [90, 18, "start"],
        l: [-90, 18, "end"],
        b: [0, 124, "middle"],
        rt: [84, -76, "start"],
        rb: [84, 84, "start"],
        lb: [-60, 116, "end"],
      }[o.at];
      g.append(text(cx + dx, cy + dy, o.name, an, "step place"));
    }
  }
  for (const [i, x, y, k] of n.pics) {
    const f = figure({
      ...(shotsById.get(i) ?? { i }),
      i,
      t: null,
      old: null,
      f: null,
      k: k ?? 1,
    });
    f.classList.add("loose", "pic1");
    const [px, py] = P([x, y]);
    f.style.left = px + "px";
    f.style.top = py + "px";
    world.append(f);
  }
}

const areas = {};
function area(id, name, key, x, y, r, b) {
  areas[id] = { x, y: y - 620, w: r - x, h: b - y + 620 };
  world.append(
    el(
      "div",
      { class: "zone", style: `left:${x}px;top:${y - 560}px` },
      name,
      el(
        "small",
        { class: "legend" },
        ...key.map(([k, t]) => el("span", {}, el("i", { class: k }), t)),
      ),
    ),
  );
}
const byId = (id) => NODES.find((n) => n.id === id);

function who(X, Y) {
  const app = enclosure(
    "app",
    "The app",
    "agent",
    grid(5, ...SCREENS.map((n) => node(n, "agent"))),
  );
  const kept = plain(
    "kept",
    "Kept on the device",
    3200,
    "The pairing, and what it saw last",
    "",
  );
  const outer = el(
    "div",
    {
      class: "grid",
      style:
        "grid-template-columns:repeat(4,max-content);grid-template-rows:max-content 1fr;row-gap:420px",
    },
    kept,
    ...OUTSIDE.map((n) => node(n, "agent")),
  );
  kept.style.cssText = "grid-column:1/-1";
  const dv = enclosure(
    "dv",
    "DoubbleVision",
    "area",
    el(
      "div",
      {
        class: "grid",
        style: "grid-template-columns:max-content max-content;column-gap:420px",
      },
      app,
      outer,
    ),
  );
  add(dv);
  const you = plain("you", "You", 1700);
  you.classList.add("person");
  you.prepend(el("i", { class: "man" }));
  add(you);
  put(you, X + dv.offsetWidth / 2 - 850, Y);
  put(dv, X, Y + you.offsetHeight + 460);
  const D = at("dv"),
    y1 = D.b + 1060;

  const bb = add(
    el(
      "section",
      {
        class: "node frame area",
        id: "bb",
        "aria-label": "bb, the server",
        style: `width:${D.w}px`,
      },
      title({ id: "bb", name: "bb, the server" }, 5000, true),
    ),
  );
  const W = at("widget"),
    L = at("lock"),
    T = at("talk");
  put(bb, X, y1);
  const inBB = (box, x, y) => {
    box.style.position = "absolute";
    box.style.left = x - X + "px";
    box.style.top = y + "px";
    bb.append(box);
  };
  const audioX = T.r - 720,
    pushX = W.x - 100;
  const qx = X + 3070;
  inBB(plain("auto", "Automations", 950, "Wakes threads"), X + 120, 330);
  inBB(plain("core", "bb itself", 1150, "Runs threads"), X + 1220, 330);
  inBB(
    plain("decisions", "Decisions", 840, "Orders what waits"),
    X + 2560,
    330,
  );
  inBB(plain("audio", "Audio", 900, "Listens and speaks"), audioX, 330);
  inBB(plain("push", "Push", 800, "Sends what changed"), pushX, 330);
  inBB(
    plain("plans", "Schedules", 950, "When each one runs", ""),
    X + 120,
    1080,
  );
  inBB(
    plain("threads", "Threads", 1730, "Messages, answers, how each one is", ""),
    X + 1220,
    1080,
  );
  inBB(
    plain(
      "queue",
      "What waits for you",
      pushX + 800 - qx,
      "Questions, approvals, plans, keys, next steps, loose ends, and what’s stuck or failed",
      "",
    ),
    qx,
    1080,
  );
  bb.style.height = "1500px";
  put(bb, X, y1);

  put(
    add(
      plain(
        "apple",
        "Apple’s push",
        L.r - W.r + 260,
        "Can’t be seen from here",
      ),
    ),
    W.r - 260,
    D.b + 330,
  );
  const B = at("bb");
  const pool = enclosure(
    "pool",
    "Workers",
    "pool",
    grid(
      4,
      ...[1, 2, 3, 4].map((i) =>
        el(
          "section",
          { class: "node small agent", style: "width:960px" },
          el("b", {}, i === 4 ? "…" : "Worker"),
        ),
      ),
    ),
  );
  const agents = enclosure(
    "agents",
    "Agents at work",
    "agent",
    el(
      "div",
      {
        class: "grid",
        style:
          "grid-template-columns:1000px max-content;column-gap:700px;align-items:center",
      },
      plain("head", "Coordinator", 1000, "Hands out the work"),
      pool,
    ),
  );
  add(agents);
  put(agents, X, B.b + 460);
  agents.style.width = "6900px";
  put(
    add(plain("gh", "GitHub", 1500, "Pull requests, issues, checks")),
    X + 7900,
    B.b + 460,
  );
  boxes.get("gh").style.height = at("agents").h + "px";
  lines();
  area(
    "who",
    "Who does what",
    [
      ["sq", "does something"],
      ["ro", "keeps something"],
      ["ch", "passes it on"],
    ],
    X,
    Y,
    X + D.w,
    at("agents").b,
  );
  return at("agents").b;
}

function what(X, Y) {
  const own = el(
    "section",
    { class: "own", id: "thread-own" },
    ...rows(THREAD),
  );
  const T = add(
    enclosure(
      "thread",
      "Thread",
      "",
      grid(
        2,
        ...[
          ["coordinator", 3600],
          ["subs", 2200],
        ].map(([i, w]) => node({ ...byId(i), w })),
      ),
      own,
    ),
  );
  own.style.width = "5920px";
  const wait = add(
    enclosure(
      "waiting",
      WAITING.name,
      "",
      head(WAITING),
      el(
        "div",
        {
          class: "grid tight",
          style: `grid-template-columns:repeat(${KINDS.length},max-content);grid-template-rows:repeat(${KIND_ROWS.length + 1},auto)`,
        },
        ...KINDS.map((k) => column(k, KIND_ROWS)),
      ),
      el(
        "div",
        { class: "own", style: "width:4260px;margin-top:80px" },
        ...rows(WAITING),
      ),
    ),
  );
  const top = [
    ["server", 1050],
    ["project", 1400],
    ["topic", 760],
    ["automation", 1150],
    ["queued", 1100],
    ["job", 1000],
  ].map(([i, w]) => add(node({ ...byId(i), w })));
  const rowH = Math.max(...top.map((b) => b.offsetHeight)),
    y = Y + rowH + G;
  const x = X + wait.offsetWidth + G;
  put(wait, X, y);
  put(T, x, y);
  put(top[0], x - G - top[0].offsetWidth, Y + rowH - top[0].offsetHeight);
  const rest = top.slice(1),
    gap =
      (T.offsetWidth - rest.reduce((s, b) => s + b.offsetWidth, 0)) /
      (rest.length - 1);
  let tx = x;
  for (const b of rest) {
    put(b, Math.round(tx), Y + rowH - b.offsetHeight);
    tx += b.offsetWidth + gap;
  }
  put(add(node(byId("answer-given"))), X, y + wait.offsetHeight + G);

  const x2 = x + T.offsetWidth + G;
  const talk = add(
    enclosure(
      "entries",
      "In the conversation",
      "",
      grid(
        3,
        ...["letter", "fault", "message", "call", "answer"].map((i) => {
          const b = node({
            ...byId(i),
            w:
              i === "call"
                ? 2320
                : i === "message" || i === "answer"
                  ? 1300
                  : 1100,
          });
          if (i === "call") b.style.gridColumn = "span 2";
          return b;
        }),
      ),
    ),
  );
  put(talk, x2, y);
  const x3 = x2 + talk.offsetWidth + G,
    M = at("message"),
    A = at("answer");
  const said = add(
      enclosure(
        "said",
        "In your words",
        "",
        grid(
          2,
          ...["mention", "command"].map((i) => node({ ...byId(i), w: 1000 })),
        ),
      ),
    ),
    inside = add(
      enclosure(
        "inside",
        "In its words",
        "",
        grid(
          2,
          ...["link", "picture"].map((i) => node({ ...byId(i), w: 1000 })),
        ),
        el("div", { style: "height:100px" }),
        node({ ...byId("page"), w: 2100 }),
      ),
    );
  put(said, x3, M.y - 40);
  put(inside, x3, Math.max(A.y - 40, at("said").b + 160));

  const states = add(
    el(
      "div",
      {
        class: "grid tight group",
        id: "how",
        style: `grid-template-columns:repeat(5,max-content);grid-template-rows:repeat(4,auto)`,
      },
      ...STATES.map((n) => column(n, STATE_ROWS)),
    ),
  );
  const placed = add(
    el(
      "div",
      {
        class: "grid tight group",
        id: "where",
        style: `grid-template-columns:repeat(3,max-content);grid-template-rows:repeat(4,auto)`,
      },
      ...PLACED.map((n) => column(n, STATE_ROWS)),
    ),
  );
  const y4 = y + T.offsetHeight + 480;
  put(states, x, y4);
  put(placed, x + T.offsetWidth - placed.offsetWidth, y4);

  const hub = add(
    enclosure(
      "github",
      "On GitHub",
      "",
      el(
        "div",
        {
          class: "grid",
          style: `grid-template-columns:max-content max-content;column-gap:${G}px`,
        },
        node({ ...byId("pull"), w: 2300 }),
        el(
          "div",
          { class: "stack" },
          ...["issue", "checks", "changes"].map((i) =>
            node({ ...byId(i), w: 1700 }),
          ),
        ),
      ),
    ),
  );
  put(
    hub,
    x + (T.offsetWidth - hub.offsetWidth) / 2,
    y4 + Math.max(states.offsetHeight, placed.offsetHeight) + 420,
  );
  partition(
    "thread",
    0,
    STATES.map((n) => n.id),
  );
  partition(
    "thread",
    0,
    PLACED.map((n) => n.id),
  );
  relations();
  const r = at("inside").r,
    b = Math.max(...["github", "answer-given", "inside"].map((i) => at(i).b));
  area(
    "what",
    "What there is",
    [
      ["ro", "a thing"],
      ["sq", "how two belong together"],
      ["ar", "to exactly one"],
    ],
    X,
    Y,
    r,
    b,
  );
  return { r, b };
}

function layout() {
  const whoB = who(0, 0),
    W = at("dv").w,
    x = W + 1100;
  net(NETS[0], x, 0);
  net(NETS[1], x, at("life").b + 500);
  area(
    "when",
    "What happens",
    [
      ["sq", "a step"],
      ["ro", "a state"],
    ],
    x,
    0,
    x + NETS[0].w,
    at("wait").b,
  );
  const { r, b } = what(0, Math.max(whoB, at("wait").b) + 1500);

  const width = Math.max(r, x + NETS[0].w),
    y0 = b + 1300;
  let y = y0,
    row = [],
    used = 0;
  const close = () => {
    y += Math.max(...row.map((b) => b.offsetHeight)) + 110;
    row = [];
    used = 0;
  };
  for (const b of [...FINDINGS.map(finding), matrix()]) {
    add(b);
    if (used && used + b.offsetWidth > width) close();
    put(b, used, y);
    row.push(b);
    used += b.offsetWidth + 120;
  }
  close();
  area("findings", "Findings", [], 0, y0, width, y);
}
function lightEdges(id) {
  let any = false;
  for (const g of edges.children) {
    const on = id && (g.dataset.a === id || g.dataset.b === id);
    g.classList.toggle("on", !!on);
    any ||= on;
  }
  edges.classList.toggle("some", !!any);
}

const view = { x: 0, y: 0, z: 0.1 };
const MIN = 0.015,
  MAX = 4;
let settle, flight;
function show() {
  world.style.transform = `translate(${view.x}px,${view.y}px) scale(${view.z})`;
  world.classList.add("moving");
  $("#level").textContent = Math.round(view.z * 100) + " %";
  const g = 48 * view.z * (view.z < 0.3 ? 8 : view.z < 0.8 ? 2 : 1);
  stage.style.background = `radial-gradient(circle,var(--dot) 1.2px,transparent 1.6px) ${view.x}px ${view.y}px/${g}px ${g}px`;
  clearTimeout(settle);
  settle = setTimeout(() => {
    world.classList.remove("moving");
    document.documentElement.style.setProperty("--z", view.z);
    document.body.classList.toggle("far", view.z < 0.22);
  }, 90);
}
function zoomAt(cx, cy, f) {
  cancelAnimationFrame(flight);
  const z = Math.min(MAX, Math.max(MIN, view.z * f)),
    r = z / view.z;
  view.x = cx - (cx - view.x) * r;
  view.y = cy - (cy - view.y) * r;
  view.z = z;
  show();
}
function fly(r, fill = 0.92, now = false) {
  const small = innerWidth <= 640,
    open = document.body.classList.contains("side");
  const L = open && !small ? 364 : 0,
    T = 68,
    R = 0,
    B = open && small ? innerHeight * 0.56 + 60 : 20;
  const W = innerWidth - L - R,
    H = innerHeight - T - B;
  const z = Math.min(
    (W * fill) / r.w,
    (H * fill) / r.h,
    fill < 0.9 ? 2.5 : 1.2,
  );
  const to = {
    z,
    x: L + W / 2 - (r.x + r.w / 2) * z,
    y: T + H / 2 - (r.y + r.h / 2) * z,
  };
  cancelAnimationFrame(flight);
  if (now || reduced.matches || document.hidden) {
    Object.assign(view, to);
    show();
    return;
  }

  const from = { ...view },
    t0 = performance.now(),
    c = (v) => ({
      x: (innerWidth / 2 - v.x) / v.z,
      y: (innerHeight / 2 - v.y) / v.z,
    });
  const a = c(from),
    b = c(to);
  const step = (t) => {
    const p = Math.min(1, (t - t0) / 480),
      e = 1 - (1 - p) ** 3;
    view.z = from.z * (to.z / from.z) ** e;
    const q =
      Math.abs(to.z - from.z) < 1e-6
        ? e
        : (1 / view.z - 1 / from.z) / (1 / to.z - 1 / from.z);
    view.x = innerWidth / 2 - (a.x + (b.x - a.x) * q) * view.z;
    view.y = innerHeight / 2 - (a.y + (b.y - a.y) * q) * view.z;
    if (p < 1) {
      show();
      flight = requestAnimationFrame(step);
    } else {
      Object.assign(view, to);
      show();
    }
  };
  flight = requestAnimationFrame(step);
}
function rectOf(e) {
  const r = e.getBoundingClientRect();
  return {
    x: (r.left - view.x) / view.z,
    y: (r.top - view.y) / view.z,
    w: r.width / view.z,
    h: r.height / view.z,
  };
}
const frame = (e, fill) => {
  if (!moved) fly(rectOf(e), fill);
};
const whole = (now) => {
  const a = ["who", "when", "what"].map((k) => areas[k]),
    x = Math.min(...a.map((o) => o.x)),
    y = Math.min(...a.map((o) => o.y));
  fly(
    {
      x,
      y,
      w: Math.max(...a.map((o) => o.x + o.w)) - x,
      h: Math.max(...a.map((o) => o.y + o.h)) - y,
    },
    0.96,
    now,
  );
};
function diagram(id, now) {
  clear();
  mark(id);
  fly(areas[id], 0.94, now);
  history.replaceState(null, "", "#" + id);
}
const mark = (id) =>
  document
    .querySelectorAll("[data-area]")
    .forEach((b) => b.setAttribute("aria-pressed", b.dataset.area === id));

let current;
function go(id, now) {
  if (moved && !now) return;
  if (areas[id]) return diagram(id, now);
  const box = boxes.get(id);
  if (!box) return;
  mark();
  boxes.get(current)?.classList.remove("sel");
  current = id;
  box.classList.add("sel");
  lightEdges(/^f\d/.test(id) ? null : id);
  history.replaceState(null, "", "#" + id);
  fly(at(id), 0.92, now);
  document
    .querySelectorAll("#list button")
    .forEach((b) => b.setAttribute("aria-current", b.dataset.id === id));
}
function clear() {
  mark();
  boxes.get(current)?.classList.remove("sel");
  current = null;
  lightEdges(null);
  history.replaceState(null, "", location.pathname + location.search);
}

const fingers = new Map();
let moved = false,
  start;
stage.addEventListener("pointerdown", (e) => {
  if (e.pointerType === "mouse" && e.button > 1) return;
  cancelAnimationFrame(flight);
  fingers.set(e.pointerId, { x: e.clientX, y: e.clientY });
  if (fingers.size === 1) {
    moved = false;
    start = { x: e.clientX, y: e.clientY };
  }
});
addEventListener("pointermove", (e) => {
  const was = fingers.get(e.pointerId);
  if (!was) return;
  const is = { x: e.clientX, y: e.clientY };
  if (fingers.size === 1) {
    if (!moved && Math.hypot(is.x - start.x, is.y - start.y) < 5) return;
    if (!moved) {
      moved = true;
      stage.classList.add("drag");
    }
    view.x += is.x - was.x;
    view.y += is.y - was.y;
    fingers.set(e.pointerId, is);
    show();
  } else if (fingers.size === 2) {
    moved = true;
    const other = [...fingers].find(([id]) => id !== e.pointerId)[1];
    const d0 = Math.hypot(was.x - other.x, was.y - other.y),
      d1 = Math.hypot(is.x - other.x, is.y - other.y);
    const m0 = { x: (was.x + other.x) / 2, y: (was.y + other.y) / 2 },
      m1 = { x: (is.x + other.x) / 2, y: (is.y + other.y) / 2 };
    view.x += m1.x - m0.x;
    view.y += m1.y - m0.y;
    fingers.set(e.pointerId, is);
    zoomAt(m1.x, m1.y, d1 / Math.max(1, d0));
  }
});
const up = (e) => {
  if (!fingers.delete(e.pointerId)) return;
  if (fingers.size === 1) start = { ...[...fingers.values()][0] };
  if (!fingers.size) {
    stage.classList.remove("drag");
    setTimeout(() => (moved = false), 0);
  }
};
addEventListener("pointerup", up);
addEventListener("pointercancel", up);
stage.addEventListener("click", (e) => {
  if (!moved && (e.target === stage || e.target === world)) clear();
});
stage.addEventListener("dblclick", (e) => {
  const n = e.target.closest?.(".node[id]");
  if (n) go(n.id);
  else zoomAt(e.clientX, e.clientY, 2);
});
stage.addEventListener(
  "wheel",
  (e) => {
    e.preventDefault();
    cancelAnimationFrame(flight);
    const unit = e.deltaMode === 1 ? 16 : 1;
    if (e.ctrlKey || e.metaKey)
      zoomAt(
        e.clientX,
        e.clientY,
        Math.exp((-e.deltaY * unit) / (Math.abs(e.deltaY) > 40 ? 300 : 90)),
      );
    else {
      view.x -= (e.shiftKey && !e.deltaX ? e.deltaY : e.deltaX) * unit;
      view.y -= (e.shiftKey && !e.deltaX ? 0 : e.deltaY) * unit;
      show();
    }
  },
  { passive: false },
);
for (const g of ["gesturestart", "gesturechange"])
  addEventListener(g, (e) => e.preventDefault());
addEventListener("keydown", (e) => {
  if (e.metaKey || e.ctrlKey || e.altKey) return;
  const s = 120,
    c = [innerWidth / 2, innerHeight / 2];
  const keys = {
    "+": () => zoomAt(...c, 1.3),
    "=": () => zoomAt(...c, 1.3),
    "-": () => zoomAt(...c, 1 / 1.3),
    0: () => {
      clear();
      whole();
    },
    1: () => diagram("who"),
    2: () => diagram("when"),
    3: () => diagram("what"),
    4: () => diagram("findings"),
    Escape: () => {
      if (current) {
        clear();
        whole();
      } else panel(false);
    },
  };
  if (
    document.activeElement === stage ||
    document.activeElement === document.body
  )
    Object.assign(keys, {
      ArrowLeft: () => {
        view.x += s;
        show();
      },
      ArrowRight: () => {
        view.x -= s;
        show();
      },
      ArrowUp: () => {
        view.y += s;
        show();
      },
      ArrowDown: () => {
        view.y -= s;
        show();
      },
    });
  if (keys[e.key]) {
    e.preventDefault();
    keys[e.key]();
  }
});
$("#zoom").addEventListener("click", (e) => {
  const z = e.target.dataset.z;
  if (z === "fit") {
    clear();
    whole();
  } else if (z)
    zoomAt(innerWidth / 2, innerHeight / 2, z === "in" ? 1.4 : 1 / 1.4);
});

let tab = "findings";
function list() {
  const L = $("#list");
  L.replaceChildren();
  if (tab === "findings") {
    let kind;
    for (const f of FINDINGS) {
      if (f.kind !== kind) L.append(el("h4", {}, (kind = f.kind)));
      L.append(
        el(
          "button",
          {
            "data-id": "f" + f.n,
            "aria-current": current === "f" + f.n,
            onclick: () => pick("f" + f.n),
          },
          el("span", { class: `n ${f.issue ? "done" : ""}` }, String(f.n)),
          el("span", {}, f.title),
          f.issue ? el("small", {}, `#${f.issue}`) : null,
        ),
      );
    }
  } else {
    const entry = (n) =>
      L.append(
        el(
          "button",
          {
            class: "c",
            "data-id": n.id,
            "aria-current": current === n.id,
            onclick: () => pick(n.id),
          },
          el("span", {}, n.name),
          el(
            "small",
            {},
            String((n.views ?? n.cells ?? []).filter((v) => v.i).length || ""),
          ),
        ),
      );
    L.append(
      el(
        "button",
        { class: "c", "data-id": "cover", onclick: () => pick("cover") },
        el("span", {}, "What is shown where"),
      ),
    );
    for (const [name, ns] of [
      ["Who does what", [...SCREENS, ...OUTSIDE]],
      ["What happens", NETS],
      ["What waits for you", KINDS],
      ["How a thread is", [...STATES, ...PLACED]],
      ["What there is", [THREAD, WAITING, ...NODES]],
    ]) {
      L.append(el("h4", {}, name));
      ns.forEach(entry);
    }
  }
}
const pick = (id) => {
  moved = false;
  go(id);
};
function panel(on) {
  document.body.classList.toggle("side", on);
  $("#open").setAttribute("aria-expanded", on);
}
$("#open").onclick = () => panel(!document.body.classList.contains("side"));
$("#close").onclick = () => panel(false);
document.querySelectorAll("[data-tab]").forEach(
  (b) =>
    (b.onclick = () => {
      tab = b.dataset.tab;
      document
        .querySelectorAll("[data-tab]")
        .forEach((o) => o.setAttribute("aria-selected", o === b));
      list();
    }),
);
$("#count").textContent = FINDINGS.length;

const GROUPS = {
  iPhone: ["list", "thread", "detail", "inbox", "talk"],
  iPad: ["pad"],
  Mac: ["mac"],
  "Vision Pro": ["vision"],
  Watch: ["watch"],
  Widgets: ["widget"],
  "Lock Screen": ["live"],
};
let only;
for (const [name, ps] of Object.entries(GROUPS)) {
  const b = el(
    "button",
    {
      "aria-pressed": "false",
      onclick: () => {
        only = only === name ? null : name;
        document
          .querySelectorAll("#places button")
          .forEach((o) => o.setAttribute("aria-pressed", o === b && !!only));
        document.body.classList.toggle("off", !!only);
        document
          .querySelectorAll("#world figure")
          .forEach((f) =>
            f.classList.toggle("keep", ps.includes(f.dataset.place)),
          );
      },
    },
    name,
  );
  $("#places").append(b);
}

layout();
list();
document
  .querySelectorAll("[data-area]")
  .forEach((b) => (b.onclick = () => diagram(b.dataset.area)));
panel(innerWidth > 900);
const first = location.hash.slice(1);
if (boxes.has(first) || areas[first]) go(first, true);
else if (innerWidth <= 640) diagram("who", true);
else whole(true);
addEventListener("hashchange", () => {
  const id = location.hash.slice(1);
  if (id !== current) {
    moved = false;
    go(id);
  }
});
addEventListener("resize", () => {
  if (!current) show();
});
