function installHome() {
  if (window.__bbVisionHome) return;

  var SECTIONS = '[data-testid="plugin-homepage-sections"]';
  var PLUGIN = "[data-bb-plugin]";
  var DECISIONS = "decisions";
  var TAKEN = "data-bb-vision-home";
  var NARROW = '[data-testid="root-compose-compact-scroll-viewport"]';
  var DOCKED = '[data-testid="root-compose-compact-composer"]';

  var isWanted = false;
  var isDue = false;
  var last = "null";
  var watched = [];

  var isShown = function (element) {
    return element.getClientRects().length > 0;
  };

  var ownerOf = function (section) {
    var root = section.querySelector(PLUGIN);
    return root && root.getAttribute("data-bb-plugin");
  };

  var find = function () {
    var places = Array.from(document.querySelectorAll(SECTIONS)).filter(
      isShown,
    );
    var place = places.length === 1 ? places[0] : null;
    var sections = place ? Array.from(place.children).filter(isShown) : [];
    var isOurs =
      sections.length > 0 &&
      sections.every(function (section) {
        return ownerOf(section) === DECISIONS;
      });
    return isOurs ? place : null;
  };

  var dockOf = function (place) {
    var view = place && place.closest(NARROW);
    var box = view && document.querySelector(DOCKED);
    return box ? { view: view, box: box } : null;
  };

  var follow = function (place, dock) {
    var parts = place
      ? Array.from(place.parentElement.children).concat(
          dock ? [dock.view, dock.box] : [],
        )
      : [];
    var isSame =
      parts.length === watched.length &&
      parts.every(function (part, index) {
        return part === watched[index];
      });
    if (isSame) return;
    resizes.disconnect();
    parts.forEach(function (part) {
      resizes.observe(part);
    });
    watched = parts;
  };

  var frameOf = function (place, dock) {
    var rect = place.getBoundingClientRect();
    var top = dock ? dock.view.getBoundingClientRect().top : rect.top;
    var bottom = dock
      ? dock.box.getBoundingClientRect().top
      : window.innerHeight;
    return {
      x: rect.left,
      y: top,
      width: rect.width,
      height: Math.max(0, bottom - top),
    };
  };

  var look = function () {
    isDue = false;
    var place = isWanted ? find() : null;
    document.querySelectorAll("[" + TAKEN + "]").forEach(function (other) {
      if (other !== place) other.removeAttribute(TAKEN);
    });
    if (place && !place.hasAttribute(TAKEN)) place.setAttribute(TAKEN, "");
    var dock = dockOf(place);
    follow(place, dock);
    var frame = place && frameOf(place, dock);
    var json = JSON.stringify(frame);
    if (json === last) return;
    last = json;
    window.webkit.messageHandlers.bbPage.postMessage(
      JSON.stringify({ type: "home", frame: frame }),
    );
  };

  function lookSoon() {
    if (isDue) return;
    isDue = true;
    setTimeout(look, 40);
  }

  var resizes = new ResizeObserver(look);

  window.__bbVisionHome = {
    take: function (isTaken) {
      isWanted = isTaken;
      last = "";
      look();
    },
  };

  var style = document.createElement("style");
  style.textContent =
    "[" +
    TAKEN +
    "] { height: 0 !important; overflow: hidden !important;" +
    " visibility: hidden !important; }";
  document.documentElement.appendChild(style);

  new MutationObserver(lookSoon).observe(document, {
    childList: true,
    subtree: true,
  });
  window.addEventListener("resize", lookSoon);
  document.addEventListener("scroll", lookSoon, {
    capture: true,
    passive: true,
  });
  lookSoon();
}
