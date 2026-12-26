function installSide(seed) {
  if (window.__bbVisionSide) return;

  var KEY =
    "bb.thread.fixedPanelTabsState-" + encodeURIComponent(seed.thread) + "-1";
  var SHELF = '[data-testid="secondary-panel-shelf"]';
  var CHROME = '[data-testid="thread-secondary-panel-top-chrome"]';
  var FADE = SHELF + ' [class*="bg-gradient-to-"]';
  var OPEN = 'button[aria-label^="Show right panel"]';
  var NEW = "[data-panel-new-tab]";

  var post = function (message) {
    window.webkit.messageHandlers.bbSide.postMessage(JSON.stringify(message));
  };

  var kept = JSON.stringify({
    version: 1,
    secondary: { tabs: seed.tabs, activeTabId: seed.tab, isOpen: true },
    lastUsedAt: Date.now(),
  });
  var active = seed.tab;
  var hasTold = false;
  var getItem = Storage.prototype.getItem;
  var setItem = Storage.prototype.setItem;
  var removeItem = Storage.prototype.removeItem;
  Storage.prototype.getItem = function (key) {
    return key === KEY ? kept : getItem.call(this, key);
  };
  Storage.prototype.setItem = function (key, value) {
    if (key !== KEY) return setItem.call(this, key, value);
    kept = String(value);
    try {
      var next = JSON.parse(kept).secondary;
      if (next.activeTabId === active) return;
      active = next.activeTabId;
      var isThere =
        seed.tab === null ||
        next.tabs.some(function (tab) {
          return tab.id === seed.tab;
        });
      if (!isThere) post({ type: "gone" });
      else if (hasTold && !/^new-tab:/.test(active))
        post({ type: "tab", id: active });
    } catch (error) {}
  };
  Storage.prototype.removeItem = function (key) {
    if (key !== KEY) removeItem.call(this, key);
  };

  var root = document.documentElement;
  root.setAttribute("data-no-sidebar-swipe", "");
  root.setAttribute("data-no-secondary-panel-swipe", "");
  var style = document.createElement("style");
  style.textContent =
    CHROME +
    " { display: none !important; } " +
    SHELF +
    " { transition: none !important; animation: none !important;" +
    " box-shadow: none !important; } " +
    "#root { visibility: hidden !important; } " +
    [
      "html",
      "body",
      SHELF,
      SHELF + " .bg-sidebar",
      SHELF + " .bg-background",
    ].join() +
    " { background-color: transparent !important; } " +
    [FADE, FADE + "::before"].join() +
    " { background-image: none !important; } ";
  root.appendChild(style);

  var typedIn = function () {
    var at = document.activeElement;
    return at && at.matches("input, textarea, [contenteditable]") ? at : null;
  };
  ["touchend", "mouseup"].forEach(function (name) {
    window.addEventListener(
      name,
      function () {
        setTimeout(function () {
          if (typedIn() && !document.hasFocus()) post({ type: "keyboard" });
        });
      },
      true,
    );
  });

  var threadOf = function (path) {
    var match = /\/threads\/([^/?#]+)/.exec(path);
    return match && match[1];
  };
  ["pushState", "replaceState"].forEach(function (name) {
    var go = history[name];
    history[name] = function (state, title, address) {
      if (address !== undefined && address !== null) {
        var url = new URL(address, location.href);
        if (threadOf(url.pathname) !== seed.thread) {
          post({ type: "go", path: url.pathname + url.search + url.hash });
          return;
        }
      }
      return go.apply(history, arguments);
    };
  });

  var wantsNew = seed.tab === null;
  var look = function () {
    var shelf = document.querySelector(SHELF);
    if (!shelf) return;
    if (shelf.getAttribute("data-state") !== "full") {
      var open = document.querySelector(OPEN);
      if (open) open.click();
      return;
    }
    if (wantsNew) {
      var add = shelf.querySelector(NEW);
      if (!add) return;
      wantsNew = false;
      add.click();
    }
    if (!hasTold) {
      hasTold = true;
      post({ type: "ready" });
    }
  };
  var isDue = false;
  new MutationObserver(function () {
    if (isDue) return;
    isDue = true;
    setTimeout(function () {
      isDue = false;
      look();
    }, 60);
  }).observe(root, {
    subtree: true,
    childList: true,
    attributes: true,
    attributeFilter: ["data-state"],
  });

  window.__bbVisionSide = {
    tab: function () {
      return active;
    },
    refocus: function () {
      var at = typedIn();
      if (!at) return;
      at.blur();
      at.focus({ preventScroll: true });
    },
  };
}
