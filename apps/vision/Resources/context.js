function installContext() {
  if (window.__bbVisionContext) return;

  var CARD = "[data-thread-context-card]";
  var POPUP = "[data-radix-popper-content-wrapper]";
  var OVERLAY = "[data-scroll-overlay]";
  var VIEWPORT = "[data-page-scroll-viewport]";
  var BLOCK =
    "[data-thread-context-card-rows], [data-thread-context-card-section]";
  var CONTENTS = "[data-thread-context-card-body] :not([data-bb-plugin-root])";
  var FRAME = "[data-thread-context-card-row-frame]";
  var MAIN = "[data-thread-context-card-row]";
  var TRAILING = "[data-thread-context-card-row-trailing]";
  var ACTION = "[data-thread-context-card-row-action]";
  var MORE = "li > button[aria-expanded]";
  var SWITCH = "[role=switch]";
  var CONTROL =
    "button, a[href], input, textarea, select, iframe, canvas, video," +
    " [contenteditable=true], [role=slider], [role=button]";
  var UNSEEN = ".sr-only, svg, [hidden], [aria-hidden=true]";
  var STRANGE = "data-bb-vision-strange";
  var EMPTY = "data-bb-vision-empty";
  var ROOM = "--bb-vision-context";
  var MARGIN = 24;
  var WIDEST_TEXT = 760;
  var SEEN_AT = [0.1, 0.5, 0.9];

  var ids = new WeakMap();
  var nextId = 0;
  var last = "null";
  var isDue = false;
  var watched = null;

  var post = function (message) {
    window.webkit.messageHandlers.bbPage.postMessage(JSON.stringify(message));
  };

  var all = function (element, selector) {
    return element ? Array.from(element.querySelectorAll(selector)) : [];
  };

  var isShown = function (element) {
    return element.getClientRects().length > 0;
  };

  var idOf = function (element) {
    if (!ids.has(element)) ids.set(element, "c" + String(nextId++));
    return ids.get(element);
  };

  var wordsOf = function (element, skipped) {
    if (!element) return "";
    var walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
    var words = [];
    while (walker.nextNode()) {
      var parent = walker.currentNode.parentElement;
      var unseen = parent.closest(skipped ? UNSEEN + ", " + skipped : UNSEEN);
      if (unseen && element.contains(unseen)) continue;
      words.push(walker.currentNode.data);
    }
    return words.join(" ").replace(/\s+/g, " ").trim();
  };

  var labelOf = function (element) {
    return (
      element.getAttribute("aria-label") ||
      wordsOf(element) ||
      element.title ||
      ""
    );
  };

  var iconOf = function (element) {
    var icon = element && element.querySelector("[data-icon]");
    return icon ? icon.getAttribute("data-icon") : null;
  };

  var readControl = function (control) {
    return {
      id: idOf(control),
      title: labelOf(control),
      icon: iconOf(control),
      isDisabled: control.disabled === true,
      hasLabel: wordsOf(control) !== "",
    };
  };

  var detailOf = function (trailing) {
    if (!trailing) return null;
    var named = trailing.querySelector("[aria-label]:not(" + SWITCH + ")");
    return (
      wordsOf(trailing, SWITCH) ||
      (named && named.getAttribute("aria-label")) ||
      null
    );
  };

  var readRow = function (frame) {
    if (!frame.matches(FRAME))
      return {
        id: idOf(frame),
        title: wordsOf(frame),
        icon: null,
        detail: null,
        isPressable: true,
        isDisabled: false,
        isExpanded: frame.getAttribute("aria-expanded") === "true",
        toggle: null,
        actions: [],
      };
    var main = frame.querySelector(MAIN);
    var trailing = main.querySelector(TRAILING);
    var toggle = frame.querySelector(SWITCH);
    var label = Array.from(main.children)
      .filter(function (part) {
        return part !== trailing;
      })
      .pop();
    var leading = main.firstElementChild;
    return {
      id: idOf(main),
      title: wordsOf(label) || main.title,
      icon:
        leading === label
          ? null
          : leading.getAttribute("data-icon") || iconOf(leading) || "",
      detail: detailOf(trailing),
      isPressable: main.matches("button"),
      isDisabled: main.disabled === true,
      isExpanded: null,
      toggle: toggle && {
        id: idOf(toggle),
        title: labelOf(toggle),
        isOn: toggle.getAttribute("aria-checked") === "true",
        isDisabled: toggle.disabled === true,
      },
      actions: all(frame, ACTION + " button").map(readControl),
    };
  };

  var headingOf = function (block) {
    var title = block.querySelector("h3");
    return title ? title.parentElement.parentElement : null;
  };

  var readSection = function (block) {
    var heading = headingOf(block);
    var title = heading && heading.querySelector("h3");
    var toggle = title && title.querySelector("button[aria-expanded]");
    var count = toggle ? toggle.children[1] : title && title.nextElementSibling;
    return {
      id: idOf(block),
      title: title ? wordsOf(toggle ? toggle.children[0] : title) : null,
      count: (count && !count.matches(CONTROL) && wordsOf(count)) || null,
      toggleID: toggle ? idOf(toggle) : null,
      isCollapsed:
        toggle !== null && toggle.getAttribute("aria-expanded") === "false",
      actions: all(heading, "button")
        .filter(function (control) {
          return control !== toggle && isShown(control);
        })
        .map(readControl),
      rows: all(block, FRAME + ", " + MORE)
        .filter(isShown)
        .map(readRow),
    };
  };

  var isKnown = function (element, block) {
    var heading = headingOf(block);
    if (heading && heading.contains(element)) return true;
    if (element.closest(MORE)) return true;
    var frame = element.closest(FRAME);
    if (!frame || !frame.querySelector(MAIN)) return false;
    var control = element.closest(CONTROL);
    return (
      !control ||
      !frame.contains(control) ||
      control.matches(MAIN + ", " + SWITCH + ", " + ACTION + " button")
    );
  };

  var isStrange = function (card) {
    return all(card, BLOCK).some(function (block) {
      var walker = document.createTreeWalker(
        block,
        NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT,
      );
      while (walker.nextNode()) {
        var node = walker.currentNode;
        var isText = node.nodeType === Node.TEXT_NODE;
        if (isText ? !node.data.trim() : !node.matches(CONTROL)) continue;
        var element = isText ? node.parentElement : node;
        if (isShown(element) && !isKnown(element, block)) return true;
      }
      return false;
    });
  };

  var isCovered = function (card) {
    var rect = card.getBoundingClientRect();
    return SEEN_AT.some(function (down) {
      var top = document.elementFromPoint(
        rect.left + rect.width / 2,
        rect.top + rect.height * down,
      );
      return top !== null && !card.contains(top) && !top.contains(card);
    });
  };

  var find = function () {
    var cards = all(document, CARD).filter(isShown);
    var opened = cards.find(function (card) {
      return card.closest(POPUP);
    });
    if (opened) return { card: opened, isPinned: false };
    return cards.length === 1 ? { card: cards[0], isPinned: true } : null;
  };

  var read = function (found) {
    var rect = found.card.getBoundingClientRect();
    var overlay = found.card.closest(OVERLAY);
    var bottom = overlay
      ? overlay.getBoundingClientRect().bottom
      : window.innerHeight;
    return {
      isPinned: found.isPinned,
      isCovered: found.isPinned && isCovered(found.card),
      frame: {
        x: rect.left,
        y: rect.top,
        width: rect.width,
        height: Math.max(0, bottom - rect.top - 12),
      },
      sections: all(found.card, BLOCK)
        .filter(isShown)
        .map(readSection)
        .filter(function (section) {
          return section.title !== null || section.rows.length > 0;
        }),
    };
  };

  var makeRoom = function (found) {
    if (!found || !found.isPinned) return;
    var root = document.documentElement.style;
    var room = Math.ceil(found.card.offsetWidth) + MARGIN + "px";
    if (root.getPropertyValue(ROOM) !== room) root.setProperty(ROOM, room);
  };

  var follow = function (card) {
    var overlay = (card && card.closest(OVERLAY)) || null;
    if (overlay === watched) return;
    if (watched) resizes.unobserve(watched);
    if (overlay) resizes.observe(overlay);
    watched = overlay;
  };

  var look = function () {
    isDue = false;
    all(document, CARD).forEach(function (card) {
      var isLeft = isStrange(card);
      card.toggleAttribute(STRANGE, isLeft);
      card.toggleAttribute(EMPTY, !card.querySelector(CONTENTS));
      if (isLeft) card.removeAttribute("aria-hidden");
      else card.setAttribute("aria-hidden", "true");
    });
    var found = find();
    follow(found && found.card);
    makeRoom(found);
    if (found && found.card.hasAttribute(STRANGE)) found = null;
    var state = found && read(found);
    var json = JSON.stringify(state);
    if (json === last) return;
    last = json;
    post({ type: "context", context: state });
  };

  function lookSoon() {
    if (isDue) return;
    isDue = true;
    setTimeout(look, 60);
  }

  var resizes = new ResizeObserver(function () {
    look();
  });

  window.__bbVisionContext = {
    press: function (id) {
      var found = find();
      var control = all(found && found.card, "button").find(
        function (candidate) {
          return ids.get(candidate) === id;
        },
      );
      if (control) window.__bbVisionToolbar.press(control);
      lookSoon();
    },
    close: function () {
      var found = find();
      if (!found || found.isPinned) return;
      document.body.dispatchEvent(
        new PointerEvent("pointerdown", {
          bubbles: true,
          button: 0,
          pointerType: "mouse",
        }),
      );
    },
  };

  var taken = CARD + ":not([" + STRANGE + "])";
  var kept = "var(" + ROOM + ", 312px)";
  var style = document.createElement("style");
  style.textContent =
    taken +
    " { opacity: 0 !important; } " +
    POPUP +
    ":has(" +
    taken +
    ") { opacity: 0 !important; pointer-events: none !important; } " +
    OVERLAY +
    " " +
    CARD +
    "[" +
    EMPTY +
    "] { display: none !important; } " +
    VIEWPORT +
    ":has(+ " +
    OVERLAY +
    " " +
    CARD +
    "[" +
    EMPTY +
    "]) > div { padding-inline-end: 0 !important; } " +
    VIEWPORT +
    ":has(+ " +
    OVERLAY +
    " " +
    CARD +
    ":not([" +
    EMPTY +
    "], [hidden])) > div { padding-inline-end: max(0px, min(" +
    kept +
    ", calc(" +
    kept +
    " * 2 + " +
    WIDEST_TEXT +
    "px - 100%))) !important; }";
  document.documentElement.appendChild(style);

  new MutationObserver(lookSoon).observe(document, {
    attributes: true,
    attributeFilter: [
      "aria-checked",
      "aria-expanded",
      "aria-label",
      "class",
      "data-state",
      "disabled",
      "hidden",
      "open",
      "style",
    ],
    characterData: true,
    childList: true,
    subtree: true,
  });
  window.addEventListener("resize", lookSoon);
  lookSoon();
}
