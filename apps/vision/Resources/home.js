function installHome() {
  if (window.__bbVisionHome) return;

  var SECTIONS = '[data-testid="plugin-homepage-sections"]';
  var PLUGIN = "[data-bb-plugin]";
  var DECISIONS = "decisions";
  var TAKEN = "data-bb-vision-home";

  var isWanted = false;
  var isDue = false;

  var ownerOf = function (section) {
    var root = section.querySelector(PLUGIN);
    return root && root.getAttribute("data-bb-plugin");
  };

  var isOurs = function (place) {
    var sections = Array.from(place.children);
    return (
      sections.length > 0 &&
      sections.every(function (section) {
        return ownerOf(section) === DECISIONS;
      })
    );
  };

  var look = function () {
    isDue = false;
    document.querySelectorAll(SECTIONS).forEach(function (place) {
      var isTaken = isWanted && isOurs(place);
      if (isTaken !== place.hasAttribute(TAKEN))
        place.toggleAttribute(TAKEN, isTaken);
    });
  };

  window.__bbVisionHome = {
    take: function (isTaken) {
      isWanted = isTaken;
      look();
    },
  };

  var style = document.createElement("style");
  style.textContent = "[" + TAKEN + "] { display: none !important; }";
  document.documentElement.appendChild(style);

  new MutationObserver(function () {
    if (isDue) return;
    isDue = true;
    setTimeout(look, 40);
  }).observe(document, { childList: true, subtree: true });
}
