function installHome() {
  if (window.__bbVisionHome) return;

  var SECTIONS = '[data-testid="plugin-homepage-sections"]';
  var PLUGIN = "[data-bb-plugin]";
  var DECISIONS = "decisions";
  var TAKEN = "data-bb-vision-home";

  var isWanted = false;
  var isDue = false;
  var last = "null";
  var watched = null;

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

  var follow = function (place) {
    var parent = place && place.parentElement;
    if (parent === watched) return;
    if (watched) resizes.disconnect();
    if (parent)
      Array.from(parent.children).forEach(function (part) {
        resizes.observe(part);
      });
    watched = parent;
  };

  var look = function () {
    isDue = false;
    var place = isWanted ? find() : null;
    document.querySelectorAll("[" + TAKEN + "]").forEach(function (other) {
      if (other !== place) other.removeAttribute(TAKEN);
    });
    if (place && !place.hasAttribute(TAKEN)) place.setAttribute(TAKEN, "");
    follow(place);
    var rect = place && place.getBoundingClientRect();
    var frame = rect && {
      x: rect.left,
      y: rect.top,
      width: rect.width,
      height: Math.max(0, window.innerHeight - rect.top),
    };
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
