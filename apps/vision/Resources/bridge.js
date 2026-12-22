function installBridge(handshake) {
  try {
    var root = (window.bb = window.bb || {});
    if (root.native && root.native.__installed) {
      root.native.__apply(handshake);
      return;
    }
    var listeners = [];
    var pending = {};
    var nextId = 0;

    var send = function (message) {
      window.webkit.messageHandlers.bbShell.postMessage(
        JSON.stringify(message),
      );
    };

    var native = {
      __installed: true,
      __apply: function (next) {
        Object.keys(next).forEach(function (key) {
          native[key] = next[key];
        });
      },
      __receive: function (event) {
        if (event.type === "response") {
          var entry = pending[event.id];
          if (!entry) return;
          delete pending[event.id];
          clearTimeout(entry.timer);
          if (event.response.ok) entry.resolve(event.response.result);
          else
            entry.reject(
              new Error(event.response.error || "native request failed"),
            );
          return;
        }
        if (event.type === "safe-area") native.safeArea = event.safeArea;
        if (event.type === "servers") native.servers = event.servers;
        listeners.slice().forEach(function (listener) {
          try {
            listener(event);
          } catch (error) {}
        });
      },
      post: function (message) {
        try {
          send(message);
        } catch (error) {}
      },
      request: function (kind, payload) {
        return new Promise(function (resolve, reject) {
          var id = "r" + String(nextId++) + "-" + String(Date.now());
          var timer =
            kind === "voice-recording"
              ? null
              : setTimeout(function () {
                  delete pending[id];
                  reject(new Error("native request timed out"));
                }, 10000);
          pending[id] = { resolve: resolve, reject: reject, timer: timer };
          try {
            send({
              type: "request",
              id: id,
              request: { kind: kind, payload: payload },
            });
          } catch (error) {
            delete pending[id];
            clearTimeout(timer);
            reject(new Error("native bridge unavailable"));
          }
        });
      },
      subscribe: function (listener) {
        listeners.push(listener);
        return function () {
          var index = listeners.indexOf(listener);
          if (index >= 0) listeners.splice(index, 1);
        };
      },
    };
    native.__apply(handshake);
    root.native = native;
  } catch (error) {}
}
