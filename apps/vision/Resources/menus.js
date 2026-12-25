function installMenus() {
  if (window.__bbVisionMenus) return;

  var HIDDEN = "data-bb-vision-menu";
  var WRAPPER = "[data-radix-popper-content-wrapper]";
  var SHEET = "[data-persistent-drawer-content]";
  var BACKDROP = "[data-persistent-drawer-backdrop]";
  var HANDLE = "[data-persistent-drawer-handle]";
  var PLACEHOLDER = "data-responsive-drawer-placeholder";
  var ITEM = "[role^=menuitem], [cmdk-item]";
  var COMMAND = "[cmdk-root]";
  var LIST = "[cmdk-list]";
  var SEARCH = "[cmdk-input], [role=combobox]";
  var HEADING = "[cmdk-group-heading]";
  var UNSEEN = "[cmdk-label], [hidden]";
  var SKIPPED = ".sr-only, svg, kbd, [aria-hidden=true], [data-icon-root]";
  var CUSTOM =
    "input, textarea, select, iframe, canvas, video, [contenteditable=true]," +
    " [role=slider], [role=switch], [role=listbox], [role=combobox]," +
    " button:not([role^=menuitem])";

  var RULE = "[role=separator], hr";

  var MODELS = ".model-picker-body";
  var SETTINGS = ".model-picker-settings";
  var CONTENTS = [COMMAND, MODELS, ITEM].join();
  var LOADING = "[" + PLACEHOLDER + "], [role=status][aria-label^=Loading]";
  var LOGO = "[data-provider-logo]";
  var FURTHER = "[aria-haspopup=menu]";
  var EXPANDED = "[aria-expanded=true]";
  var SLIDER = "input[type=range]";
  var BACK = '[aria-label="Back to models"], [aria-label="Exit handoff"]';
  var LOGO_SIZE = 96;
  var SEARCHED_FROM = 6;

  var LONGEST_SUBTITLE = 60;

  var active = null;
  var tokens = 0;
  var ids = new WeakMap();
  var nextId = 0;
  var pointer = { x: 0, y: 0 };
  var pressed = null;
  var pending = null;
  var wish = null;
  var logos = new Set();
  var listing = null;

  var post = function (message) {
    window.webkit.messageHandlers.bbMenus.postMessage(JSON.stringify(message));
  };

  var wait = function (milliseconds) {
    return new Promise(function (resolve) {
      setTimeout(resolve, milliseconds);
    });
  };

  var all = function (element, selector) {
    return Array.from(element.querySelectorAll(selector));
  };

  var idOf = function (element) {
    if (!ids.has(element)) ids.set(element, "i" + String(nextId++));
    return ids.get(element);
  };

  var isOpen = function (menu) {
    return menu.isConnected && menu.getAttribute("data-state") !== "closed";
  };

  var isLoading = function (panel) {
    return !panel.querySelector(CONTENTS) && !!panel.querySelector(LOADING);
  };

  var blockOf = function (node, item) {
    var element = node.parentElement;
    while (element !== item && getComputedStyle(element).display === "inline")
      element = element.parentElement;
    return element;
  };

  var texts = function (item) {
    var walker = document.createTreeWalker(item, NodeFilter.SHOW_TEXT);
    var blocks = [];
    while (walker.nextNode()) {
      var node = walker.currentNode;
      var skipped = node.parentElement.closest(SKIPPED);
      if (!node.data.trim() || (skipped && item.contains(skipped))) continue;
      var block = blockOf(node, item);
      var last = blocks[blocks.length - 1];
      var isApart = parseFloat(getComputedStyle(node.parentElement).marginLeft);
      if (last && last.block === block)
        last.text += (isApart > 0 ? " " : "") + node.data;
      else blocks.push({ block: block, text: node.data });
    }
    return blocks.map(function (entry) {
      return entry.text.replace(/\s+/g, " ").trim();
    });
  };

  var readItem = function (item) {
    var lines = texts(item);
    var icon = null;
    var checked = item.hasAttribute("aria-checked")
      ? item.getAttribute("aria-checked") === "true"
      : null;
    if (item.getAttribute("aria-current") === "true") checked = true;
    var disabled = item.getAttribute("data-disabled");
    item.querySelectorAll("[data-icon]").forEach(function (element) {
      var name = element.getAttribute("data-icon");
      if (name === "Check") {
        var style = getComputedStyle(element);
        if (checked === null)
          checked = style.opacity !== "0" && style.visibility !== "hidden";
      } else if (!/^Chevron/.test(name) && icon === null) icon = name;
    });
    return {
      id: idOf(item),
      title: lines[0] || item.getAttribute("aria-label") || "",
      subtitle: lines.slice(1).join(" · ") || null,
      icon: icon,
      checked: checked,
      disabled:
        (disabled !== null && disabled !== "false") ||
        item.disabled === true ||
        item.getAttribute("aria-disabled") === "true",
      destructive: /(^|\s)text-destructive(\s|$)/.test(item.className),
      submenu: item.getAttribute("aria-haspopup") === "menu",
      logo: null,
      isSwitch: false,
    };
  };

  var triggerOf = function (menu) {
    if (menu.matches(SHEET)) return pressed;
    var label = menu.getAttribute("aria-labelledby");
    if (label) return document.getElementById(label);
    return menu.id
      ? document.querySelector('[aria-controls="' + CSS.escape(menu.id) + '"]')
      : null;
  };

  var titleOf = function (menu) {
    var trigger = triggerOf(menu);
    var heading = menu.matches(SHEET) && menu.querySelector("h2");
    return (
      (heading && heading.textContent.trim()) ||
      menu.getAttribute("aria-label") ||
      (trigger && trigger.getAttribute("aria-label")) ||
      null
    );
  };

  var drawLogo = function (url) {
    if (logos.has(url)) return;
    logos.add(url);
    var image = new Image();
    image.onload = function () {
      var canvas = document.createElement("canvas");
      canvas.width = canvas.height = LOGO_SIZE;
      var scale = Math.min(LOGO_SIZE / image.width, LOGO_SIZE / image.height);
      var width = image.width * scale;
      var height = image.height * scale;
      canvas
        .getContext("2d")
        .drawImage(
          image,
          (LOGO_SIZE - width) / 2,
          (LOGO_SIZE - height) / 2,
          width,
          height,
        );
      post({ type: "logo", name: url, data: canvas.toDataURL().split(",")[1] });
    };
    image.onerror = function () {
      logos.delete(url);
    };
    image.src = url;
  };

  var readProvider = function (tab) {
    var item = readItem(tab);
    var logo = tab.querySelector(LOGO);
    item.title = tab.getAttribute("title") || item.title;
    item.checked = tab.getAttribute("aria-pressed") === "true";
    if (logo) {
      item.logo = logo.getAttribute("data-provider-logo");
      drawLogo(item.logo);
    }
    return item;
  };

  var readModel = function (button) {
    var item = readItem(button);
    if (item.disabled && button.title) item.subtitle = button.title;
    if (!item.submenu && button.hasAttribute("aria-expanded"))
      item.checked = null;
    return item;
  };

  var readSetting = function (control) {
    var item = readItem(control);
    var label = control.getAttribute("aria-label");
    if (control.matches("[role=switch]")) {
      var row = control.parentElement;
      var words = texts(row)[0] || "";
      var icon = row.querySelector("[data-icon]");
      item.isSwitch = true;
      item.title = label || words;
      item.subtitle =
        (label &&
          words.startsWith(label) &&
          words.slice(label.length).trim()) ||
        row.title ||
        null;
      item.icon = icon && icon.getAttribute("data-icon");
    } else if (label && label.startsWith(item.title + " ")) {
      item.submenu = true;
      item.icon = "Brain";
    }
    return item;
  };

  var readSlider = function (control) {
    var beside = control.parentElement.parentElement;
    return {
      title: control.getAttribute("aria-label") || "",
      style: "slider",
      items: all(beside, "button[aria-pressed]").map(function (button) {
        var item = readItem(button);
        item.title = button.title || button.textContent.trim();
        item.checked = button.getAttribute("aria-pressed") === "true";
        return item;
      }),
      slider: {
        id: idOf(control),
        value: control.valueAsNumber,
        maximum: Number(control.max),
        text: control.getAttribute("aria-valuetext") || "",
        isDisabled: control.disabled,
      },
    };
  };

  var furtherOf = function (menu) {
    if (!menu.querySelector(FURTHER + EXPANDED)) return null;
    return (
      Array.from(document.querySelectorAll(WRAPPER + " > [role=dialog]")).find(
        function (panel) {
          return panel !== menu && isOpen(panel);
        },
      ) || null
    );
  };

  var levelOf = function (title, isFurther, search, sections) {
    return {
      title: title,
      search: search,
      isList: true,
      isFurther: isFurther,
      sections: sections.filter(function (section) {
        return section.items.length > 0 || section.title !== null;
      }),
    };
  };

  var readModels = function (menu) {
    var body = menu.querySelector(MODELS);
    var further = furtherOf(menu);
    var back = menu.querySelector(BACK);
    if (further)
      return levelOf(texts(menu.querySelector(FURTHER))[0], true, null, [
        { title: null, items: all(further, "button").map(readModel) },
      ]);
    if (body.hidden)
      return levelOf(texts(back)[0], true, null, [
        {
          title: null,
          items: all(body.parentElement, "[role=radio]")
            .filter(function (choice) {
              return !body.contains(choice);
            })
            .map(readItem),
        },
      ]);

    var list = body.firstElementChild;
    var models = { title: "Model", items: [] };
    var hints = [];
    Array.from(list.children).forEach(function (part) {
      if (part.matches("button")) models.items.push(readModel(part));
      else if (part.matches("[role=status]"))
        hints.push(part.getAttribute("aria-label"));
      else if (texts(part).join() !== models.title)
        hints.push(texts(part).join(" "));
    });
    var links = all(list, "a").map(readItem);

    var settings = [{ title: null, style: "settings", items: [] }];
    all(
      body,
      SETTINGS +
        " > * > button, " +
        SETTINGS +
        " [role=status], " +
        SETTINGS +
        " [role=switch], " +
        SETTINGS +
        " [role=radiogroup], " +
        SETTINGS +
        " " +
        SLIDER,
    ).forEach(function (control) {
      var last = settings[settings.length - 1];
      var label = control.getAttribute("aria-label");
      if (control.matches(SLIDER))
        settings.push(readSlider(control), {
          title: null,
          style: "settings",
          items: [],
        });
      else if (control.matches("[role=radiogroup]"))
        settings.push(
          {
            title: label,
            style: "menu",
            items: all(control, "[role=radio]").map(readItem),
          },
          { title: null, style: "settings", items: [] },
        );
      else if (control.matches("[role=status]")) last.title = label;
      else last.items.push(readSetting(control));
    });

    var search = menu.querySelector(SEARCH);
    var isLong =
      models.items.length >= SEARCHED_FROM ||
      list.querySelector("[aria-expanded]") !== null;
    return levelOf(
      back ? texts(back.parentElement)[0] : models.title,
      back !== null,
      search && (search.value !== "" || isLong) ? search.placeholder : null,
      [
        {
          title: null,
          style: "tabs",
          items: all(menu, '[aria-label="Providers"] > button').map(
            readProvider,
          ),
        },
        models,
      ].concat(
        hints.map(function (hint) {
          return { title: hint, items: [] };
        }),
        [{ title: null, items: links }],
        settings,
      ),
    );
  };

  var read = function (menu) {
    if (menu.querySelector(MODELS)) return readModels(menu);
    var sections = [{ title: null, items: [] }];
    var isCustom = false;
    var isList = menu.querySelector(COMMAND) !== null;
    var hasSubmenu = false;
    var search = null;
    var visit = function (element) {
      if (isCustom || element.matches([WRAPPER, HANDLE, UNSEEN].join())) return;
      if (element.matches(SEARCH)) {
        search = element.getAttribute("placeholder") || "";
      } else if (element.matches(HEADING)) {
        sections.push({ title: element.textContent.trim(), items: [] });
      } else if (element.matches(ITEM)) {
        var item = readItem(element);
        if (item.subtitle !== null && item.subtitle.length > LONGEST_SUBTITLE)
          isList = true;
        if (item.submenu) hasSubmenu = true;
        if (!item.title || element.querySelector(CUSTOM)) isCustom = true;
        else sections[sections.length - 1].items.push(item);
      } else if (element.matches(CUSTOM) && !element.matches(LIST)) {
        isCustom = true;
      } else if (element.matches(RULE)) {
        sections.push({ title: null, items: [] });
      } else if (element.matches(SKIPPED)) {
        return;
      } else if (element.querySelector(ITEM + ", " + RULE + ", " + CUSTOM)) {
        Array.prototype.forEach.call(element.children, visit);
      } else {
        var title = texts(element).join(" ");
        if (title) sections.push({ title: title, items: [] });
      }
    };
    Array.prototype.forEach.call(menu.children, visit);
    sections = sections.filter(function (section) {
      return section.title !== null || section.items.length > 0;
    });
    var hasItems = sections.some(function (section) {
      return section.items.length > 0;
    });
    if (isCustom || (isList && hasSubmenu)) return null;
    if (!hasItems && search === null) return null;
    return {
      title: titleOf(menu),
      search: search,
      isList: isList,
      isFurther: false,
      sections: sections,
    };
  };

  var anchorOf = function (menu) {
    var trigger = triggerOf(menu);
    var rect = trigger && trigger.getBoundingClientRect();
    if (rect && rect.width > 0 && rect.height > 0)
      return {
        x: rect.left,
        y: rect.top,
        width: rect.width,
        height: rect.height,
      };
    return { x: pointer.x, y: pointer.y, width: 1, height: 1 };
  };

  var release = function (session) {
    if (session.observer) session.observer.disconnect();
    if (active === session) active = null;
  };

  var reveal = function (session) {
    release(session);
    session.wrappers.forEach(function (wrapper) {
      wrapper.removeAttribute(HIDDEN);
    });
  };

  var refresh = function (session) {
    session.isRefreshing = false;
    if (active !== session) return;
    if (!isOpen(session.menu)) {
      release(session);
      post({ type: "close", token: session.token });
      return;
    }
    var menu = read(session.menu);
    var json = JSON.stringify(menu);
    if (json === session.json) return;
    session.json = json;
    if (menu) post({ type: "update", token: session.token, menu: menu });
    else {
      reveal(session);
      post({ type: "close", token: session.token });
    }
  };

  var observe = function (session, element) {
    session.observer.observe(element, {
      attributes: true,
      attributeFilter: [
        "data-state",
        "data-disabled",
        "aria-checked",
        "aria-current",
        "aria-expanded",
        "aria-pressed",
        "aria-valuetext",
        "class",
        "disabled",
      ],
      characterData: true,
      childList: true,
      subtree: true,
    });
  };

  var take = function (wrappers, menu) {
    var wanted = wish;
    wish = null;
    var item = all(menu, ITEM).find(function (candidate) {
      return (
        candidate.getAttribute("data-value") === wanted.label ||
        candidate.textContent.trim() === wanted.label
      );
    });
    wanted.done(Boolean(item));
    if (!item) return false;
    wrappers.forEach(function (wrapper) {
      wrapper.setAttribute(HIDDEN, "");
    });
    item.click();
    return true;
  };

  var show = function (wrappers, menu) {
    if (wish && take(wrappers, menu)) return;
    var contents = read(menu);
    if (listing) {
      var done = listing;
      listing = null;
      wrappers.forEach(function (wrapper) {
        wrapper.setAttribute(HIDDEN, "");
      });
      close({ menu: menu, wrappers: wrappers, observer: null }).then(
        function () {
          done(contents);
        },
      );
      return;
    }
    if (!contents) return;
    if (active) release(active);
    wrappers.forEach(function (wrapper) {
      wrapper.setAttribute(HIDDEN, "");
    });
    var session = {
      token: ++tokens,
      wrappers: wrappers,
      menu: menu,
      isList: contents.isList,
      staysOpen: menu.querySelector(COMMAND + ", " + MODELS) !== null,
      items: menu.querySelector(MODELS) ? "a, button" : ITEM,
      json: JSON.stringify(contents),
      isRefreshing: false,
    };
    session.observer = new MutationObserver(function () {
      if (session.isRefreshing) return;
      session.isRefreshing = true;
      setTimeout(function () {
        refresh(session);
      }, 30);
    });
    observe(session, menu);
    active = session;
    post({
      type: "open",
      token: session.token,
      anchor: anchorOf(menu),
      menu: contents,
    });
  };

  var appear = function (wrapper, menu) {
    var trigger = triggerOf(menu);
    if (!trigger || !trigger.closest("[role=menu]")) {
      show([wrapper], menu);
      return;
    }
    var isHeld =
      active &&
      active.wrappers.some(function (parent) {
        return parent.contains(trigger);
      });
    if (!isHeld) return;
    wrapper.setAttribute(HIDDEN, "");
    active.wrappers.push(wrapper);
  };

  var rise = function (sheet) {
    if (!isOpen(sheet) || (active && active.menu === sheet)) return;
    var backdrop = sheet.previousElementSibling;
    var parts =
      backdrop && backdrop.matches(BACKDROP) ? [backdrop, sheet] : [sheet];
    var isPending = isLoading(sheet);
    pending = isPending ? sheet : null;
    parts.forEach(function (part) {
      part.toggleAttribute(HIDDEN, isPending);
    });
    if (!isPending) show(parts, sheet);
  };

  var arrive = function (wrapper) {
    if (isLoading(wrapper)) {
      wrapper.setAttribute(HIDDEN, "");
      var loading = new MutationObserver(function () {
        if (isLoading(wrapper)) return;
        loading.disconnect();
        wrapper.removeAttribute(HIDDEN);
        if (wrapper.isConnected) arrive(wrapper);
      });
      loading.observe(wrapper, { childList: true, subtree: true });
      return;
    }
    var menu =
      wrapper.querySelector("[role=menu]") ||
      (wrapper.querySelector(COMMAND + ", " + MODELS) &&
        wrapper.querySelector("[role=dialog]"));
    if (menu) appear(wrapper, menu);
    else if (active && wrapper.contains(furtherOf(active.menu))) {
      wrapper.setAttribute(HIDDEN, "");
      active.wrappers.push(wrapper);
      observe(active, wrapper);
      refresh(active);
    }
  };

  var isSamePage = function (session) {
    var contents = read(session.menu);
    return (
      contents !== null &&
      contents.sections.some(function (section) {
        return section.items.some(function (item) {
          return session.json.indexOf('"' + item.id + '"') >= 0;
        });
      })
    );
  };

  var goBack = function (menu) {
    var further = furtherOf(menu);
    var back = menu.querySelector(BACK);
    if (further)
      further.dispatchEvent(
        new KeyboardEvent("keydown", {
          key: "Escape",
          bubbles: true,
          cancelable: true,
        }),
      );
    else if (back) back.click();
  };

  var clickOn = function (element) {
    element.dispatchEvent(
      new PointerEvent("pointerdown", {
        bubbles: true,
        button: 0,
        pointerType: "mouse",
      }),
    );
    element.click();
  };

  var close = function (session) {
    release(session);
    var menu = session.menu;
    if (!isOpen(menu)) return Promise.resolve();
    if (furtherOf(menu)) goBack(menu);
    clickOn(menu.matches(SHEET) ? session.wrappers[0] : document.body);
    return wait(150)
      .then(function () {
        var trigger = triggerOf(menu);
        if (!isOpen(menu) || !trigger || !trigger.matches(EXPANDED)) return;
        clickOn(trigger);
        return wait(150);
      })
      .then(function () {
        if (isOpen(menu)) reveal(session);
      });
  };

  var find = function (session, id) {
    var found = null;
    session.wrappers.forEach(function (wrapper) {
      wrapper.querySelectorAll(session.items).forEach(function (item) {
        if (item.isConnected && ids.get(item) === id) found = item;
      });
    });
    return found;
  };

  var held = function (token) {
    return active && active.token === token ? active : null;
  };

  var type = function (input, text) {
    Object.getOwnPropertyDescriptor(
      HTMLInputElement.prototype,
      "value",
    ).set.call(input, text);
    input.dispatchEvent(new Event("input", { bubbles: true }));
  };

  var open = function (trigger) {
    if (typeof trigger === "function") trigger();
    else window.__bbVisionToolbar.press(trigger);
  };

  window.__bbVisionMenus = {
    pick: function (trigger, label) {
      return new Promise(function (done) {
        var wanted = { label: label, done: done };
        wish = wanted;
        open(trigger);
        setTimeout(function () {
          if (wish === wanted) wish = null;
          done(false);
        }, 1500);
      });
    },
    list: function (trigger) {
      return new Promise(function (done) {
        listing = done;
        open(trigger);
        setTimeout(function () {
          if (listing === done) listing = null;
          done(null);
        }, 1500);
      });
    },
    choose: function (token, id) {
      var session = held(token);
      if (!session) return Promise.resolve(false);
      var item = find(session, id);
      if (!item) return close(session).then(() => false);
      if (session.staysOpen) {
        item.click();
        return wait(60).then(function () {
          refresh(session);
          return true;
        });
      }
      session.observer.disconnect();
      item.click();
      if (session.isList) post({ type: "close", token: token });
      return wait(150).then(function () {
        if (!isOpen(session.menu)) release(session);
        else if (isSamePage(session)) return close(session).then(() => true);
        else reveal(session);
        return true;
      });
    },
    submenu: function (token, id) {
      var session = held(token);
      var trigger = session && find(session, id);
      if (!trigger) return Promise.resolve(null);
      if (trigger.getAttribute("data-state") !== "open") trigger.click();
      var attempts = 0;
      var look = function () {
        var submenu = trigger.id
          ? document.querySelector(
              '[role=menu][aria-labelledby="' + CSS.escape(trigger.id) + '"]',
            )
          : null;
        var contents = submenu && read(submenu);
        if (submenu) return contents && !contents.isList ? contents : null;
        if (attempts++ > 25 || active !== session) return null;
        return wait(20).then(look);
      };
      return Promise.resolve(look());
    },
    back: function (token) {
      var session = held(token);
      if (session) goBack(session.menu);
    },
    search: function (token, text) {
      var session = held(token);
      var input = session && session.menu.querySelector(SEARCH);
      if (input) type(input, text);
    },
    slide: function (token, id, value) {
      var session = held(token);
      var slider =
        session &&
        all(session.menu, SLIDER).find(function (candidate) {
          return ids.get(candidate) === id;
        });
      if (slider) type(slider, String(value));
    },
    reveal: function (token) {
      var session = held(token);
      if (session) reveal(session);
    },
    dismiss: function (token) {
      var session = held(token);
      return session ? close(session) : Promise.resolve();
    },
  };

  var track = function (event) {
    if (!event.isTrusted) return;
    pointer = { x: event.clientX, y: event.clientY };
    pressed =
      event.type === "pointerdown"
        ? event.target.closest('[aria-haspopup="menu"]')
        : null;
  };
  window.addEventListener("pointerdown", track, true);
  window.addEventListener("contextmenu", track, true);
  window.addEventListener(
    "blur",
    function (event) {
      if (active && event.target === window) event.stopImmediatePropagation();
    },
    true,
  );

  var style = document.createElement("style");
  style.textContent =
    "[" +
    HIDDEN +
    "] { opacity: 0 !important; pointer-events: none !important; }";
  document.documentElement.appendChild(style);

  var watch = function () {
    var sheets = new MutationObserver(function (records) {
      records.forEach(function (record) {
        var sheet = record.target.closest(SHEET);
        if (record.target === sheet || pending === sheet) rise(sheet);
      });
    });
    new MutationObserver(function (records) {
      records.forEach(function (record) {
        record.addedNodes.forEach(function (node) {
          if (node.nodeType !== Node.ELEMENT_NODE) return;
          if (node.matches(SHEET)) {
            sheets.observe(node, {
              attributes: true,
              attributeFilter: ["data-state", PLACEHOLDER],
              childList: true,
              subtree: true,
            });
            rise(node);
          }
          if (node.matches(WRAPPER)) arrive(node);
        });
      });
    }).observe(document.body, { childList: true });
  };
  if (document.body) watch();
  else document.addEventListener("DOMContentLoaded", watch);
}
