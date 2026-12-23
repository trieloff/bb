function installPage() {
  if (window.__bbVisionPage) return;
  window.__bbVisionPage = true;

  var post = function (message) {
    window.webkit.messageHandlers.bbPage.postMessage(JSON.stringify(message));
  };

  var root = document.documentElement;
  root.setAttribute("data-no-sidebar-swipe", "");

  window.addEventListener(
    "click",
    function (event) {
      if (!event.target.closest('[data-sidebar="trigger"]')) return;
      if ((window.__bbVisionPlaces || {}).isToggling) return;
      event.preventDefault();
      event.stopImmediatePropagation();
      post({ type: "sidebar" });
    },
    true,
  );

  var theme = null;
  var readTheme = function () {
    var chosen = null;
    try {
      chosen = JSON.parse(localStorage.getItem("bb.theme"));
    } catch {
      chosen = localStorage.getItem("bb.theme");
    }
    var next = chosen === "dark" || chosen === "light" ? chosen : "system";
    if (next === theme) return;
    theme = next;
    post({ type: "theme", theme: next });
  };
  new MutationObserver(readTheme).observe(root, {
    attributes: true,
    attributeFilter: ["class"],
  });
  readTheme();
}
