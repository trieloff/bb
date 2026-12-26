function installAgentpage() {
  var MINIMUM = 80;
  var MAXIMUM = 2000;

  var post = function (message) {
    window.webkit.messageHandlers.bbAgentPage.postMessage(
      JSON.stringify(message),
    );
  };

  var frame = function () {
    return document.querySelector("iframe");
  };

  var theme = null;

  var dress = function () {
    var page = frame();
    if (page && page.contentWindow && theme)
      page.contentWindow.postMessage(theme, "*");
  };

  var isLink = function (url) {
    return typeof url === "string" && /^(https?|bb-file):\/\//i.test(url);
  };

  window.addEventListener("message", function (event) {
    var page = frame();
    var data = event.data;
    if (!page || event.source !== page.contentWindow) return;
    if (!data || data.jsonrpc !== "2.0" || !data.params) return;
    if (data.method === "ui/notifications/size-changed") {
      var height = Number(data.params.height);
      if (!(height > 0) || !isFinite(height)) return;
      post({
        type: "height",
        height: Math.min(MAXIMUM, Math.max(MINIMUM, Math.round(height))),
      });
      return;
    }
    if (data.method !== "ui/open-link" || !isLink(data.params.url)) return;
    if (!navigator.userActivation || !navigator.userActivation.isActive) return;
    post({ type: "link", url: data.params.url });
    page.contentWindow.postMessage(
      { jsonrpc: "2.0", id: data.id, result: {} },
      "*",
    );
  });

  window.__bbVisionAgentPage = {
    show: function (html, look) {
      theme = look;
      var page = document.createElement("iframe");
      page.setAttribute("sandbox", "allow-scripts allow-forms");
      page.addEventListener("load", dress);
      if (!look) page.style.background = "white";
      page.srcdoc = html;
      document.body.replaceChildren(page);
    },
    dress: function (look) {
      theme = look;
      dress();
    },
  };
}
