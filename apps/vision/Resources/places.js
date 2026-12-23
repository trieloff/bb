function installPlaces() {
  if (window.__bbVisionPlaces) return;

  var PANELS = /^bb\.plugin-nav-panels\..*\.all$/;
  var PREFERENCES = "/api/v1/preferences/ui";
  var TRIGGER = '[data-sidebar="trigger"]';
  var SIDEBAR =
    '[data-variant="sidebar"][data-side="left"]:not([role="dialog"])';
  var RAIL = '[data-testid="sidebar-navigation-rail"]';
  var PLUGINS = {
    id: "__bb__/extensions",
    title: "Plugins",
    icon: "Plug02",
    path: "/plugins",
  };

  var post = function (message) {
    window.webkit.messageHandlers.bbPage.postMessage(JSON.stringify(message));
  };

  var stored = null;
  var panels = [];
  var order = [];
  var shown = null;
  var last = "";
  var hasSections = null;
  var wasArrangedFor = null;
  var isDue = false;

  var isSettings = function () {
    return /^\/settings(\/|$)/.test(location.pathname);
  };

  var placeOf = function (panel) {
    var isLibrary = panel.pluginId === "bb--skills" && panel.path === "library";
    var isOwn = isLibrary || panel.pluginId === "automations";
    var id = isLibrary ? "skills" : isOwn ? "automations" : panel.id;
    return {
      id: (isOwn ? "__bb__" : panel.pluginId) + "/" + id,
      title: panel.title,
      icon: panel.icon,
      path: isLibrary
        ? "/skills"
        : "/plugins/" + encodeURIComponent(panel.pluginId) + "/" + panel.path,
    };
  };

  var report = function () {
    var placed = function (place) {
      var index = order.indexOf(place.id);
      return index < 0 ? order.length : index;
    };
    var places = [PLUGINS]
      .concat(panels.map(placeOf))
      .map(function (place) {
        var isNew = order.indexOf(place.id) < 0;
        return Object.assign({}, place, {
          isShown: !shown || isNew || shown.indexOf(place.id) >= 0,
        });
      })
      .sort(function (a, b) {
        return placed(a) - placed(b);
      });
    var json = JSON.stringify(places);
    if (json === last) return;
    last = json;
    post({ type: "places", places: places });
  };

  var readPreferences = function () {
    fetch(PREFERENCES)
      .then(function (response) {
        return response.json();
      })
      .then(function (answer) {
        var value = function (key) {
          var entry = (answer.preferences || {})[key];
          return entry && Array.isArray(entry.value) ? entry.value : null;
        };
        order = value("sidebar.pluginPanelOrder") || [];
        shown = value("sidebar.visiblePluginPanels");
        report();
      })
      .catch(function () {});
  };

  var readPanels = function () {
    var key = Object.keys(localStorage).find(function (name) {
      return PANELS.test(name);
    });
    var next = key ? localStorage.getItem(key) : "[]";
    if (next === stored) return;
    stored = next;
    try {
      panels = JSON.parse(next).filter(function (panel) {
        return (
          panel.pluginId &&
          panel.path &&
          panel.title &&
          !panel.hideFromNavigation
        );
      });
    } catch {
      panels = [];
    }
    report();
    readPreferences();
  };

  var toggle = function () {
    var trigger = document.querySelector(TRIGGER);
    if (!trigger) return false;
    window.__bbVisionPlaces.isToggling = true;
    trigger.click();
    window.__bbVisionPlaces.isToggling = false;
    return true;
  };

  var arrange = function () {
    var isNeeded = isSettings();
    if (isNeeded !== hasSections) {
      hasSections = isNeeded;
      post({ type: "sections", isOffered: isNeeded });
    }
    var sidebar = document.querySelector(SIDEBAR);
    if (!sidebar || wasArrangedFor === isNeeded) return;
    var isOpen = sidebar.getAttribute("data-state") === "expanded";
    if (isOpen === isNeeded || toggle()) wasArrangedFor = isNeeded;
  };

  var look = function () {
    isDue = false;
    readPanels();
    arrange();
  };

  var lookSoon = function () {
    if (isDue) return;
    isDue = true;
    setTimeout(look, 150);
  };

  window.__bbVisionPlaces = { isToggling: false, toggleSections: toggle };

  var style = document.createElement("style");
  style.textContent =
    '[data-collapsible="rail"] > :is([data-sidebar="gap"], [data-sidebar="panel"]), ' +
    RAIL +
    ", " +
    RAIL +
    ' ~ div:has(> button[aria-label^="Settings"])' +
    " { display: none !important; } " +
    RAIL +
    ' ~ [data-sidebar="collapsible-body"], ' +
    RAIL +
    ' ~ [data-sidebar="collapsible-body"] > * { width: 100% !important; }';
  document.documentElement.appendChild(style);

  new MutationObserver(lookSoon).observe(document, {
    childList: true,
    subtree: true,
  });
  lookSoon();
}
