function installPanel() {
  if (window.__bbVisionPanel) return;

  var VIEWS = '[role=toolbar][aria-label="Right panel views"]';
  var VIEW = { info: "Show thread info panel", changes: "Show diff panel" };
  var NEW = "[data-panel-new-tab]";
  var ITEM = "[data-panel-new-tab-item]";
  var PATIENCE = 4000;
  var LOADING_PATIENCE = 15000;
  var OWN_ACCORD = 600;
  var ROOM = 768;
  var ROOM_PATIENCE = 1500;
  var STEP = 50;

  var isShown = function (element) {
    return element.getClientRects().length > 0;
  };

  var shown = function (selector) {
    return Array.from(document.querySelectorAll(selector)).filter(isShown);
  };

  var wordsOf = function (element) {
    return (element.getAttribute("aria-label") || element.innerText || "")
      .replace(/ \([^)]*\)$/, "")
      .trim();
  };

  var named = function (selector, name) {
    return shown(selector).find(function (element) {
      return !element.disabled && wordsOf(element) === name;
    });
  };

  var until = function (find, patience) {
    var since = performance.now();
    return new Promise(function (resolve) {
      var look = function () {
        var found = find();
        if (found || performance.now() - since > (patience || PATIENCE))
          resolve(found || null);
        else setTimeout(look, STEP);
      };
      look();
    });
  };

  var isOpen = function () {
    return (window.__bbVisionToolbar.panel() || {}).isOpen;
  };

  var item = {
    terminal: function () {
      return shown("#file-search-result-start-terminal")[0];
    },
    "side-chat": function () {
      return named(ITEM, "Start side chat");
    },
  };

  var widened = function () {
    return until(function () {
      return window.innerWidth >= ROOM;
    }, ROOM_PATIENCE);
  };

  var openPanel = async function () {
    if (!isOpen()) window.__bbVisionToolbar.togglePanel();
    return until(function () {
      return shown(NEW + ", " + ITEM)[0];
    });
  };

  var openTab = async function () {
    if (shown(ITEM).length > 0) return true;
    var button = shown(NEW)[0];
    if (!button) return false;
    button.click();
    return (
      (await until(function () {
        return shown(ITEM)[0];
      })) !== null
    );
  };

  window.__bbVisionPanel = {
    show: async function (widens) {
      var isThere = await until(
        window.__bbVisionToolbar.panel,
        LOADING_PATIENCE,
      );
      if (!isThere) return false;
      if (widens) await widened();
      if (await until(isOpen, OWN_ACCORD)) return true;
      window.__bbVisionToolbar.togglePanel();
      return (await until(isOpen)) === true;
    },
    open: async function (name, widens) {
      if (widens && (await widened())) await until(isOpen, OWN_ACCORD);
      if ((await openPanel()) === null) return false;
      if (VIEW[name]) {
        var tab = await until(function () {
          return named(VIEWS + " button", VIEW[name]);
        });
        if (tab) tab.click();
        return tab !== null;
      }
      if (!(await openTab())) return false;
      if (name === "files") return true;
      var found = item[name] && (await until(item[name]));
      if (!found) return false;
      found.click();
      return true;
    },
  };
}
