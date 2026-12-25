function installConversation(isWanted) {
  if (window.__bbVisionConversation) return;

  var WINDOW = "[data-thread-window]:not([data-surface-tone])";
  var VIEWPORT = "[data-page-scroll-viewport]";
  var FOOTER = "[data-scroll-footer]";
  var BESIDE = "[data-scroll-overlay] [data-thread-rail]";
  var NATIVE = "data-bb-vision-conversation";
  var QUEUE = "data-bb-vision-queue";
  var ACTIONS = 'button[aria-label="Message actions"]';
  var THREAD = /\/threads\/(thr_[^/?#]+)/;
  var STEPS = [0.04, 0.27, 0.5, 0.73, 0.96];
  var SETTLED = 300;
  var LONGEST_WATCH = 1500;
  var CHECK = 500;

  var isTaken = isWanted;
  var last = "null";
  var isDue = false;
  var isWatching = false;
  var watchedSince = 0;
  var changedAt = 0;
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

  var keptFree = function (viewport) {
    var right = viewport.getBoundingClientRect().right;
    var content = viewport.firstElementChild;
    var padding = content ? getComputedStyle(content).paddingInlineEnd : "";
    var beside = viewport.closest(WINDOW).querySelectorAll(BESIDE);
    return Array.from(beside).reduce(
      function (most, element) {
        var rect = element.getBoundingClientRect();
        return rect.width < 1 ? most : Math.max(most, right - rect.left);
      },
      parseFloat(padding) || 0,
    );
  };

  var frameOf = function (viewport) {
    var frame = rectOf(viewport);
    frame.width -= keptFree(viewport);
    return frame;
  };

  var outermost = function (element, viewport) {
    var found = element;
    var parent = element.parentElement;
    while (parent && !parent.contains(viewport)) {
      if (getComputedStyle(parent).pointerEvents !== "none") found = parent;
      parent = parent.parentElement;
    }
    var isBare = found !== element && !found.getClientRects().length;
    return isBare ? element : found;
  };

  var coversOf = function (viewport, footer) {
    var rect = frameOf(viewport);
    var bottom = rect.y + rect.height;
    if (footer) bottom = footer.getBoundingClientRect().top;
    var tall = bottom - rect.y;
    var covers = new Set();
    if (tall < 1) return [];
    STEPS.forEach(function (across) {
      STEPS.forEach(function (down) {
        var top = document.elementFromPoint(
          rect.x + rect.width * across,
          rect.y + tall * down,
        );
        if (!top || top.contains(viewport)) return;
        if (viewport.contains(top) && !(footer && footer.contains(top))) return;
        covers.add(outermost(top, viewport));
      });
    });
    return Array.from(covers).map(rectOf);
  };

  var probe = document.createElement("div");
  probe.className = "bg-background";
  probe.hidden = true;

  var colorOf = function () {
    if (!probe.isConnected) document.body.appendChild(probe);
    var color = getComputedStyle(probe).backgroundColor;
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

  var footerOf = function (viewport) {
    var footer = viewport.querySelector(FOOTER);
    return footer ? footer.getBoundingClientRect().height : 0;
  };

  var placeOf = function (found) {
    if (!found) return "";
    return JSON.stringify([frameOf(found.viewport), footerOf(found.viewport)]);
  };

  var read = function (found) {
    var footer = found.viewport.querySelector(FOOTER);
    return {
      threadID: found.id,
      frame: frameOf(found.viewport),
      footer: footerOf(found.viewport),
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
    if (placeOf(found) !== lastFrame) startWatch();
    var json = JSON.stringify(state);
    if (json === last) return;
    last = json;
    post({ type: "conversation", conversation: state });
  };

  var watch = function () {
    var found = find();
    var frame = placeOf(found);
    var now = performance.now();
    if (frame !== lastFrame) {
      lastFrame = frame;
      changedAt = now;
      look();
    }
    if (now - changedAt < SETTLED && now - watchedSince < LONGEST_WATCH)
      requestAnimationFrame(watch);
    else isWatching = false;
  };

  function startWatch() {
    if (isWatching) return;
    isWatching = true;
    watchedSince = changedAt = performance.now();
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
    takeQueue: function (value) {
      document.documentElement.toggleAttribute(QUEUE, value);
      lookSoon();
    },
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
    look: function (names) {
      var root = document.documentElement;
      var style = getComputedStyle(root);
      var tokens = {};
      JSON.parse(names).forEach(function (name) {
        tokens[name] = style.getPropertyValue(name).trim();
      });
      return JSON.stringify({
        isDark: root.classList.contains("dark"),
        tokens: tokens,
      });
    },
    act: function (rowID, label) {
      var found = find();
      var row =
        found &&
        found.viewport.querySelector(
          '[data-timeline-row-id="' + CSS.escape(rowID) + '"]',
        );
      if (!row) return false;
      var button = Array.from(row.querySelectorAll("button")).find(
        function (candidate) {
          return candidate.getAttribute("aria-label") === label;
        },
      );
      if (button) {
        button.click();
        return true;
      }
      var trigger = row.querySelector(ACTIONS);
      return trigger ? window.__bbVisionMenus.pick(trigger, label) : false;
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
    [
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
    " [data-overflow-fade] { display: none !important; } html[" +
    NATIVE +
    "][" +
    QUEUE +
    '] [data-app-composer-role="primary"] section[aria-label="Queued messages"]' +
    " { display: none !important; }";
  document.documentElement.appendChild(style);

  new MutationObserver(lookSoon).observe(document, {
    attributes: true,
    attributeFilter: [
      "class",
      "data-bb-vision-asks",
      "data-bb-vision-empty",
      "data-state",
      "hidden",
      "open",
      "style",
    ],
    childList: true,
    subtree: true,
  });
  window.addEventListener("resize", startWatch);
  window.addEventListener("popstate", lookSoon);
  document.addEventListener("transitionend", lookSoon, true);
  setInterval(function () {
    if (placeOf(find()) !== lastFrame) startWatch();
  }, CHECK);
  lookSoon();
}
