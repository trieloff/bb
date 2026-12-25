function installDialogs() {
  if (window.__bbVisionDialogs) return;

  var DRAWER = "[data-persistent-drawer-content]";
  var DIALOG = '[role=alertdialog], [role=dialog][id^="radix-"], ' + DRAWER;
  var BACKDROP = "[data-persistent-drawer-backdrop]";
  var LOADING = "[data-responsive-drawer-placeholder]";
  var TAKEN = "data-bb-vision-dialog";
  var MENU = "data-bb-vision-menu";
  var UNSEEN =
    ".sr-only, svg, [hidden], [aria-hidden=true], [data-icon-root]," +
    " [data-persistent-drawer-handle], script, style";
  var CONTROL =
    "button, a[href], input, textarea, select, [role=switch]," +
    " [role=checkbox], [role=radio], [role=button]";
  var UNKNOWN =
    "canvas, iframe, video, audio, img, table, [contenteditable=true]," +
    " [role=slider], [role=tab], [role=combobox], [role=listbox]," +
    " [aria-haspopup]:not([aria-haspopup=menu])," +
    " [role=grid], [role=tree], [role^=menu], [cmdk-root], [aria-roledescription]," +
    " input[type=file], input[type=range], input[type=color]";
  var FIELD = "input, textarea, select";
  var PARAGRAPH = "p, li, pre, h1, h2, h3, h4, h5, h6, dt, dd, legend";
  var ERROR = '[role=alert], [class*="text-destructive"]';
  var UP = '[aria-label="Go to parent folder"]';
  var WAITS = 60;

  var ids = new WeakMap();
  var nextId = 0;
  var last = "null";
  var isDue = false;
  var current = null;
  var reservedTitle = null;

  var post = function (dialog) {
    var json = JSON.stringify(dialog);
    if (json === last) return;
    last = json;
    window.webkit.messageHandlers.bbPage.postMessage(
      JSON.stringify({ type: "dialog", dialog: dialog }),
    );
  };

  var wait = function (milliseconds) {
    return new Promise(function (resolve) {
      setTimeout(resolve, milliseconds);
    });
  };

  var all = function (element, selector) {
    return element ? Array.from(element.querySelectorAll(selector)) : [];
  };

  var idOf = function (element) {
    if (!ids.has(element)) ids.set(element, "d" + String(nextId++));
    return ids.get(element);
  };

  var isShown = function (element) {
    return element.getClientRects().length > 0;
  };

  var tidy = function (text) {
    return text.replace(/\s+/g, " ").trim();
  };

  var wordsOf = function (element) {
    if (!element) return "";
    var walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
    var words = "";
    var block = null;
    while (walker.nextNode()) {
      var parent = walker.currentNode.parentElement;
      var unseen = parent.closest(UNSEEN);
      if (unseen && element.contains(unseen)) continue;
      var isInline = getComputedStyle(parent).display === "inline";
      var next = isInline ? block : parent;
      if (next !== block && words) words += " ";
      block = next;
      words += walker.currentNode.data;
    }
    return tidy(words);
  };

  var namesOf = function (element, attribute) {
    return (element.getAttribute(attribute) || "")
      .split(/\s+/)
      .filter(Boolean)
      .map(function (id) {
        return document.getElementById(id);
      })
      .filter(Boolean);
  };

  var labelsOf = function (control) {
    return namesOf(control, "aria-labelledby").concat(
      Array.from(control.labels || []),
    );
  };

  var labelOf = function (control) {
    var hidden = control.querySelector(".sr-only");
    return (
      control.getAttribute("aria-label") ||
      labelsOf(control).map(wordsOf).join(" ") ||
      (control.matches(FIELD) ? "" : wordsOf(control)) ||
      (hidden && tidy(hidden.textContent)) ||
      control.title ||
      control.getAttribute("placeholder") ||
      ""
    );
  };

  var iconOf = function (element) {
    var icon = element.querySelector("[data-icon]");
    var name = icon && icon.getAttribute("data-icon");
    return name && !/^Chevron/.test(name) ? name : null;
  };

  var isDisabled = function (control) {
    return (
      control.disabled === true ||
      control.getAttribute("aria-disabled") === "true"
    );
  };

  var isOn = function (control) {
    return control.matches("input")
      ? control.checked
      : control.getAttribute("aria-checked") === "true";
  };

  var selectOf = function (control) {
    var next = control.matches("[role=combobox]") && control.nextElementSibling;
    return next && next.matches("select") ? next : null;
  };

  var isUnknown = function (element) {
    return isShown(element) && !selectOf(element);
  };

  var kindOf = function (control) {
    if (control.matches("textarea")) return "text";
    if (control.matches("select")) return "choice";
    if (control.matches("[role=switch], [role=checkbox], [type=checkbox]"))
      return "toggle";
    if (control.matches("[role=radio], [type=radio]")) return "option";
    if (control.matches("input")) return "text";
    return control.closest("li") ? "row" : "button";
  };

  var readControl = function (shown) {
    var control = selectOf(shown) || shown;
    var kind = kindOf(control);
    var item = {
      kind: kind,
      id: idOf(control),
      title: labelOf(shown),
      icon: iconOf(shown),
      isDisabled: isDisabled(shown),
    };
    if (kind === "text") {
      item.value = control.value;
      item.placeholder = control.getAttribute("placeholder");
      item.input = control.matches("textarea") ? "multiline" : control.type;
      item.min = control.min || null;
      item.max = control.max || null;
    } else if (kind === "choice") {
      item.value = control.value;
      item.options = Array.from(control.options).map(function (option) {
        return {
          value: option.value,
          title: tidy(option.textContent),
          isDisabled: option.disabled,
        };
      });
    } else if (kind === "toggle" || kind === "option") {
      item.isOn = isOn(control);
    } else {
      var words = wordsOf(control);
      item.isDestructive = /(^|\s)(bg|text)-destructive(\s|$)/.test(
        control.className,
      );
      item.opensMenu = control.getAttribute("aria-haspopup") === "menu";
      item.value = words && words !== item.title ? words : null;
      item.isMain =
        control.type === "submit" ||
        /(^|\s)bg-foreground/.test(control.className);
      item.isIcon = words === "";
    }
    return item;
  };

  var isClose = function (control) {
    return (
      control.matches("button") &&
      wordsOf(control) === "" &&
      labelOf(control) === "Close"
    );
  };

  var readPath = function (up) {
    var bar = up.parentElement;
    var crumbs = up.nextElementSibling;
    return {
      kind: "path",
      id: idOf(bar),
      title: "",
      up: [readControl(up)],
      crumbs: all(crumbs, "button").map(readControl),
      actions: all(bar, "button")
        .filter(function (control) {
          return control !== up && !crumbs.contains(control);
        })
        .map(readControl),
    };
  };

  var isParagraph = function (element) {
    return (
      element.matches(PARAGRAPH) ||
      Array.from(element.children).every(function (child) {
        return (
          child.matches(UNSEEN) ||
          /^inline/.test(getComputedStyle(child).display)
        );
      })
    );
  };

  var footerOf = function (dialog) {
    var buttons = all(dialog, "button").filter(function (control) {
      return isShown(control) && !isClose(control) && !control.closest("li");
    });
    var button = buttons.pop();
    if (!button) return null;
    var isAlone = !all(button.parentElement, CONTROL).every(function (control) {
      return control.matches("button");
    });
    return isAlone || wordsOf(button) === "" ? null : button.parentElement;
  };

  var read = function (dialog) {
    var title = namesOf(dialog, "aria-labelledby")[0];
    var message = namesOf(dialog, "aria-describedby")[0];
    if (!title || !dialog.contains(title) || !tidy(title.textContent))
      return null;
    if (hasUnknown(dialog)) return null;
    var footer = footerOf(dialog);
    return {
      id: idOf(dialog),
      title: tidy(title.textContent),
      message: (message && wordsOf(message)) || null,
      items: itemsOf(dialog, [title, message, footer]),
      actions: all(footer, "button").filter(isShown).map(readControl),
    };
  };

  var hasUnknown = function (element) {
    return all(element, UNKNOWN).some(isUnknown);
  };

  var itemsOf = function (root, skipped) {
    var controls = all(root, CONTROL).filter(isShown);
    var labels = new Set(controls.flatMap(labelsOf));
    var items = [];

    var say = function (element, text) {
      if (!text) return;
      items.push({
        kind: "words",
        id: idOf(element),
        title: text,
        icon: element.matches("li") ? iconOf(element) : null,
        isError: element.closest(ERROR) !== null,
      });
    };

    var visit = function (element) {
      if (skipped.includes(element)) return;
      if (element.matches(UNSEEN) || !isShown(element)) {
        if (getComputedStyle(element).display !== "contents") return;
      }
      if (element.matches(CONTROL)) {
        if (!isClose(element)) items.push(readControl(element));
        return;
      }
      var up = element.querySelector(":scope > " + UP);
      if (up) {
        items.push(readPath(up));
        return;
      }
      var inside = all(element, CONTROL).filter(function (control) {
        var isLeftOut = skipped.some(function (part) {
          return part && part.contains(control);
        });
        return isShown(control) && !isLeftOut && !control.closest("[inert]");
      });
      var isLabel = labels.has(element);
      var hasSkipped = skipped.some(function (part) {
        return part && element.contains(part);
      });
      var isWhole = isParagraph(element) && !hasSkipped;
      if (isWhole || isLabel) {
        if (!isLabel && !inside.some(isLabelled))
          say(element, wordsOf(element));
        inside.forEach(visit);
        return;
      }
      element.childNodes.forEach(function (node) {
        if (node.nodeType === Node.TEXT_NODE) say(element, tidy(node.data));
        else if (node.nodeType === Node.ELEMENT_NODE) visit(node);
      });
    };

    visit(root);
    return items;
  };

  var isLabelled = function (control) {
    return !control.matches("a[href]");
  };

  var isOpen = function (dialog) {
    return (
      dialog.isConnected &&
      dialog.getAttribute("data-state") !== "closed" &&
      !dialog.inert
    );
  };

  var isReserved = function (dialog) {
    if (reservedTitle === null) return false;
    var title = namesOf(dialog, "aria-labelledby")[0];
    return !!title && tidy(title.textContent) === reservedTitle;
  };

  var opened = function () {
    return Array.from(document.body.children).filter(function (element) {
      return (
        element.matches(DIALOG) &&
        isOpen(element) &&
        !element.hasAttribute(MENU)
      );
    });
  };

  var find = function () {
    return (
      opened()
        .filter(function (dialog) {
          return !isReserved(dialog);
        })
        .pop() || null
    );
  };

  var behind = function (dialog) {
    var before = dialog.previousElementSibling;
    var isBackdrop =
      before &&
      (dialog.matches(DRAWER)
        ? before.matches(BACKDROP)
        : before.hasAttribute("data-state") && !before.childElementCount);
    return isBackdrop ? before : null;
  };

  var mark = function (dialog, isTaken) {
    [dialog, behind(dialog)].forEach(function (part) {
      if (part) part.toggleAttribute(TAKEN, isTaken);
    });
  };

  var look = function () {
    isDue = false;
    opened()
      .filter(isReserved)
      .forEach(function (dialog) {
        mark(dialog, true);
      });
    var dialog = find();
    if (dialog !== current) {
      watch.disconnect();
      if (dialog)
        watch.observe(dialog, {
          attributes: true,
          characterData: true,
          childList: true,
          subtree: true,
        });
      current = dialog;
    }
    if (dialog) mark(dialog, true);
    var isLoading = dialog && dialog.querySelector(LOADING);
    var state = dialog && !isLoading ? read(dialog) : null;
    if (dialog && !isLoading && !state) mark(dialog, false);
    post(state);
  };

  function lookSoon() {
    if (isDue) return;
    isDue = true;
    setTimeout(look, 40);
  }

  var watch = new MutationObserver(lookSoon);

  var held = function (id) {
    return all(current, CONTROL).find(function (control) {
      return ids.get(control) === id;
    });
  };

  var type = function (control, value) {
    var kind = control.matches("textarea")
      ? HTMLTextAreaElement
      : control.matches("select")
        ? HTMLSelectElement
        : HTMLInputElement;
    if (control.value === value) return;
    Object.getOwnPropertyDescriptor(kind.prototype, "value").set.call(
      control,
      value,
    );
    control.dispatchEvent(new Event("input", { bubbles: true }));
    control.dispatchEvent(new Event("change", { bubbles: true }));
  };

  var hit = function (target, key) {
    return target.dispatchEvent(
      new KeyboardEvent("keydown", {
        key: key,
        code: key,
        bubbles: true,
        cancelable: true,
      }),
    );
  };

  window.__bbVisionDialogs = {
    reader: {
      hasUnknown: hasUnknown,
      iconOf: iconOf,
      idOf: idOf,
      isShown: isShown,
      itemsOf: itemsOf,
      readControl: readControl,
      wordsOf: wordsOf,
    },
    reserve: function (title) {
      reservedTitle = title;
      look();
    },
    reserved: function () {
      return opened().filter(isReserved).pop() || null;
    },
    type: function (id, value) {
      var control = held(id);
      if (control) type(control, value);
    },
    enter: function (id) {
      var control = held(id);
      if (control && hit(control, "Enter") && control.form)
        control.form.requestSubmit();
    },
    press: function (id, values) {
      Object.keys(values || {}).forEach(function (field) {
        var control = held(field);
        if (control) type(control, values[field]);
      });
      return wait(values ? WAITS : 0).then(function () {
        var control = held(id);
        if (control) control.click();
        lookSoon();
        return !!control;
      });
    },
    open: function (id) {
      var control = held(id);
      if (control) window.__bbVisionToolbar.press(control);
    },
    dismiss: function (id) {
      if (current && ids.get(current) === id) hit(current, "Escape");
      lookSoon();
    },
  };

  var style = document.createElement("style");
  style.textContent =
    "[" +
    TAKEN +
    "] { opacity: 0 !important; } [" +
    TAKEN +
    "], [" +
    TAKEN +
    "] * { pointer-events: none !important; } [" +
    TAKEN +
    '] :has(> ul[style*="height"]) { height: 6000px !important; }';
  document.documentElement.appendChild(style);

  var start = function () {
    var drawers = new MutationObserver(look);
    var meet = function (node) {
      if (node.nodeType !== Node.ELEMENT_NODE || !node.matches(DIALOG)) return;
      drawers.observe(node, {
        attributes: true,
        attributeFilter: ["data-state", "inert", MENU],
      });
    };
    Array.from(document.body.children).forEach(meet);
    new MutationObserver(function (records) {
      records.forEach(function (record) {
        record.addedNodes.forEach(meet);
      });
      if (current || opened().length) look();
    }).observe(document.body, { childList: true });
    look();
  };
  if (document.body) start();
  else document.addEventListener("DOMContentLoaded", start);
}
