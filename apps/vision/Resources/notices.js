function installNotices() {
  if (window.__bbVisionNotices) return;

  var reader = window.__bbVisionDialogs.reader;
  var TOAST = "[data-sonner-toaster] > [data-sonner-toast]";
  var TITLE = '[data-testid="app-toast-title"], [data-title]';
  var MESSAGE = '[data-testid="app-toast-description"], [data-description]';
  var LEAVE = ["Dismiss notification", "Close toast"];
  var MORE = "Show more";
  var RELATION = /^(Parent|Forked from) (?=\S)/u;
  var PRIMARY = '[data-app-composer-role="primary"]';
  var NATIVE = "[data-bb-vision-native]";
  var ALONE =
    "[data-thread-window]:not([data-surface-tone]) [data-scroll-footer]" +
    " [data-promptbox-shell]:not([data-app-composer])";
  var OTHERS =
    window.__bbVisionBox.work +
    ', [data-testid$="-banner"], [aria-label="Queued messages"]';
  var STRIP = '[aria-label="Thread context before sending"]';
  var HISTORY = '[aria-label="Thread history"]';
  var CONTROL = "button, a[href]";
  var TOGGLE = "button[aria-expanded][aria-controls]";
  var REGION = "[role=region]";
  var TAKEN = "data-bb-vision-notice";
  var STACK = "data-bb-vision-stack";
  var HEIGHT = "--bb-vision-notices-height";
  var SQUEEZED = "[data-promptbox-hide-tiny]";
  var KNOWN = ["words", "row", "button"];
  var NOTHING = { toasts: [], chips: [], cards: [], frame: null };

  var last = JSON.stringify(NOTHING);
  var isDue = false;

  var all = function (root, selector) {
    return root ? Array.from(root.querySelectorAll(selector)) : [];
  };

  var isMeant = function (element) {
    if (reader.isShown(element)) return true;
    var slot = element.closest(SQUEEZED);
    return (
      slot !== null &&
      reader.isShown(slot.parentElement) &&
      (element === slot || getComputedStyle(element).display !== "none")
    );
  };

  var shown = function (root, selector) {
    return all(root, selector).filter(isMeant);
  };

  var partsOf = function (element) {
    return Array.from(element ? element.children : []).flatMap(function (part) {
      return getComputedStyle(part).display === "contents"
        ? partsOf(part)
        : [part];
    });
  };

  var mark = function (element, name, isMarked) {
    if (element.hasAttribute(name) !== isMarked)
      element.toggleAttribute(name, isMarked);
  };

  var readToast = function (toast) {
    var title = toast.querySelector(TITLE);
    if (!title || reader.hasUnknown(toast)) return null;
    var message = toast.querySelector(MESSAGE);
    var controls = shown(toast, CONTROL);
    var leave = controls.find(function (control) {
      return LEAVE.includes(control.getAttribute("aria-label"));
    });
    var icon = reader.iconOf(toast);
    return {
      id: reader.idOf(toast),
      title: title.textContent.trim(),
      message: (message && message.textContent.trim()) || null,
      icon: icon,
      actions: controls
        .filter(function (control) {
          return control !== leave && reader.wordsOf(control) !== MORE;
        })
        .map(reader.readControl),
      dismiss: leave ? reader.idOf(leave) : null,
    };
  };

  var readToasts = function () {
    return all(document, TOAST).flatMap(function (toast) {
      var isLeaving =
        toast.getAttribute("data-removed") === "true" ||
        toast.getAttribute("data-visible") === "false";
      var state = readToast(toast);
      mark(toast, TAKEN, state !== null);
      return state && !isLeaving ? [state] : [];
    });
  };

  var regionOf = function (toggle, card) {
    var region = document.getElementById(toggle.getAttribute("aria-controls"));
    var isOpen =
      toggle.getAttribute("aria-expanded") === "true" &&
      region &&
      card.contains(region);
    return isOpen ? region : null;
  };

  var openedBy = function (toggle, card) {
    var region = regionOf(toggle, card);
    if (!region) return [];
    var folds = all(region, TOGGLE).filter(function (control) {
      return control.getAttribute("aria-controls") === region.id;
    });
    return reader.itemsOf(region, [null].concat(folds));
  };

  var readChip = function (control, card, segment) {
    var chip = reader.readControl(control);
    var isToggle = control.matches(TOGGLE);
    var label = segment
      ? reader.wordsOf(segment)
      : chip.value || (chip.opensMenu && chip.isIcon ? null : chip.title);
    return {
      id: chip.id,
      title: segment ? reader.wordsOf(segment) : chip.title,
      label: label,
      brief: RELATION.test(label) ? label.replace(RELATION, "") : null,
      icon: segment ? reader.iconOf(segment) : chip.icon,
      isDisabled: chip.isDisabled,
      opensMenu: chip.opensMenu,
      isOpen: isToggle
        ? control.getAttribute("aria-expanded") === "true"
        : null,
      items: isToggle ? openedBy(control, card) : [],
    };
  };

  var chipsOf = function (segment, card) {
    if (segment.matches(CONTROL)) return [readChip(segment, card)];
    var controls = shown(segment, CONTROL);
    var isNamed = controls.length === 1 && controls[0].matches("a");
    return controls.map(function (control) {
      return readChip(control, card, isNamed ? segment : null);
    });
  };

  var isAside = function (segment) {
    return segment.matches(CONTROL)
      ? reader.wordsOf(segment) === ""
      : segment.querySelector("a[href]") !== null;
  };

  var iconOf = function (card, asides) {
    var icon = all(card, "[data-icon]").find(function (candidate) {
      return !asides.some(function (part) {
        return part.contains(candidate);
      });
    });
    return icon ? icon.getAttribute("data-icon") : null;
  };

  var readNotice = function (card, asides) {
    var regions = all(card, REGION);
    var controls = shown(card, CONTROL).filter(function (control) {
      return !regions.concat(asides).some(function (part) {
        return part.contains(control);
      });
    });
    var toggle = controls.find(function (control) {
      return control.matches(TOGGLE);
    });
    var leave = controls.find(function (control) {
      return reader.wordsOf(control) === "" && reader.iconOf(control) === "X";
    });
    var words = reader
      .itemsOf(card, [null].concat(regions, asides, controls))
      .filter(function (item) {
        return item.kind === "words";
      })
      .map(function (item) {
        return item.title;
      });
    if (toggle)
      words.unshift(reader.wordsOf(toggle) || reader.readControl(toggle).title);
    var status = card.querySelector("[role=status][aria-label]");
    if (!words.length && status) words.push(status.getAttribute("aria-label"));
    if (!words.length) return null;
    return {
      id: reader.idOf(card),
      title: words[0],
      message: words.slice(1).join(" ") || null,
      icon: iconOf(card, asides),
      isAlert: card.querySelector("[role=alert]") !== null,
      toggle: toggle ? reader.idOf(toggle) : null,
      isOpen: toggle ? toggle.getAttribute("aria-expanded") === "true" : null,
      items: toggle ? openedBy(toggle, card) : [],
      actions: controls
        .filter(function (control) {
          return control !== toggle && control !== leave;
        })
        .map(reader.readControl),
      dismiss: leave ? reader.idOf(leave) : null,
    };
  };

  var isKnown = function (item) {
    return KNOWN.includes(item.kind);
  };

  var isStrange = function (card) {
    var regions = all(card, REGION);
    if (card.matches(STRIP)) return regions.some(reader.hasUnknown);
    return (
      reader.hasUnknown(card) ||
      !reader.itemsOf(card, [null].concat(regions)).every(isKnown)
    );
  };

  var readCard = function (card) {
    if (isStrange(card)) return null;
    var isStrip = card.matches(STRIP);
    var segments = isStrip || card.matches(HISTORY) ? partsOf(card)[0] : null;
    var asides = partsOf(segments).filter(function (segment) {
      return isMeant(segment) && (isStrip || isAside(segment));
    });
    var chips = asides.flatMap(function (segment) {
      return chipsOf(segment, card);
    });
    var notice = isStrip ? null : readNotice(card, asides);
    var isRead = chips.concat(notice || []).every(function (part) {
      return part.items.every(isKnown);
    });
    return isRead && (notice || chips.length)
      ? { chips: chips, notice: notice }
      : null;
  };

  var find = function () {
    var shells = shown(document, PRIMARY);
    if (shells.length === 1)
      return shells[0].querySelector(NATIVE) ? shells[0] : null;
    var alone = shown(document, ALONE);
    return shells.length === 0 && alone.length === 1 ? alone[0] : null;
  };

  var cardsOf = function (shell) {
    var stack = shell && shell.firstElementChild;
    return partsOf(stack).filter(function (part) {
      return (
        reader.isShown(part) &&
        !part.matches(OTHERS) &&
        !part.querySelector(OTHERS)
      );
    });
  };

  var look = function () {
    isDue = false;
    var shell = find();
    var cards = shell ? cardsOf(shell) : [];
    var states = cards.map(readCard);
    var taken = cards.filter(function (card, index) {
      return states[index] !== null;
    });
    all(document, "section[" + TAKEN + "], div[" + TAKEN + "]").forEach(
      function (card) {
        if (!taken.includes(card)) mark(card, TAKEN, false);
      },
    );
    taken.forEach(function (card) {
      mark(card, TAKEN, true);
    });
    var stack = taken.length ? shell.firstElementChild : null;
    all(document, "[" + STACK + "]").forEach(function (other) {
      if (other !== stack) mark(other, STACK, false);
    });
    if (stack) mark(stack, STACK, true);
    var found = states.filter(Boolean);
    var rect =
      stack && !shell.matches(PRIMARY) && shell.getBoundingClientRect();
    var state = {
      toasts: readToasts(),
      chips: found.flatMap(function (card) {
        return card.chips;
      }),
      cards: found.flatMap(function (card) {
        return card.notice || [];
      }),
      frame: rect
        ? { x: rect.left, y: rect.top, width: rect.width, height: rect.height }
        : null,
    };
    var json = JSON.stringify(state);
    if (json === last) return;
    last = json;
    window.webkit.messageHandlers.bbPage.postMessage(
      JSON.stringify({ type: "notices", notices: state }),
    );
  };

  function lookSoon() {
    if (isDue) return;
    isDue = true;
    setTimeout(look, 40);
  }

  window.__bbVisionNotices = {
    press: function (id) {
      var control = all(document, "[" + TAKEN + "] :is(" + CONTROL + ")").find(
        function (candidate) {
          return reader.idOf(candidate) === id;
        },
      );
      if (control && control.closest(TOAST)) control.click();
      else if (control) window.__bbVisionToolbar.press(control);
      lookSoon();
    },
    setHeight: function (height) {
      document.documentElement.style.setProperty(HEIGHT, height + "px");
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
    STACK +
    "] { position: relative !important; } [" +
    STACK +
    "] [" +
    TAKEN +
    "] { position: absolute !important; inset: auto 0 0 !important; } " +
    ALONE +
    " > [" +
    STACK +
    "] { padding-bottom: var(" +
    HEIGHT +
    ", 44px) !important; }";
  document.documentElement.appendChild(style);

  new MutationObserver(lookSoon).observe(document, {
    attributes: true,
    attributeFilter: [
      "aria-expanded",
      "aria-label",
      "class",
      "data-bb-vision-native",
      "data-removed",
      "data-visible",
      "disabled",
      "hidden",
      "href",
      "inert",
    ],
    characterData: true,
    childList: true,
    subtree: true,
  });
  window.addEventListener("resize", lookSoon);
  lookSoon();
}
