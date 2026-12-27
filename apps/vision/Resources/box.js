function installBox() {
  if (window.__bbVisionBox) return;

  var PRIMARY = '[data-app-composer-role="primary"]';
  var FORM = PRIMARY + " [data-promptbox]";
  var SLOT = "[data-follow-up-composer]";
  var FOOTER = "[data-follow-up-composer-footer], [data-new-thread-footer]";
  var ROW = "[data-promptbox-action-row]";
  var ACTIONS = ROW + " [data-promptbox-standard-actions] button";
  var EXPANDED = "[data-promptbox-expanded-only]";
  var POPUP = "[data-promptbox-typeahead-menu][role=dialog]";
  var SUBMIT = "[data-promptbox-submit-action]";
  var OPTIONS = 'button[aria-label="Send options"]';
  var PROJECT = PRIMARY + " [data-promptbox-project-control]";
  var PLUS = 'button[aria-label="Prompt actions"]';
  var MODEL = '[aria-label^="Provider, model and reasoning"]';
  var DICTATES =
    'button[aria-label="Start voice input"],' +
    ' button[aria-description*="voice preferences"]';
  var COMPACTS = '[data-icon="CircleArrowShrink"]';
  var PICKER = "[data-promptbox-hide-compact], [data-provider-logo]";
  var ASKS = ["approval", "plan-review", "user-question", "plugin-request"]
    .map(function (ask) {
      return '[data-testid="' + ask + '-banner"]';
    })
    .join(", ");
  var QUEUE = 'section[aria-label="Queued messages"]';
  var WORK =
    ":is(div:has(> [data-prompt-stack-peek]), section:is(" +
    [
      "To-do list",
      "Child threads",
      "Workflow",
      "Background agents",
      "Background commands",
      "Background scripts",
      "Background activity",
    ]
      .map(function (label) {
        return '[aria-label="' + label + '"]';
      })
      .join(", ") +
    "))";
  var ALONE = "[data-promptbox-shell]:not([data-app-composer])";
  var POPPER = "[data-radix-popper-content-wrapper]";
  var DIALOG = "body > [role=dialog], body > [role=alertdialog]";
  var OPEN = '[aria-haspopup][aria-expanded="true"]';
  var TAKEN = "data-bb-vision-box";
  var BEGINS = "data-bb-vision-begins";
  var NATIVE = "data-bb-vision-native";
  var LEFT = "data-bb-vision-left";
  var NOTICE = "data-bb-vision-notice";
  var DRAFTS = "bb.promptbox.contents-";
  var REMEMBERED = 10;
  var CATCHING_UP = 3000;
  var UNFOLDING = 1000;
  var SETTLING = 300;
  var PATIENCE = 1500;

  var root = document.documentElement;
  var ids = new WeakMap();
  var metAt = new WeakMap();
  var nextId = 0;
  var pictures = new Map();
  var given = new Map();
  var last = "";
  var isDue = false;
  var isAsking = false;
  var unfoldedAt = -UNFOLDING;

  var post = function (message) {
    window.webkit.messageHandlers.bbPage.postMessage(JSON.stringify(message));
  };

  var idOf = function (element) {
    if (!ids.has(element)) ids.set(element, "b" + String(nextId++));
    return ids.get(element);
  };

  var all = function (start, selector) {
    return start ? Array.from(start.querySelectorAll(selector)) : [];
  };

  var isShown = function (element) {
    return element.getClientRects().length > 0;
  };

  var isSeen = function (element) {
    if (!isShown(element) || element.closest("[inert]")) return false;
    var style = getComputedStyle(element);
    return style.opacity !== "0" && style.visibility === "visible";
  };

  var mark = function (element, name, isMarked) {
    if (element.hasAttribute(name) !== isMarked)
      element.toggleAttribute(name, isMarked);
  };

  var wait = function (milliseconds) {
    return new Promise(function (resolve) {
      setTimeout(resolve, milliseconds);
    });
  };

  var until = async function (find) {
    var since = performance.now();
    for (;;) {
      var found = find();
      if (found || performance.now() - since > PATIENCE) return found || null;
      await wait(30);
    }
  };

  var findShell = function () {
    var shells = all(document, PRIMARY).filter(isShown);
    return shells.length === 1 ? shells[0] : null;
  };

  var formOf = function (shell) {
    return shell && shell.querySelector("[data-promptbox]");
  };

  var rectOf = function (element) {
    var rect = element.getBoundingClientRect();
    return {
      x: rect.left,
      y: rect.top,
      width: rect.width,
      height: rect.height,
    };
  };

  var around = function (elements) {
    var rects = elements.map(rectOf).filter(function (rect) {
      return rect.width > 0 && rect.height > 0;
    });
    if (!rects.length) return null;
    var edge = function (pick, read) {
      return pick.apply(null, rects.map(read));
    };
    var x = edge(Math.min, function (rect) {
      return rect.x;
    });
    var y = edge(Math.min, function (rect) {
      return rect.y;
    });
    return {
      x: x,
      y: y,
      width:
        edge(Math.max, function (rect) {
          return rect.x + rect.width;
        }) - x,
      height:
        edge(Math.max, function (rect) {
          return rect.y + rect.height;
        }) - y,
    };
  };

  var remember = function (key, picture) {
    if (pictures.size > 100) pictures.clear();
    pictures.set(key, picture);
    lookSoon();
  };

  var pictureOf = function (svg) {
    var isTemplate = !/(fill|stroke)="(?!none|currentColor)[^"]+"/.test(
      svg.outerHTML,
    );
    var copy = svg.cloneNode(true);
    copy.setAttribute("xmlns", "http://www.w3.org/2000/svg");
    copy.setAttribute("width", "60");
    copy.setAttribute("height", "60");
    copy.setAttribute(
      "color",
      isTemplate ? "black" : getComputedStyle(svg).color,
    );
    var key = new XMLSerializer().serializeToString(copy);
    if (!pictures.has(key)) {
      pictures.set(key, null);
      var image = new Image();
      image.onload = function () {
        try {
          var canvas = document.createElement("canvas");
          canvas.width = canvas.height = 60;
          canvas.getContext("2d").drawImage(image, 0, 0, 60, 60);
          remember(key, {
            data: canvas.toDataURL("image/png"),
            isTemplate: isTemplate,
          });
        } catch {
          remember(key, null);
        }
      };
      image.src = "data:image/svg+xml," + encodeURIComponent(key);
    }
    return pictures.get(key);
  };

  var titleOf = function (button) {
    return (
      (button.getAttribute("aria-label") || "").trim() ||
      button.textContent.replace(/\s+/g, " ").trim().slice(0, 80)
    );
  };

  var buttonsOf = function (form) {
    return all(form, ACTIONS).filter(function (button) {
      return (
        isShown(button) &&
        !button.matches(
          [PLUS, MODEL, SUBMIT, OPTIONS, DICTATES, PROJECT].join(),
        ) &&
        !button.querySelector([COMPACTS, PICKER].join()) &&
        titleOf(button) !== ""
      );
    });
  };

  var describe = function (button) {
    var svg = all(button, "svg").find(function (candidate) {
      return !candidate.closest('[data-icon^="Chevron"]');
    });
    var named = svg && svg.closest("[data-icon]");
    return {
      id: idOf(button),
      title: titleOf(button),
      icon: named ? named.getAttribute("data-icon") : null,
      picture: svg ? pictureOf(svg) : null,
      isOn: button.getAttribute("aria-pressed") === "true",
      isDisabled: button.disabled === true,
    };
  };

  var partsOf = function (element) {
    return Array.from(element ? element.children : []).flatMap(function (part) {
      return getComputedStyle(part).display === "contents"
        ? partsOf(part)
        : [part];
    });
  };

  var asksOf = function (shell) {
    return all(shell, ASKS).filter(isShown);
  };

  var hasSettled = function (part) {
    if (!metAt.has(part)) metAt.set(part, performance.now());
    var rest = SETTLING - (performance.now() - metAt.get(part));
    if (rest > 0) setTimeout(lookSoon, rest);
    return rest <= 0;
  };

  var leftOf = function (shell) {
    if (!shell || !root.hasAttribute(TAKEN)) return [];
    var ours = [SLOT, "[data-promptbox]", FOOTER, QUEUE, WORK, ASKS].join();
    var strange = partsOf(shell.firstElementChild).filter(function (part) {
      return (
        !part.hasAttribute(NOTICE) &&
        !part.matches(ours) &&
        !part.querySelector(ours + ", [" + NOTICE + "]") &&
        isShown(part) &&
        hasSettled(part)
      );
    });
    return strange
      .concat(isAsking ? asksOf(shell) : [])
      .concat(all(shell, POPUP))
      .filter(isShown);
  };

  var layers = function () {
    return all(document, POPPER)
      .filter(function (popper) {
        return !popper.querySelector("[role=tooltip]");
      })
      .concat(all(document, DIALOG))
      .filter(isSeen)
      .map(rectOf);
  };

  var unfold = function (form) {
    var expanded = form && form.querySelector(ROW + " " + EXPANDED);
    if (!expanded || isShown(expanded) || !root.hasAttribute(TAKEN)) return;
    if (document.querySelector(PRIMARY + " " + OPEN)) return;
    var now = performance.now();
    if (now - unfoldedAt < UNFOLDING) return;
    unfoldedAt = now;
    form.dispatchEvent(new FocusEvent("focusin", { bubbles: true }));
  };

  var look = function () {
    isDue = false;
    var shell = findShell();
    var form = formOf(shell);
    var isTaken = root.hasAttribute(TAKEN);
    unfold(form);
    all(document, "[" + NATIVE + "]").forEach(function (other) {
      if (other !== form || !isTaken) mark(other, NATIVE, false);
    });
    if (form && isTaken) mark(form, NATIVE, true);
    var left = leftOf(shell);
    all(document, "[" + LEFT + "]").forEach(function (other) {
      if (!left.includes(other)) mark(other, LEFT, false);
    });
    left.forEach(function (part) {
      mark(part, LEFT, true);
    });
    var state = {
      path: location.pathname,
      hasMenu: !!form && form.querySelector(PLUS) !== null,
      buttons: buttonsOf(form).map(describe),
      left: around(left),
      isAsking: isAsking && asksOf(shell).length > 0,
      layers: layers(),
    };
    var json = JSON.stringify(state);
    if (json === last) return;
    last = json;
    post({ type: "box", box: state });
  };

  function lookSoon() {
    if (isDue) return;
    isDue = true;
    setTimeout(look, 60);
  }

  var write = Storage.prototype.setItem;
  var drop = Storage.prototype.removeItem;

  var gist = function (draft) {
    if (!draft) return "";
    try {
      var values = JSON.parse(draft);
      var files = (values.attachments || []).map(function (file) {
        return file.path;
      });
      return JSON.stringify([values.text || "", files]);
    } catch {
      return draft;
    }
  };

  var setDraft = function (key, draft) {
    if (draft === null) drop.call(localStorage, key);
    else write.call(localStorage, key, draft);
    window.dispatchEvent(
      new StorageEvent("storage", {
        key: key,
        newValue: draft,
        storageArea: localStorage,
      }),
    );
  };

  var hearDraft = function (key, draft) {
    if (String(key).indexOf(DRAFTS) !== 0) return;
    var known = given.get(key) || [];
    var place = known.findIndex(function (entry) {
      return gist(entry.draft) === gist(draft);
    });
    if (place === 0) return;
    if (place > 0 && performance.now() - known[0].time < CATCHING_UP) {
      setTimeout(function () {
        setDraft(key, given.get(key)[0].draft);
      });
      return;
    }
    given.delete(key);
    post({ type: "draft", key: key, draft: draft });
  };

  Storage.prototype.setItem = function (key, value) {
    write.apply(this, arguments);
    if (this === window.localStorage) hearDraft(key, String(value));
  };
  Storage.prototype.removeItem = function (key) {
    drop.apply(this, arguments);
    if (this === window.localStorage) hearDraft(key, null);
  };
  window.addEventListener("storage", function (event) {
    if (event.isTrusted && event.key) hearDraft(event.key, event.newValue);
  });

  var pressable = function (name) {
    if (name === "project") return document.querySelector(PROJECT);
    var form = formOf(findShell());
    if (!form) return null;
    if (name === "plus") return form.querySelector(PLUS);
    var options = form.querySelector(OPTIONS);
    if (options) return options;
    var submit = form.querySelector(SUBMIT);
    return submit && submit.type === "submit" && !submit.disabled
      ? submit
      : null;
  };

  var open = function (name, control) {
    if (name !== "send" || control.matches(OPTIONS)) {
      window.__bbVisionToolbar.press(control);
      return;
    }
    control.dispatchEvent(
      new MouseEvent("contextmenu", { bubbles: true, cancelable: true }),
    );
  };

  var opening = async function (name) {
    var control = await until(function () {
      return pressable(name);
    });
    return control
      ? function () {
          open(name, control);
        }
      : null;
  };

  window.__bbVisionBox = {
    work: WORK,
    take: function (isTaken, showsAsks, begins) {
      isAsking = showsAsks;
      mark(root, TAKEN, isTaken);
      mark(root, BEGINS, begins);
      look();
    },
    draft: function (key) {
      return localStorage.getItem(key);
    },
    setDraft: function (key, draft) {
      var entries = given.get(key) || [];
      entries.unshift({ draft: draft, time: performance.now() });
      given.set(key, entries.slice(0, REMEMBERED));
      setDraft(key, draft);
      return true;
    },
    list: async function (name) {
      var opened = await opening(name);
      return opened ? window.__bbVisionMenus.list(opened) : null;
    },
    pick: async function (name, label) {
      var opened = await opening(name);
      return opened ? window.__bbVisionMenus.pick(opened, label) : false;
    },
    open: async function (name) {
      var opened = await opening(name);
      if (opened) opened();
    },
    press: function (id) {
      var button = buttonsOf(formOf(findShell())).find(function (candidate) {
        return ids.get(candidate) === id;
      });
      if (button) window.__bbVisionToolbar.press(button);
      lookSoon();
    },
    key: function (key, modifiers) {
      document.body.dispatchEvent(
        new KeyboardEvent(
          "keydown",
          Object.assign(
            {
              key: key,
              code: "Key" + key.toUpperCase(),
              bubbles: true,
              cancelable: true,
            },
            modifiers,
          ),
        ),
      );
      lookSoon();
    },
    refocus: function () {
      var element = document.activeElement;
      if (!element || element === document.body) return;
      element.blur();
      element.focus({ preventScroll: true });
    },
  };

  var taken = ":root[" + TAKEN + "] ";
  var style = document.createElement("style");
  style.textContent =
    taken +
    PRIMARY +
    ", :root[" +
    BEGINS +
    "] #root { visibility: hidden !important; } :root[" +
    BEGINS +
    "], :root[" +
    BEGINS +
    "] body { background: transparent !important; } " +
    taken +
    PRIMARY +
    " { position: relative !important; } " +
    taken +
    PRIMARY +
    " :is(" +
    [SLOT, FOOTER].join() +
    ") { position: absolute !important; inset: auto 0 0 !important; } " +
    taken +
    ALONE +
    " :is(" +
    [WORK, QUEUE].join() +
    ") { display: none !important; } " +
    taken +
    "[" +
    LEFT +
    "] { visibility: visible !important; }";
  root.appendChild(style);

  new MutationObserver(lookSoon).observe(document, {
    attributes: true,
    attributeFilter: [
      "aria-expanded",
      "aria-label",
      "aria-pressed",
      NOTICE,
      "data-bb-vision-dialog",
      "data-bb-vision-menu",
      "data-state",
      "disabled",
      "hidden",
      "inert",
      "open",
      "style",
    ],
    childList: true,
    subtree: true,
  });
  window.addEventListener("resize", lookSoon);
  document.addEventListener("transitionend", lookSoon, true);
  lookSoon();
}
