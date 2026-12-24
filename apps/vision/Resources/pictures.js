function installPictures() {
  if (window.__bbVisionPictures) return;

  var KIND = /^image\/hei[cf]/i;
  var ENDING = /\.hei[cf]s?$/i;

  var isNeeded = function (value) {
    if (!(value instanceof File)) return false;
    return value.type ? KIND.test(value.type) : ENDING.test(value.name);
  };

  var read = function (file) {
    return new Promise(function (resolve, reject) {
      var reader = new FileReader();
      reader.onload = function () {
        resolve(reader.result.slice(reader.result.indexOf(",") + 1));
      };
      reader.onerror = reject;
      reader.readAsDataURL(file);
    });
  };

  var convert = function (file) {
    return read(file)
      .then(function (original) {
        return window.webkit.messageHandlers.bbPictures.postMessage(original);
      })
      .then(function (picture) {
        var bytes = Uint8Array.from(atob(picture.data), function (character) {
          return character.charCodeAt(0);
        });
        var name = file.name.replace(ENDING, "") + "." + picture.ending;
        return new File([bytes], name, {
          type: picture.type,
          lastModified: file.lastModified,
        });
      })
      .catch(function () {
        return file;
      });
  };

  var prepare = function (form) {
    var entries = Array.from(form.entries());
    return Promise.all(
      entries.map(function (entry) {
        return isNeeded(entry[1]) ? convert(entry[1]) : entry[1];
      }),
    ).then(function (values) {
      var prepared = new FormData();
      values.forEach(function (value, index) {
        prepared.append(entries[index][0], value);
      });
      return prepared;
    });
  };

  var renamed = function (address, before, after) {
    var url = new URL(address, location.href);
    Array.from(url.searchParams).forEach(function (entry) {
      if (entry[1] === before.name) url.searchParams.set(entry[0], after.name);
      if (entry[1] === before.type) url.searchParams.set(entry[0], after.type);
    });
    return url.href;
  };

  var send = window.fetch;
  window.fetch = function (address, options) {
    var body = options && options.body;
    if (isNeeded(body))
      return convert(body).then(function (picture) {
        return send.call(
          window,
          renamed(address, body, picture),
          Object.assign({}, options, { body: picture }),
        );
      });
    if (
      !(body instanceof FormData) ||
      !Array.from(body.values()).some(isNeeded)
    )
      return send.apply(window, arguments);
    return prepare(body).then(function (prepared) {
      return send.call(
        window,
        address,
        Object.assign({}, options, { body: prepared }),
      );
    });
  };

  window.__bbVisionPictures = true;
}
