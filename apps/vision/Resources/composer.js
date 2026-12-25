function installComposer() {
  if (window.__bbVisionComposer) return;

  var PRIMARY = '[data-app-composer-role="primary"]';
  var FORM = PRIMARY + " [data-promptbox]";
  var ASKS = "data-bb-vision-asks";
  var STACKED = ["approval", "plan-review", "user-question"].map(
    function (ask) {
      return '> div > [data-testid="' + ask + '-banner"]';
    },
  );
  var WORK = "data-bb-vision-work";
  var WORK_CARDS =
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
  var PLUGIN_ASK = ' > div > [data-testid="plugin-request-banner"]';
  var NATIVE = "data-bb-vision-native";
  var HEIGHT = "--bb-vision-composer-height";
  var LAYOUT = "[data-promptbox-layout]";
  var MAIN = "[data-promptbox-main]";
  var INPUT = "[data-promptbox-input-region]";
  var ROW = "[data-promptbox-action-row]";
  var POPUP = "[data-promptbox-typeahead-menu]";
  var EXPANDED = "[data-promptbox-expanded-only]";
  var REPLACED = " > :not(" + POPUP + "):not(:has(" + POPUP + "))";
  var CHIP = "[data-promptbox-attachments]";
  var NEW = "[data-new-thread-footer]";
  var FOOTER = "[data-follow-up-composer-footer], " + NEW;
  var PROJECT = "[data-promptbox-project-control]";
  var UNDER = "data-bb-vision-footer";
  var SUGGESTIONS = "data-bb-vision-suggestions";
  var HOME = '[data-testid="root-compose-compact-home"]';
  var RECENT =
    ':is([data-root-compose-mobile-recents], [data-testid="plugin-homepage-sections"])';
  var CLOSE = "Close suggestions";
  var STRANGE =
    "input, textarea, select, iframe, [contenteditable=true]," +
    " [role=slider], [role=switch], [role=checkbox]";
  var CONTEXT = /^Context window (\d+)% used$/;
  var MODEL = "Provider, model and reasoning";
  var EFFORT = "[data-promptbox-hide-compact]";
  var COMPACTS = '[data-icon="CircleArrowShrink"]';
  var UNSEEN_BOX = "data-bb-vision-box";
  var OWN = "data-bb-vision-own";
  var MODES = [
    [/^Steer /, "steer"],
    [/^Queue follow-up/, "queue"],
  ];
  var SUBMIT = "[data-promptbox-submit-action]";
  var OPTIONS = 'button[aria-label="Send options"]';
  var PLUS = "Prompt actions";
  var REMOVE = "Remove ";
  var UPLOADING = "Uploading ";
  var QUOTE = "> ";
  var THUMBNAIL = 160;
  var SETTLED = 300;
  var LONGEST_WATCH = 1500;
  var CHECK = 500;
  var PATIENCE = 400;
  var CHANGING = 2500;
  var UNFOLDING = 1000;
  var SELECTION = "bb:scheduled-send:selection:v1";
  var LATER = "Send later";
  var LEAVING = 500;
  var CATCHING_UP = 3000;
  var OPEN = '[aria-haspopup][aria-expanded="true"]';
  var POPPER = "[data-radix-popper-content-wrapper]";
  var TAKEN_MENU = "data-bb-vision-menu";
  var MOST_AIMS = 8;
  var LAYERS =
    "[data-radix-popper-content-wrapper], [data-persistent-drawer-content]";

  var ids = new WeakMap();
  var nextId = 0;
  var pictures = new Map();
  var last = "";
  var isDue = false;
  var isWatching = false;
  var watchedSince = 0;
  var changedAt = 0;
  var lastFrame = "";
  var tracked = null;
  var version = 0;
  var known = "";
  var isApplying = false;
  var height = 0;
  var lead = 0;
  var openers = new Map();
  var pieces = new Map();
  var aimed = null;
  var missing = null;
  var silenced = [];
  var isWanted = false;
  var isAsking = false;
  var takesForms = false;
  var formLeaving = null;
  var leftAt = -LEAVING;
  var isLeft = false;
  var lastState = null;
  var unfolded = null;
  var unfoldedAt = 0;

  var post = function (message) {
    window.webkit.messageHandlers.bbPage.postMessage(JSON.stringify(message));
  };

  var idOf = function (element) {
    if (!ids.has(element)) ids.set(element, "c" + String(nextId++));
    return ids.get(element);
  };

  var within = function (start) {
    return STACKED.map(function (ask) {
      return start + ask;
    }).join(", ");
  };

  var all = function (root, selector) {
    return root ? Array.from(root.querySelectorAll(selector)) : [];
  };

  var isShown = function (element) {
    return element.getClientRects().length > 0;
  };

  var labelOf = function (element) {
    return (element.getAttribute("aria-label") || "").trim();
  };

  var find = function () {
    var forms = all(document, FORM).filter(isShown);
    return forms.length === 1 ? forms[0] : null;
  };

  var editorOf = function (form) {
    var element = form && form.querySelector(INPUT + " .ProseMirror");
    var editor = element && element.editor;
    return editor && editor.view && !editor.isDestroyed ? editor : null;
  };

  var noticesOf = function (form) {
    var layout = form.querySelector(":scope > " + LAYOUT);
    var parts = Array.from(form.children);
    return parts.slice(0, parts.indexOf(layout) + 1).filter(function (part) {
      return (
        part !== layout &&
        isShown(part) &&
        !part.querySelector(STRANGE) &&
        wordsOf(part).length > 0
      );
    });
  };

  var isUnderstood = function (form) {
    var main = form.querySelector(MAIN);
    if (!main || !form.querySelector(ROW + " " + SUBMIT)) return false;
    var notices = noticesOf(form);
    var isKnown = function (element) {
      return (
        !isShown(element) ||
        notices.includes(element) ||
        element.matches([INPUT, ROW, CHIP, POPUP, EXPANDED, LAYOUT].join()) ||
        element.getBoundingClientRect().height < 1 ||
        element.querySelector(POPUP) !== null
      );
    };
    return (
      Array.from(form.children).every(isKnown) &&
      Array.from(main.children).every(isKnown)
    );
  };

  var remember = function (key, picture) {
    if (pictures.size > 200) pictures.clear();
    pictures.set(key, picture);
    lookSoon();
  };

  var draw = function (key, image, width, tall, isTemplate) {
    try {
      var canvas = document.createElement("canvas");
      canvas.width = width;
      canvas.height = tall;
      canvas.getContext("2d").drawImage(image, 0, 0, width, tall);
      remember(key, {
        data: canvas.toDataURL("image/png"),
        isTemplate: isTemplate,
      });
    } catch {
      remember(key, null);
    }
  };

  var iconPicture = function (svg) {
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
        draw(key, image, 60, 60, isTemplate);
      };
      image.src = "data:image/svg+xml," + encodeURIComponent(key);
    }
    return pictures.get(key);
  };

  var logoPicture = function (logo) {
    var source = logo.getAttribute("data-provider-logo");
    if (!pictures.has(source)) {
      pictures.set(source, null);
      var image = new Image();
      image.onload = function () {
        var wide = image.naturalWidth || 1;
        var tall = image.naturalHeight || 1;
        var scale = 60 / Math.max(wide, tall);
        draw(source, image, wide * scale, tall * scale, true);
      };
      image.src = source;
    }
    return pictures.get(source);
  };

  var thumbnail = function (media) {
    var isVideo = media.tagName === "VIDEO";
    var source = media.currentSrc || media.src;
    if (!source || (isVideo ? media.readyState < 2 : !media.complete)) {
      media.addEventListener(isVideo ? "loadeddata" : "load", lookSoon, {
        once: true,
      });
      return null;
    }
    if (pictures.has(source)) return pictures.get(source);
    var width = isVideo ? media.videoWidth : media.naturalWidth;
    var tall = isVideo ? media.videoHeight : media.naturalHeight;
    if (!width || !tall) return null;
    pictures.set(source, null);
    var scale = Math.min(1, THUMBNAIL / Math.min(width, tall));
    draw(
      source,
      media,
      Math.max(1, Math.round(width * scale)),
      Math.max(1, Math.round(tall * scale)),
      false,
    );
    return pictures.get(source);
  };

  var wordsOf = function (control, skipped) {
    var walker = document.createTreeWalker(control, NodeFilter.SHOW_TEXT);
    var words = [];
    while (walker.nextNode()) {
      var parent = walker.currentNode.parentElement;
      var word = walker.currentNode.data.trim();
      var isSkipped = parent.closest([".sr-only"].concat(skipped || []).join());
      var isSaid = isShown(parent) || parent.closest(EFFORT);
      if (word && !isSkipped && isSaid) words.push(word);
    }
    return words;
  };

  var visibleText = function (control) {
    return wordsOf(control).join(" ").replace(/\s+/g, " ").slice(0, 80);
  };

  var titleOf = function (control) {
    return labelOf(control).replace(/ \([^)]*\)$/, "") || visibleText(control);
  };

  var isOpener = function (control) {
    return control.hasAttribute("aria-haspopup");
  };

  var pressable = function (id) {
    var buttons = buttonsOf(find());
    var known = buttons.find(function (button) {
      return ids.get(button) === id;
    });
    if (known || !openers.has(id)) return known;
    return buttons.find(function (button) {
      return isOpener(button) && titleOf(button) === openers.get(id);
    });
  };

  var describe = function (control, kind) {
    var svg = all(control, "svg").find(function (candidate) {
      return !candidate.closest('[data-icon^="Chevron"]');
    });
    var named = svg && svg.closest("[data-icon]");
    var logo = control.querySelector("[data-provider-logo]");
    var pressed = control.getAttribute("aria-pressed");
    var label = visibleText(control);
    var title = titleOf(control);
    if (isOpener(control)) openers.set(idOf(control), title);
    return {
      id: idOf(control),
      kind: kind,
      title: title,
      label: label || null,
      icon: named ? named.getAttribute("data-icon") : null,
      picture: logo ? logoPicture(logo) : svg ? iconPicture(svg) : null,
      isOn: pressed === "true",
      isMenu: isOpener(control),
      opensPanel: control.getAttribute("aria-haspopup") === "dialog",
      isDisabled: control.disabled === true,
    };
  };

  var describeModel = function (control) {
    var says = describe(control, "model");
    says.label = wordsOf(control).join(", ").slice(0, 80) || null;
    return says;
  };

  var isVoice = function (control) {
    return control.querySelector('[data-icon="Mic"]') !== null;
  };

  var controlsOf = function (form) {
    return all(form, ROW + " [data-promptbox-standard-actions] button").filter(
      function (control) {
        return (
          isShown(control) &&
          !control.matches(SUBMIT) &&
          !control.matches(OPTIONS)
        );
      },
    );
  };

  var kindOf = function (control) {
    if (labelOf(control) === PLUS) return "add";
    if (labelOf(control).indexOf(MODEL) === 0) return "model";
    if (control.querySelector(COMPACTS)) return "compact";
    return isVoice(control) ? "voice" : "other";
  };

  var modeOf = function (submit) {
    var found = MODES.find(function (mode) {
      return mode[0].test(labelOf(submit));
    });
    return found ? found[1] : null;
  };

  var lineUnder = function (form) {
    var shell = form && form.closest(PRIMARY);
    return shell ? shell.querySelector(FOOTER) : null;
  };

  var footerOf = function (form) {
    var footer = lineUnder(form);
    return footer && !footer.querySelector(STRANGE) ? footer : null;
  };

  var itemsOf = function (part) {
    if (!part || !isShown(part)) return [];
    if (part.matches("button")) {
      var used = CONTEXT.exec(labelOf(part));
      var control = describe(
        part,
        used ? "context" : part.matches(PROJECT) ? "project" : "other",
      );
      if (used) control.percent = Number(used[1]);
      return [control];
    }
    if (part.querySelector("button") || wordsOf(part).length > 1)
      return Array.from(part.children).flatMap(itemsOf);
    return visibleText(part) ? [describe(part, "label")] : [];
  };

  var readFooter = function (footer) {
    if (!footer || !isShown(footer)) return null;
    if (getComputedStyle(footer).maxHeight === "0px") return null;
    return {
      isNew: footer.matches(NEW),
      leading: itemsOf(footer.children[0]),
      trailing: Array.from(footer.children).slice(1).flatMap(itemsOf),
    };
  };

  var readNotices = function (form) {
    return noticesOf(form)
      .flatMap(function (part) {
        var rows = all(part, "[role=group]");
        return rows.length ? rows : [part];
      })
      .map(function (row) {
        var says = describe(row, "label");
        says.title = wordsOf(row, "button").join(" ");
        return {
          says: says,
          controls: all(row, "button")
            .filter(isShown)
            .map(function (button) {
              return describe(button, "other");
            }),
        };
      });
  };

  var suggestionsOf = function (form) {
    var popup = form && form.querySelector(POPUP);
    if (!popup || popup.matches("[role=dialog]")) return null;
    return popup.querySelector(STRANGE) ? null : popup;
  };

  var suggestedBy = function (part) {
    return all(part, "button").filter(function (button) {
      return labelOf(button) !== CLOSE;
    });
  };

  var readSuggestion = function (row) {
    var parts = Array.from(row.firstElementChild.children);
    if (wordsOf(parts[0]).length === 0) parts.shift();
    var says = describe(row, "other");
    says.title = wordsOf(parts[0]).join(" ");
    says.label =
      parts
        .slice(1)
        .flatMap(function (part) {
          return wordsOf(part);
        })
        .join(" · ") || null;
    says.isOn = /(^|\s)bg-state-active(\s|$)/.test(row.className);
    if (says.icon) says.picture = null;
    return says;
  };

  var readSuggestions = function (form) {
    var popup = suggestionsOf(form);
    if (!popup) return null;
    var groups = all(popup, "[role=status]")
      .map(function (status) {
        return status.parentElement.parentElement;
      })
      .filter(function (header) {
        return suggestedBy(header.parentElement).length > 0;
      });
    return {
      isBelow: popup.classList.contains("top-full"),
      isError: popup.querySelector(".text-destructive") !== null,
      note: groups.length ? null : wordsOf(popup, "button").join(" "),
      groups: groups.map(function (header) {
        return {
          title: wordsOf(header, "button").join(" "),
          items: suggestedBy(header.parentElement).map(readSuggestion),
        };
      }),
    };
  };

  var buttonsOf = function (form) {
    return all(form, "button").concat(all(footerOf(form), "button"));
  };

  var submitKind = function (control) {
    if (control.type === "submit") return "send";
    return isVoice(control) ? "voice" : "stop";
  };

  var readVoice = function (form) {
    if (!form.hasAttribute("data-promptbox-voice-active")) return null;
    var buttons = all(form, "[data-promptbox-voice-controls] button");
    if (buttons.length < 3) return null;
    return {
      cancel: idOf(buttons[0]),
      insert: idOf(buttons[1]),
      send: idOf(buttons[2]),
      isTranscribing: buttons[2].disabled,
    };
  };

  var readAttachments = function (form) {
    var removals = all(form, MAIN + ' button[aria-label^="' + REMOVE + '"]');
    var uploads = all(
      form,
      MAIN + ' [role=status][aria-label^="' + UPLOADING + '"]',
    );
    return removals
      .map(function (button) {
        var media = button.parentElement.querySelector("img, video");
        return {
          id: idOf(button),
          name: labelOf(button).slice(REMOVE.length),
          picture: media ? thumbnail(media) : null,
          isUploading: false,
        };
      })
      .concat(
        uploads.map(function (upload) {
          var media = upload.querySelector("img, video");
          return {
            id: idOf(upload),
            name: labelOf(upload).slice(UPLOADING.length),
            picture: media ? thumbnail(media) : null,
            isUploading: true,
          };
        }),
      );
  };

  var poppers = function () {
    return all(document, POPPER).filter(function (popper) {
      return (
        isShown(popper) &&
        !popper.hasAttribute(TAKEN_MENU) &&
        !popper.querySelector("[role=tooltip]")
      );
    });
  };

  var release = function () {
    if (aimed) {
      aimed.control.style.removeProperty("transform");
      aimed.control.style.removeProperty("transition");
    }
    aimed = null;
  };

  var aim = function (form) {
    if (!aimed) return;
    var control = aimed.control;
    if (!control.isConnected || (aimed.wasOpen && !control.matches(OPEN))) {
      release();
      return;
    }
    aimed.wasOpen = aimed.wasOpen || control.matches(OPEN);
    var sided = poppers()[0];
    sided = sided && sided.querySelector("[data-side]");
    var box = form.getBoundingClientRect();
    var rect = control.getBoundingClientRect();
    var isAbove = sided
      ? sided.getAttribute("data-side") === "top"
      : box.top >= window.innerHeight - box.bottom;
    var across = aimed.x - (rect.left + rect.width / 2);
    var down = isAbove ? box.top + lead - rect.top : box.bottom - rect.bottom;
    if (Math.abs(across) + Math.abs(down) < 1 || aimed.count >= MOST_AIMS)
      return;
    aimed.count += 1;
    aimed.across += across;
    aimed.down += down;
    control.style.transform =
      "translate(" + aimed.across + "px, " + aimed.down + "px)";
    if (aimed.wasOpen) window.dispatchEvent(new Event("resize"));
  };

  var aimAt = function (control, form, x) {
    release();
    if (typeof x !== "number") return;
    aimed = {
      control: control,
      x: x,
      across: 0,
      down: 0,
      count: 0,
      wasOpen: false,
    };
    control.style.transition = "none";
    aim(form);
  };

  var isOverlapped = function (rect) {
    return poppers().some(function (popper) {
      var other = popper.getBoundingClientRect();
      return (
        other.left < rect.right &&
        other.right > rect.left &&
        other.top < rect.bottom - 8 &&
        other.bottom > rect.top + 8
      );
    });
  };

  var isCovered = function (form, rect) {
    if (isOverlapped(rect)) return true;
    var line = lineUnder(form);
    if (line && line.matches(NEW) && poppers().length > 0) return true;
    return [0.15, 0.5, 0.85].every(function (share) {
      var top = document.elementFromPoint(
        rect.left + rect.width * share,
        rect.top + Math.min(rect.height, 48) / 2,
      );
      return top !== null && !form.contains(top) && !top.contains(form);
    });
  };

  var frameOf = function (form) {
    var rect = form.getBoundingClientRect();
    return {
      x: rect.left,
      y: rect.top,
      width: rect.width,
      height: rect.height,
      viewport: window.innerHeight,
    };
  };

  var isFocused = function (editor) {
    return document.activeElement === editor.view.dom;
  };

  var keepFocus = function (form, editor) {
    if (isFocused(editor)) isLeft = false;
    else if (performance.now() - leftAt < LEAVING) isLeft = true;
    var active = document.activeElement;
    var isIdle = !active || active === document.body || form.contains(active);
    if (!isWanted || isLeft || isFocused(editor) || !isIdle) return;
    if (form.querySelector(OPEN) || document.querySelector(LAYERS)) return;
    window.__bbVisionComposer.focus();
  };

  var read = function (form, editor) {
    var submit = form.querySelector(SUBMIT);
    var chip = form.querySelector(CHIP);
    var error = form.querySelector(
      MAIN + " > " + EXPANDED + " .text-destructive",
    );
    var attachments = readAttachments(form);
    var expanded = form.querySelector(ROW + " " + EXPANDED);
    var row = form.querySelector(ROW);
    var button = describe(submit, submitKind(submit));
    button.isBusy = submit.getAttribute("aria-busy") === "true";
    button.mode = modeOf(submit);
    button.hasOptions =
      form.querySelector(OPTIONS) !== null ||
      submit.closest('span[style*="touch-callout"]') !== null;
    return {
      path: location.pathname,
      isAway: false,
      frame: frameOf(form),
      placeholder: editor.view.dom.getAttribute("data-placeholder") || "",
      isCollapsed: !expanded || !isShown(expanded),
      isCompact: !window.matchMedia("(min-width: 768px)").matches,
      isCovered: isCovered(form, form.getBoundingClientRect()),
      isFocused: isFocused(editor),
      isLeft: isLeft,
      isSuggesting: form.querySelector(POPUP) !== null,
      suggestions: readSuggestions(form),
      isLocked: !editor.isEditable,
      isDisabled: row.closest("[inert]") !== null,
      controls: controlsOf(form).map(function (control) {
        var kind = kindOf(control);
        return kind === "model"
          ? describeModel(control)
          : describe(control, kind);
      }),
      submit: button,
      footer: readFooter(footerOf(form)),
      notices: readNotices(form),
      voice: readVoice(form),
      attachments: attachments,
      attachmentCount: chip
        ? Number((visibleText(chip).match(/\d+/) || [0])[0])
        : attachments.length,
      error: error ? visibleText(error) : null,
    };
  };

  var silence = function (form, footer) {
    var parts = all(form, MAIN + REPLACED).concat(footer || []);
    silenced.forEach(function (part) {
      if (!parts.includes(part)) part.removeAttribute("aria-hidden");
    });
    parts.forEach(function (part) {
      if (part.getAttribute("aria-hidden") !== "true")
        part.setAttribute("aria-hidden", "true");
    });
    silenced = parts;
  };

  var mark = function (form) {
    all(document, "[" + NATIVE + "]").forEach(function (other) {
      if (other !== form) other.removeAttribute(NATIVE);
    });
    var footer = footerOf(form);
    all(document, "[" + UNDER + "]").forEach(function (other) {
      if (other !== footer) other.removeAttribute(UNDER);
    });
    silence(form, footer);
    var suggestions = suggestionsOf(form);
    all(document, "[" + SUGGESTIONS + "]").forEach(function (other) {
      if (other !== suggestions) other.removeAttribute(SUGGESTIONS);
    });
    if (!form) return;
    if (suggestions && !suggestions.hasAttribute(SUGGESTIONS))
      suggestions.setAttribute(SUGGESTIONS, "");
    if (footer && !footer.hasAttribute(UNDER)) footer.setAttribute(UNDER, "");
    form.removeAttribute(OWN);
    var line = lineUnder(form);
    if (line) line.toggleAttribute(OWN, line !== footer);
    if (!form.hasAttribute(NATIVE)) form.setAttribute(NATIVE, "");
    applyHeight();
  };

  var applyHeight = function () {
    var root = document.documentElement;
    var wanted = height ? height + "px" : "";
    if (root.style.getPropertyValue(HEIGHT) !== wanted)
      root.style.setProperty(HEIGHT, wanted);
  };

  var hasOpenLayer = function (form) {
    return (
      form.closest(PRIMARY).querySelector(OPEN) !== null || poppers().length > 0
    );
  };

  var stayUnfolded = function (form) {
    if (!form || hasOpenLayer(form)) return;
    form.dispatchEvent(new FocusEvent("focusin", { bubbles: true }));
  };

  var unfold = function (form) {
    var expanded = form.querySelector(ROW + " " + EXPANDED);
    if (expanded && isShown(expanded)) return;
    if (form.hasAttribute("data-promptbox-voice-active")) return;
    if (hasOpenLayer(form)) return;
    var now = performance.now();
    if (unfolded === form && now - unfoldedAt < UNFOLDING) return;
    unfolded = form;
    unfoldedAt = now;
    stayUnfolded(form);
  };

  var report = function (state) {
    var json = JSON.stringify(state);
    if (json === last) return;
    last = json;
    lastState = state;
    post({ type: "composer", composer: state });
  };

  var giveUp = function () {
    missing = null;
    all(document, FORM).forEach(function (form) {
      if (!isShown(form)) return;
      form.setAttribute(OWN, "");
      var line = lineUnder(form);
      if (line) line.setAttribute(OWN, "");
    });
    report(null);
  };

  var isChangingThread = function () {
    return (
      lastState !== null &&
      lastState.path !== location.pathname &&
      /\/threads\/[^/]+$/.test(location.pathname) &&
      document.querySelector(PRIMARY) === null
    );
  };

  var waitForForm = function () {
    if (!isChangingThread()) {
      if (missing === null) missing = setTimeout(giveUp, PATIENCE);
      return;
    }
    if (missing === null) missing = setTimeout(giveUp, CHANGING);
    report(Object.assign({}, lastState, { isAway: true }));
  };

  var takeAsks = function (isTaken) {
    all(document, PRIMARY).forEach(function (shell) {
      var hasForm = shell.querySelector(":scope" + PLUGIN_ASK) !== null;
      var asks = hasForm || shell.querySelector(within(":scope ")) !== null;
      var isOurs = takesForms || !hasForm;
      var slot = shell.querySelector("[data-follow-up-composer]");
      var isShowing = isTaken && asks && isOurs && slot !== null;
      if (shell.hasAttribute(ASKS) !== isShowing)
        shell.toggleAttribute(ASKS, isShowing);
      if (!slot) return;
      if (isShowing && slot.hidden)
        slot.style.setProperty("display", "block", "important");
      else if (slot.style.display) slot.style.removeProperty("display");
    });
  };

  var look = function () {
    isDue = false;
    takeAsks(isAsking);
    var form = find();
    var editor = editorOf(form);
    var state = null;
    if (editor && isUnderstood(form)) {
      mark(form);
      unfold(form);
      track(editor);
      keepFocus(form, editor);
      aim(form);
      state = read(form, editor);
    } else {
      takeAsks(false);
      mark(null);
      track(null);
    }
    if (JSON.stringify(state && state.frame) !== lastFrame) startWatch();
    if (state) {
      clearTimeout(missing);
      missing = null;
      report(state);
    } else {
      waitForForm();
    }
  };

  var watch = function () {
    var form = find();
    var frame = JSON.stringify(form && frameOf(form));
    var now = performance.now();
    if (frame !== lastFrame) {
      lastFrame = frame;
      changedAt = now;
      look();
    }
    if (now - changedAt < SETTLED && now - watchedSince < LONGEST_WATCH)
      requestAnimationFrame(watch);
    else isWatching = false;
  };

  function startWatch() {
    if (isWatching) return;
    isWatching = true;
    watchedSince = changedAt = performance.now();
    requestAnimationFrame(watch);
  }

  function lookSoon() {
    if (isDue) return;
    isDue = true;
    setTimeout(look, 60);
  }

  var lookClosely = function () {
    startWatch();
    lookSoon();
  };

  var newlineBetween = function (before, after) {
    if (!before) return "";
    var isQuote = before.type.name === "blockquote";
    return isQuote && after.type.name !== "blockquote" ? "\n\n" : "\n";
  };

  var flatten = function (editor) {
    var parts = [];
    var points = [];
    var offset = 0;
    var add = function (text, position, size) {
      if (!text) return;
      if (size > 0)
        points.push({
          offset: offset,
          length: text.length,
          position: position,
          size: size,
        });
      offset += text.length;
      var previous = parts[parts.length - 1];
      if (previous && previous.text !== undefined) previous.text += text;
      else parts.push({ text: text });
    };
    var stop = function (position) {
      points.push({ offset: offset, length: 0, position: position, size: 0 });
    };
    var addMention = function (node, position) {
      var shown = editor.view.nodeDOM(position);
      var label = shown ? (shown.textContent || "").trim() : "";
      points.push({ offset: offset, length: 1, position: position, size: 1 });
      offset += 1;
      parts.push({
        mention: JSON.stringify(node.toJSON()),
        label: label || node.attrs.serializedText || "@",
      });
    };
    var addInline = function (node, position, prefix) {
      if (node.isText) {
        add(node.text, position, node.nodeSize);
      } else if (node.type.name === "hardBreak") {
        add("\n", position, 1);
        add(prefix, position + 1, 0);
      } else if (node.type.name === "mention") {
        addMention(node, position);
      }
    };
    var addBlocks = function (parent, start, prefix) {
      var before = null;
      parent.forEach(function (block, at) {
        var position = start + at;
        add(newlineBetween(before, block), position, 0);
        if (block.type.name === "blockquote") {
          addBlocks(block, position + 1, prefix + QUOTE);
        } else {
          add(prefix, position + 1, 0);
          stop(position + 1);
          block.forEach(function (node, inside) {
            addInline(node, position + 1 + inside, prefix);
          });
          stop(position + 1 + block.content.size);
        }
        before = block;
      });
    };
    addBlocks(editor.state.doc, 0, "");
    return { parts: parts, points: points };
  };

  var positionAt = function (points, offset) {
    var found = points[0];
    points.forEach(function (point) {
      if (point.offset <= offset) found = point;
    });
    if (!found) return 1;
    return found.position + Math.min(offset - found.offset, found.size);
  };

  var offsetAt = function (points, position) {
    var found = points[0];
    points.forEach(function (point) {
      if (point.position <= position) found = point;
    });
    if (!found) return 0;
    return found.offset + Math.min(position - found.position, found.length);
  };

  var linesOf = function (parts) {
    var lines = [[]];
    parts.forEach(function (part) {
      if (part.mention !== undefined) {
        lines[lines.length - 1].push(JSON.parse(part.mention));
        return;
      }
      part.text.split("\n").forEach(function (text, index) {
        if (index > 0) lines.push([]);
        if (text) lines[lines.length - 1].push({ type: "text", text: text });
      });
    });
    return lines;
  };

  var isQuoted = function (line) {
    var text = line[0] && line[0].text;
    return text !== undefined && (text === ">" || text.indexOf(QUOTE) === 0);
  };

  var unquoted = function (line) {
    var rest = line[0].text.slice(QUOTE.length);
    return (rest ? [{ type: "text", text: rest }] : []).concat(line.slice(1));
  };

  var paragraph = function (lines) {
    var content = [];
    lines.forEach(function (line, index) {
      if (index > 0) content.push({ type: "hardBreak" });
      content = content.concat(line);
    });
    return { type: "paragraph", content: content };
  };

  var build = function (parts) {
    var lines = linesOf(parts);
    var blocks = [];
    var index = 0;
    while (index < lines.length) {
      var isQuote = isQuoted(lines[index]);
      var end = index;
      while (end < lines.length && isQuoted(lines[end]) === isQuote) end += 1;
      var group = lines.slice(index, end);
      if (isQuote) {
        blocks.push({
          type: "blockquote",
          content: [paragraph(group.map(unquoted))],
        });
        if (
          end + 1 < lines.length &&
          !lines[end].length &&
          !isQuoted(lines[end + 1])
        )
          end += 1;
      } else {
        blocks.push(paragraph(group));
      }
      index = end;
    }
    return { type: "doc", content: blocks };
  };

  var comparable = function (parts) {
    return JSON.stringify(
      parts.map(function (part) {
        return part.mention || part.text.replace(/[ \t]+(?=\n|$)/g, "");
      }),
    );
  };

  var pushDraft = function () {
    var draft = flatten(tracked);
    var selection = tracked.state.selection;
    known = comparable(draft.parts);
    version += 1;
    post({
      type: "draft",
      draft: {
        version: version,
        parts: draft.parts,
        from: offsetAt(draft.points, selection.from),
        to: offsetAt(draft.points, selection.to),
      },
    });
  };

  var onTransaction = function (event) {
    if (isApplying || event.editor !== tracked) return;
    if (!event.transaction.docChanged) return;
    if (comparable(flatten(tracked).parts) !== known) pushDraft();
    lookSoon();
  };

  var applying = function (change) {
    isApplying = true;
    try {
      change();
    } finally {
      isApplying = false;
    }
  };

  var selectIn = function (editor, points, from, to) {
    editor.commands.setTextSelection({
      from: positionAt(points, from),
      to: positionAt(points, to),
    });
  };

  var continueAtEnd = function (editor) {
    var draft = flatten(editor);
    if (!draft.parts.length) return;
    var end = offsetAt(draft.points, editor.state.doc.content.size);
    applying(function () {
      selectIn(editor, draft.points, end, end);
    });
  };

  function track(editor) {
    if (editor === tracked) return;
    if (tracked) tracked.off("transaction", onTransaction);
    tracked = editor;
    if (!editor) return;
    continueAtEnd(editor);
    editor.on("transaction", onTransaction);
    pushDraft();
  }

  var replaceWith = function (editor, parts) {
    var current = editor.state.doc;
    var next = editor.schema.nodeFromJSON(build(parts));
    var start = current.content.findDiffStart(next.content);
    if (start === null) return;
    var end = current.content.findDiffEnd(next.content);
    var overlap = Math.max(0, start - Math.min(end.a, end.b));
    var change = editor.state.tr.replace(
      start,
      end.a + overlap,
      next.slice(start, end.b + overlap),
    );
    if (!change.doc.eq(next))
      change = editor.state.tr.replaceWith(
        0,
        current.content.size,
        next.content,
      );
    editor.view.dispatch(change);
  };

  var wait = function (milliseconds) {
    return new Promise(function (resolve) {
      setTimeout(resolve, milliseconds);
    });
  };

  var press = function (control) {
    return window.__bbVisionToolbar.press(control);
  };

  var until = async function (find, patience) {
    var since = performance.now();
    for (;;) {
      var found = find();
      if (found || performance.now() - since > patience) return found || null;
      await wait(30);
    }
  };

  var readyToSend = function () {
    return until(function () {
      var form = find();
      var button = form && form.querySelector(SUBMIT);
      return button && button.type === "submit" && !button.disabled && button;
    }, 1000);
  };

  var schedule = async function () {
    var failed = "bb didn't offer to send this later.";
    if (!(await readyToSend())) return failed;
    window.__bbVisionComposer.openOptions();
    var item = await until(function () {
      return all(document, "[role^=menuitem]").find(function (candidate) {
        return candidate.textContent.trim().indexOf(LATER) === 0;
      });
    }, 2000);
    if (!item) return failed;
    item.click();
    var dialogs = window.__bbVisionDialogs;
    var form = await until(function () {
      var dialog = dialogs.reserved();
      return dialog && dialog.querySelector("form");
    }, 2000);
    if (!form) return failed;
    var alertOf = function () {
      var alert = form.querySelector("[role=alert]");
      return alert && alert.textContent.trim();
    };
    var button = form.querySelector("button[type=submit]");
    await until(function () {
      return !button.disabled || alertOf();
    }, 1000);
    if (!button.disabled) button.click();
    await until(function () {
      return dialogs.reserved() === null || alertOf();
    }, 15000);
    if (dialogs.reserved() === null) return null;
    var problem = alertOf() || "bb didn't answer.";
    form.querySelector("button[type=button]").click();
    await until(function () {
      return dialogs.reserved() === null;
    }, 1000);
    return problem;
  };

  var hear = function (element, action, name, bubbling) {
    var isHeard = false;
    var listen = function () {
      isHeard = true;
    };
    document.addEventListener(bubbling, listen, true);
    action();
    document.removeEventListener(bubbling, listen, true);
    if (isHeard) return;
    element.dispatchEvent(new FocusEvent(name));
    element.dispatchEvent(new FocusEvent(bubbling, { bubbles: true }));
  };

  window.__bbVisionComposer = {
    work: WORK_CARDS,
    takeAsks: function (isTaken, hasForms) {
      isAsking = isTaken;
      clearTimeout(formLeaving);
      if (hasForms || !takesForms) takesForms = hasForms === true;
      else
        formLeaving = setTimeout(function () {
          takesForms = false;
          look();
        }, CATCHING_UP);
      look();
    },
    takeWork: function (isTaken) {
      document.documentElement.toggleAttribute(WORK, isTaken);
      lookClosely();
    },
    setHeight: function (value, above) {
      height = Math.round(value * 2) / 2;
      lead = above || 0;
      applyHeight();
      look();
      lookClosely();
    },
    edit: function (edit) {
      if (!tracked || tracked.isDestroyed) return;
      if (edit.version !== version) {
        pushDraft();
        return;
      }
      applying(function () {
        replaceWith(tracked, edit.parts);
        selectIn(tracked, flatten(tracked).points, edit.from, edit.to);
      });
      var result = comparable(flatten(tracked).parts);
      if (result !== comparable(edit.parts)) pushDraft();
      else known = result;
      lookSoon();
    },
    select: function (from, to) {
      if (!tracked || tracked.isDestroyed) return;
      applying(function () {
        selectIn(tracked, flatten(tracked).points, from, to);
      });
      lookSoon();
    },
    focus: function () {
      isWanted = true;
      if (!tracked || tracked.isDestroyed) return;
      var element = tracked.view.dom;
      hear(
        element,
        function () {
          element.focus({ preventScroll: true });
        },
        "focus",
        "focusin",
      );
      lookSoon();
    },
    blur: function () {
      isWanted = false;
      if (!tracked || tracked.isDestroyed) return;
      var element = tracked.view.dom;
      hear(
        element,
        function () {
          element.blur();
        },
        "blur",
        "focusout",
      );
      stayUnfolded(find());
      lookSoon();
    },
    refocus: function () {
      var element = document.activeElement;
      if (!element || element === document.body) return;
      element.blur();
      element.focus({ preventScroll: true });
    },
    press: async function (id, x) {
      var control =
        pressable(id) ||
        (openers.has(id) &&
          (await until(function () {
            return pressable(id);
          }, UNFOLDING)));
      if (!control) return;
      aimAt(control, find(), x);
      press(control);
      lookSoon();
    },
    choose: function (id, value) {
      var control = pressable(id);
      if (control) window.__bbVisionMenus.pick(control, value);
      lookSoon();
    },
    submit: async function (isOtherWay) {
      var button = await readyToSend();
      if (!button) return false;
      if (isOtherWay) window.__bbVisionComposer.key("Enter", { metaKey: true });
      else button.click();
      lookSoon();
      return true;
    },
    sendLater: async function (date, time) {
      var menus = window.__bbVisionMenus;
      var dialogs = window.__bbVisionDialogs;
      var before = localStorage.getItem(SELECTION);
      localStorage.setItem(
        SELECTION,
        JSON.stringify({ optionId: "custom", date: date, time: time }),
      );
      menus.keepUnseen(true);
      dialogs.reserve(LATER);
      try {
        return await schedule();
      } finally {
        menus.keepUnseen(false);
        dialogs.reserve(null);
        if (before === null) localStorage.removeItem(SELECTION);
        else localStorage.setItem(SELECTION, before);
        lookSoon();
      }
    },
    openOptions: function () {
      var form = find();
      var button = form && form.querySelector(OPTIONS);
      if (button) {
        press(button);
        return;
      }
      var submit = form && form.querySelector(SUBMIT);
      if (!submit) return;
      submit.dispatchEvent(
        new MouseEvent("contextmenu", { bubbles: true, cancelable: true }),
      );
    },
    suggest: function (id) {
      var popup = suggestionsOf(find());
      var row = suggestedBy(popup).find(function (button) {
        return ids.get(button) === id;
      });
      if (row)
        row.dispatchEvent(
          new MouseEvent("mousedown", { bubbles: true, cancelable: true }),
        );
      lookSoon();
    },
    key: function (key, modifiers) {
      if (!tracked || tracked.isDestroyed) return;
      if (key === "Escape") leftAt = performance.now();
      tracked.view.dom.dispatchEvent(
        new KeyboardEvent(
          "keydown",
          Object.assign(
            {
              key: key,
              code: /^[a-z]$/i.test(key) ? "Key" + key.toUpperCase() : key,
              bubbles: true,
              cancelable: true,
            },
            modifiers,
          ),
        ),
      );
      lookSoon();
    },
    addPiece: function (id, data) {
      var bytes = Uint8Array.fromBase64
        ? Uint8Array.fromBase64(data)
        : Uint8Array.from(atob(data), function (character) {
            return character.charCodeAt(0);
          });
      if (!pieces.has(id)) pieces.set(id, []);
      pieces.get(id).push(bytes);
    },
    attach: function (id, name, type) {
      var parts = pieces.get(id) || [];
      pieces.delete(id);
      var form = find();
      var input = form && form.querySelector("input[type=file]");
      if (!input) return;
      var transfer = new DataTransfer();
      transfer.items.add(new File(parts, name, { type: type }));
      input.files = transfer.files;
      input.dispatchEvent(new Event("change", { bubbles: true }));
      lookSoon();
    },
    openAttachment: function (id) {
      var form = find();
      var removal = all(form, "button").find(function (button) {
        return ids.get(button) === id;
      });
      var preview = removal && removal.parentElement.querySelector("button");
      if (preview && preview !== removal) preview.click();
    },
  };

  var box = ":root[" + UNSEEN_BOX + "] " + FORM + ":not([" + OWN + "])";
  document.documentElement.setAttribute(UNSEEN_BOX, "");
  var style = document.createElement("style");
  style.textContent =
    box +
    " { height: var(" +
    HEIGHT +
    ") !important; min-height: 0 !important; overflow: clip !important;" +
    " background: transparent !important; border-color: transparent !important;" +
    " box-shadow: none !important; transition: none !important; } " +
    box +
    " " +
    MAIN +
    REPLACED +
    ", :root[" +
    UNSEEN_BOX +
    "] " +
    PRIMARY +
    " :is(" +
    FOOTER +
    "):not([" +
    OWN +
    "]), [" +
    UNDER +
    "] { opacity: 0 !important; pointer-events: none !important; } " +
    "[" +
    UNDER +
    "] { position: absolute !important; inset: auto 0 0 !important;" +
    " margin: 0 !important; transition: none !important; } [" +
    UNDER +
    "], [" +
    UNDER +
    "] > * { overflow: visible !important; } :has(> [" +
    UNDER +
    "]) { position: relative !important; } " +
    within(PRIMARY + "[" + ASKS + "] ") +
    ", " +
    PRIMARY +
    "[" +
    ASKS +
    "]" +
    PLUGIN_ASK +
    ", [" +
    WORK +
    "] " +
    PRIMARY +
    ":is([" +
    ASKS +
    "], :has([" +
    NATIVE +
    "])) " +
    WORK_CARDS +
    " { display: none !important; } " +
    HOME +
    ":has([" +
    NATIVE +
    "]) " +
    RECENT +
    " { display: none !important; } [" +
    SUGGESTIONS +
    "] { position: fixed !important; inset: 0 auto auto 0 !important;" +
    " width: 100%; height: 1px; overflow: hidden; opacity: 0 !important;" +
    " pointer-events: none !important; } [" +
    SUGGESTIONS +
    "] > *, [" +
    SUGGESTIONS +
    "] > * > * { max-height: none !important; }";
  document.documentElement.appendChild(style);

  new MutationObserver(lookSoon).observe(document, {
    attributes: true,
    attributeFilter: [
      "aria-busy",
      "aria-expanded",
      "aria-label",
      "aria-pressed",
      "contenteditable",
      "data-follow-up-composer-footer-visible",
      "data-placeholder",
      "data-promptbox-voice-active",
      "data-state",
      "disabled",
      "hidden",
      "inert",
    ],
    characterData: true,
    childList: true,
    subtree: true,
  });
  document.addEventListener(
    "pointerdown",
    function (event) {
      var target = event.target;
      if (!event.isTrusted || !(target instanceof Element)) return;
      if (target.closest(FORM + ", " + LAYERS)) return;
      leftAt = performance.now();
      lookSoon();
    },
    true,
  );
  window.addEventListener("resize", lookClosely);
  document.addEventListener("focusin", lookClosely, true);
  document.addEventListener("focusout", lookClosely, true);
  document.addEventListener("scroll", lookSoon, {
    capture: true,
    passive: true,
  });
  document.addEventListener("transitionend", lookSoon, true);
  setInterval(function () {
    var form = find();
    if (JSON.stringify(form && frameOf(form)) !== lastFrame) startWatch();
  }, CHECK);
  lookSoon();
}
