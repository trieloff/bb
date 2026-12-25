function installSignals() {
  if (window.__bbVisionSignals) return;

  var isSignals = function (address) {
    return new URL(address, location.href).pathname === "/ws";
  };

  var socket = null;
  window.WebSocket = new Proxy(window.WebSocket, {
    construct: function (Socket, values, target) {
      var made = Reflect.construct(Socket, values, target);
      if (isSignals(made.url)) socket = made;
      return made;
    },
  });

  window.__bbVisionSignals = {
    openFile: async function (projectId, threadId, path) {
      if (!socket || socket.readyState !== 1) return false;
      var signal = {
        type: "thread-open",
        projectId: projectId,
        threadId: threadId,
        split: "replace",
        file: { source: "workspace", path: path, lineNumber: null },
      };
      socket.dispatchEvent(
        new MessageEvent("message", { data: JSON.stringify(signal) }),
      );
      return window.__bbVisionPanel.show();
    },
  };
}
