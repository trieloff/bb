function installConversation(isWanted, isBehind) {
  if (window.__bbVisionConversation) return;

  var WINDOW = "[data-thread-window]:not([data-surface-tone])";
  var VIEWPORT = "[data-page-scroll-viewport]";
  var FOOTER = "[data-scroll-footer]";
  var NATIVE = "data-bb-vision-conversation";
  var THREAD = /\/threads\/(thr_[^/?#]+)/;
  var STEPS = [0.04, 0.27, 0.5, 0.73, 0.96];
  var SETTLED = 4;
  var LONGEST_WATCH = 90;

  var isTaken = isWanted;
  var last = "null";
  var isDue = false;
  var isWatching = false;
  var watched = 0;
  var stillFor = 0;
  var lastFrame = "";
  var colors = new Map();

  var post = function (message) {
    window.webkit.messageHandlers.bbPage.postMessage(JSON.stringify(message));
  };

  var isShown = function (element) {
    return element.getClientRects().length > 0;
  };

  var find = function () {
    var windows = Array.from(document.querySelectorAll(WINDOW)).filter(isShown);
    var thread = THREAD.exec(location.pathname);
    var viewport =
      thread && windows.length === 1 && windows[0].querySelector(VIEWPORT);
    return viewport ? { id: thread[1], viewport: viewport } : null;
  };

  var rectOf = function (element) {
    var rect = element.getBoundingClientRect();
    return {
      x: rect.left,
      y: rect.top,
      width: rect.width,
      height: rect.height,
    };
  };

  var outermost = function (element, viewport) {
    var found = element;
    while (found.parentElement && !found.parentElement.contains(viewport)) {
      found = found.parentElement;
    }
    var isBare = found !== element && !found.getClientRects().length;
    return isBare ? element : found;
  };

  var coversOf = function (viewport, footer) {
    var rect = viewport.getBoundingClientRect();
    var bottom = footer ? footer.getBoundingClientRect().top : rect.bottom;
    var tall = bottom - rect.top;
    var covers = new Set();
    if (tall < 1) return [];
    STEPS.forEach(function (across) {
      STEPS.forEach(function (down) {
        var top = document.elementFromPoint(
          rect.left + rect.width * across,
          rect.top + tall * down,
        );
        if (!top || top.contains(viewport)) return;
        if (viewport.contains(top) && !(footer && footer.contains(top))) return;
        covers.add(outermost(top, viewport));
      });
    });
    return Array.from(covers).map(rectOf);
  };

  var colorOf = function () {
    var probe = document.createElement("div");
    probe.className = "bg-background";
    probe.hidden = true;
    document.body.appendChild(probe);
    var color = getComputedStyle(probe).backgroundColor;
    probe.remove();
    if (colors.has(color)) return colors.get(color);
    var context = document.createElement("canvas").getContext("2d");
    context.fillStyle = color;
    context.fillRect(0, 0, 1, 1);
    var painted = context.getImageData(0, 0, 1, 1).data;
    colors.set(
      color,
      painted[3] === 255 ? Array.from(painted).slice(0, 3) : null,
    );
    return colors.get(color);
  };

  var read = function (found) {
    var footer = found.viewport.querySelector(FOOTER);
    return {
      threadID: found.id,
      frame: rectOf(found.viewport),
      footer: footer ? footer.getBoundingClientRect().height : 0,
      covers: coversOf(found.viewport, footer),
      color: colorOf(),
    };
  };

  var mark = function (isMarked) {
    document.documentElement.toggleAttribute(NATIVE, isMarked);
  };

  var look = function () {
    isDue = false;
    var found = find();
    mark(isTaken && found !== null);
    var state = found && read(found);
    if (JSON.stringify(state && state.frame) !== lastFrame) startWatch();
    var json = JSON.stringify(state);
    if (json === last) return;
    last = json;
    post({ type: "conversation", conversation: state });
  };

  var watch = function () {
    var found = find();
    var frame = JSON.stringify(found && rectOf(found.viewport));
    stillFor = frame === lastFrame ? stillFor + 1 : 0;
    lastFrame = frame;
    watched += 1;
    if (stillFor === 0) look();
    if (stillFor < SETTLED && watched < LONGEST_WATCH)
      requestAnimationFrame(watch);
    else isWatching = false;
  };

  function startWatch() {
    if (isWatching) return;
    isWatching = true;
    stillFor = 0;
    watched = 0;
    requestAnimationFrame(watch);
  }

  function lookSoon() {
    if (isDue) return;
    isDue = true;
    setTimeout(look, 60);
  }

  var decoded = function (address) {
    try {
      return decodeURI(address);
    } catch {
      return address;
    }
  };

  window.__bbVisionConversation = {
    take: function (value) {
      isTaken = value;
      look();
    },
    openLink: function (address) {
      var found = find();
      var wanted = decoded(address);
      var link =
        found &&
        Array.from(found.viewport.querySelectorAll("a[href]")).find(
          function (candidate) {
            return decoded(candidate.getAttribute("href")) === wanted;
          },
        );
      if (link) link.click();
      return Boolean(link);
    },
    stir: function () {
      window.dispatchEvent(
        Object.assign(new Event("touchstart"), {
          touches: [],
          changedTouches: [],
        }),
      );
    },
  };

  var root = "html[" + NATIVE + "] ";
  var inWindow = root + WINDOW + " " + VIEWPORT + " > div > ";
  var style = document.createElement("style");
  style.textContent =
    inWindow +
    "div:not(" +
    FOOTER +
    ") { visibility: hidden !important; } " +
    root +
    WINDOW +
    " " +
    VIEWPORT +
    " { overflow-anchor: none; } " +
    (isBehind
      ? [
          root + "body",
          root + 'main[data-sidebar="inset"]',
          inWindow + FOOTER + " > div",
        ].join(", ") +
        " { background: transparent !important; } " +
        root +
        '[data-variant="sidebar"][data-side="left"][role="dialog"][inert]' +
        " { visibility: hidden !important; } " +
        inWindow +
        FOOTER +
        " [data-overflow-fade] { display: none !important; } "
      : "");
  document.documentElement.appendChild(style);

  new MutationObserver(lookSoon).observe(document, {
    attributes: true,
    attributeFilter: ["class", "data-state", "hidden", "open", "style"],
    childList: true,
    subtree: true,
  });
  window.addEventListener("resize", startWatch);
  window.addEventListener("popstate", lookSoon);
  document.addEventListener("transitionend", lookSoon, true);
  lookSoon();
}
