function installToolbar() {
  var native = window.bb && window.bb.native;
  if (!native || window.__bbVisionToolbar) return;

  var ROW = '[data-testid="app-page-header-content-row"]';
  var HEADER = "header:has(" + ROW + ")";
  var LIST = '[data-sidebar="trigger"]';
  var MENU = 'button[aria-label="Thread actions"]';
  var CONTROL = "button, a[href]";
  var CONTEXT = '[aria-label="Thread context before sending"]';
  var CARD = '[role=group][aria-label="Open decisions"]';
  var PLUGIN = '[data-bb-plugin="decisions"]';
  var DETAILS = "[data-scroll-overlay] [data-thread-context-card]";
  var DETAILS_BUTTON =
    ':is([aria-label="Thread context"], [aria-label="Pin thread context"],' +
    ' [aria-label="Unpin thread context"])';
  var CRUMBS = 'nav[aria-label="Breadcrumb"]';
  var TAKEN = "data-bb-vision-bar";
  var PATIENCE = 3000;
  var LEVEL_INTERVAL = 80;
  var HEADER_PATIENCE = 400;

  var post = function (message) {
    window.webkit.messageHandlers.bbPage.postMessage(JSON.stringify(message));
  };
  var panelButton = function (verb) {
    var label = 'button[aria-label="' + verb + " right panel";
    return label + '"], ' + label.replace("=", "^=") + ' ("]';
  };
  var PANEL = panelButton("Show") + ", " + panelButton("Hide");

  var offered = new Map();
  var levels = new Map();
  var ids = new WeakMap();
  var nextId = 0;
  var last = { items: "[]", header: "null" };
  var isDue = false;
  var isReporting = false;
  var missing = null;
  var lastCard = "";

  var idOf = function (element) {
    if (!ids.has(element)) ids.set(element, "h" + String(nextId++));
    return ids.get(element);
  };

  var report = function (type, value) {
    var json = JSON.stringify(value);
    if (json === last[type]) return;
    last[type] = json;
    var message = { type: type };
    message[type] = value;
    post(message);
  };

  var text = function (value) {
    return typeof value === "string" ? value.trim().slice(0, 200) : "";
  };

  var describe = function (id, item) {
    return {
      id: id,
      title: text(item.title),
      icon: text(item.icon) || null,
      symbol: text(item.symbol) || null,
      isOn: item.isOn === true,
      isDisabled: item.isDisabled === true,
      isDestructive: item.isDestructive === true,
      hasLabel: item.hasLabel === true,
    };
  };

  var reportItems = function () {
    isReporting = false;
    var items = [];
    offered.forEach(function (item, id) {
      var described = describe(id, item);
      described.menu = (Array.isArray(item.menu) ? item.menu : [])
        .filter(function (choice) {
          return text(choice.id) && text(choice.title);
        })
        .map(function (choice) {
          return describe(choice.id, choice);
        });
      items.push(described);
    });
    report("items", items);
  };

  var reportSoon = function () {
    if (isReporting) return;
    isReporting = true;
    queueMicrotask(reportItems);
  };

  native.toolbar = {
    set: function (id, item) {
      if (!text(id) || !item || !text(item.title))
        throw new TypeError("A toolbar item needs an id and a title.");
      offered.set(id, item);
      reportSoon();
      return function () {
        if (offered.get(id) !== item) return;
        offered.delete(id);
        levels.delete(id);
        reportSoon();
      };
    },
    setLevel: function (id, value) {
      var now = performance.now();
      var before = levels.get(id) || { at: -LEVEL_INTERVAL, value: 0 };
      var level = Math.round(Math.min(1, Math.max(0, Number(value) || 0)) * 10);
      if (level === before.value || !offered.has(id)) return;
      if (now - before.at < LEVEL_INTERVAL) return;
      levels.set(id, { at: now, value: level });
      post({ type: "level", id: id, level: level / 10 });
    },
  };

  var isShown = function (element) {
    return element.getClientRects().length > 0;
  };

  var labelOf = function (control) {
    return text(control.getAttribute("aria-label") || control.innerText);
  };

  var hasLooseContent = function (actions) {
    var walker = document.createTreeWalker(
      actions,
      NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT,
    );
    while (walker.nextNode()) {
      var node = walker.currentNode;
      var isText = node.nodeType === Node.TEXT_NODE;
      var element = isText ? node.parentElement : node;
      if (isText ? !node.data.trim() : !element.matches("svg, img, canvas"))
        continue;
      if (!element.closest(CONTROL) && isShown(element)) return true;
    }
    return false;
  };

  var readControl = function (control) {
    var icon = control.querySelector("[data-icon]");
    var hasLabel = text(control.innerText) !== "";
    return describe(idOf(control), {
      title: labelOf(control).replace(/ \([^)]*\)$/, ""),
      icon: icon ? icon.getAttribute("data-icon") : "",
      isDisabled: control.disabled === true,
      hasLabel: hasLabel,
    });
  };

  var readPanel = function () {
    var buttons = Array.from(document.querySelectorAll(PANEL));
    if (!buttons.length) return null;
    return {
      isOpen: buttons.some(function (button) {
        return (
          button.getAttribute("aria-expanded") === "true" ||
          (button.getAttribute("aria-label").indexOf("Hide") === 0 &&
            !button.closest("[inert]"))
        );
      }),
    };
  };

  var readHeader = function () {
    var rows = Array.from(document.querySelectorAll(ROW)).filter(isShown);
    var row = rows[0];
    var header = {
      title: "",
      isSimple: true,
      hasMenu: false,
      items: [],
      panel: readPanel(),
    };
    if (!row)
      return document.querySelector(LIST) || header.panel ? header : null;
    if (rows.length > 1) return Object.assign(header, { isSimple: false });
    var center = row.children[0];
    var actions = row.children[1];
    var menu = center.querySelector(MENU);
    var isSettings = /^\/settings(\/|$)/.test(location.pathname);
    var others = Array.from(center.querySelectorAll(CONTROL)).filter(
      function (control) {
        if (isSettings && control.closest(CRUMBS)) return false;
        return control !== menu && isShown(control);
      },
    );
    var crumb = center.querySelector(CRUMBS + ' [aria-current="page"]');
    var titled = (crumb || center).cloneNode(true);
    titled
      .querySelectorAll("button, [aria-hidden=true]")
      .forEach(function (part) {
        part.remove();
      });
    header.title = titled.textContent.replace(/\s+/g, " ").trim();
    header.hasMenu = menu !== null;
    header.isSimple = !others.length && !(actions && hasLooseContent(actions));
    header.items = Array.from(actions ? actions.querySelectorAll(CONTROL) : [])
      .filter(function (control) {
        return (
          isShown(control) &&
          !control.matches(PANEL + ", " + DETAILS_BUTTON) &&
          labelOf(control)
        );
      })
      .map(readControl);
    return header;
  };

  var lookAtCard = function () {
    var parts = document.querySelectorAll(CONTEXT + " " + PLUGIN);
    var card = Array.from(parts, function (part) {
      return part.textContent;
    }).join(" ");
    if (card === lastCard) return;
    lastCard = card;
    post({ type: "card" });
  };

  var look = function () {
    isDue = false;
    lookAtCard();
    var header = readHeader();
    if (header) {
      clearTimeout(missing);
      missing = null;
      report("header", header);
    } else if (missing === null) {
      missing = setTimeout(function () {
        report("header", readHeader());
      }, HEADER_PATIENCE);
    }
  };

  var lookSoon = function () {
    if (isDue) return;
    isDue = true;
    setTimeout(look, 100);
  };

  var find = function (id) {
    return Array.from(
      document.querySelectorAll(ROW + " :is(" + CONTROL + ")"),
    ).find(function (control) {
      return ids.get(control) === id;
    });
  };

  var press = function (control) {
    var rect = control.getBoundingClientRect();
    var at = {
      bubbles: true,
      cancelable: true,
      button: 0,
      clientX: rect.left + rect.width / 2,
      clientY: rect.top + rect.height / 2,
    };
    var pointer = Object.assign({ pointerType: "mouse", isPrimary: true }, at);
    control.dispatchEvent(new PointerEvent("pointerdown", pointer));
    control.dispatchEvent(new MouseEvent("mousedown", at));
    control.dispatchEvent(new PointerEvent("pointerup", pointer));
    control.dispatchEvent(new MouseEvent("mouseup", at));
    control.click();
    return true;
  };

  var at = function (selector) {
    var control = document.querySelector(selector);
    return control ? press(control) : false;
  };

  window.__bbVisionToolbar = {
    press: press,
    run: function (id, choice) {
      var item = offered.get(id);
      if (item && typeof item.onSelect === "function")
        item.onSelect(choice || null);
    },
    pressHeader: function (id) {
      var control = find(id);
      return control ? press(control) : false;
    },
    openMenu: function (threadID) {
      var since = performance.now();
      var open = function () {
        var isThere = location.pathname.split("/").indexOf(threadID) >= 0;
        if (isThere && at(ROW + " " + MENU)) return;
        if (performance.now() - since < PATIENCE) setTimeout(open, 30);
      };
      open();
    },
    panel: readPanel,
    togglePanel: function () {
      var isOpen = (readPanel() || {}).isOpen;
      var buttons = Array.from(document.querySelectorAll(PANEL));
      var button =
        buttons.find(function (candidate) {
          return candidate.hasAttribute("aria-expanded");
        }) ||
        buttons.find(function (candidate) {
          var verb = isOpen ? "Hide" : "Show";
          return candidate.getAttribute("aria-label").indexOf(verb) === 0;
        });
      if (!button) return false;
      button.click();
      return true;
    },
    scrollToTop: function () {
      return at('header > button[aria-label="Scroll to top"]');
    },
    take: function (parts) {
      document.documentElement.setAttribute(TAKEN, parts.join(" "));
    },
  };

  var taken = function (part, selectors) {
    return selectors
      .split(", ")
      .map(function (selector) {
        return "html[" + TAKEN + '~="' + part + '"] ' + selector;
      })
      .join(", ");
  };
  var HIDE = " { visibility: hidden !important; } ";
  var GONE = " { display: none !important; } ";
  var IDLE = HEADER + ":not(:has(input, textarea, [contenteditable=true]))";
  var style = document.createElement("style");
  style.textContent =
    DETAILS +
    GONE +
    "[data-page-scroll-viewport]:has(+ " +
    DETAILS +
    ") > div { padding-inline-end: 0 !important; } " +
    taken("list", LIST) +
    HIDE +
    taken("list", ":has(> " + LIST + ":only-child)") +
    " { pointer-events: none !important; } " +
    taken("card", CONTEXT + " " + CARD) +
    GONE +
    taken("card", CONTEXT + " " + PLUGIN) +
    GONE +
    taken(
      "card",
      CONTEXT + ":has(" + CARD + "):not(:has([role=group]:not(" + CARD + ")))",
    ) +
    GONE +
    taken("panel", PANEL) +
    HIDE +
    taken("menu", ROW + " " + MENU) +
    HIDE +
    taken("list", ROW) +
    " { padding-left: 0 !important; } " +
    taken("header", IDLE + " *") +
    HIDE +
    taken("header", IDLE) +
    " { height: 0 !important; min-height: 0 !important;" +
    " border: 0 !important; visibility: hidden !important; }";
  document.documentElement.appendChild(style);

  new MutationObserver(lookSoon).observe(document, {
    attributes: true,
    attributeFilter: [
      "aria-label",
      "aria-expanded",
      "disabled",
      "hidden",
      "inert",
    ],
    characterData: true,
    childList: true,
    subtree: true,
  });
  window.addEventListener("resize", lookSoon);
  lookSoon();
}
