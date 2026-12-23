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
  var SEARCH = "[cmdk-input]";
  var HEADING = "[cmdk-group-heading]";
  var UNSEEN = "[cmdk-label], [hidden]";
  var SKIPPED = ".sr-only, svg, kbd, [aria-hidden=true], [data-icon-root]";
  var CUSTOM =
    "input, textarea, select, iframe, canvas, video, [contenteditable=true]," +
    " [role=slider], [role=switch], [role=listbox], [role=combobox]," +
    " button:not([role^=menuitem])";

  var RULE = "[role=separator], hr";

  var LONGEST_SUBTITLE = 60;

  var active = null;
  var tokens = 0;
  var ids = new WeakMap();
  var nextId = 0;
  var pointer = { x: 0, y: 0 };
  var pressed = null;
  var pending = null;

  var post = function (message) {
    window.webkit.messageHandlers.bbMenus.postMessage(JSON.stringify(message));
  };

  var wait = function (milliseconds) {
    return new Promise(function (resolve) {
      setTimeout(resolve, milliseconds);
    });
  };

  var idOf = function (element) {
    if (!ids.has(element)) ids.set(element, "i" + String(nextId++));
    return ids.get(element);
  };

  var isOpen = function (menu) {
    return menu.isConnected && menu.getAttribute("data-state") !== "closed";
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
      if (last && last.block === block) last.text += node.data;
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
      } else if (name !== "ChevronRight" && icon === null) icon = name;
    });
    return {
      id: idOf(item),
      title: lines[0] || item.getAttribute("aria-label") || "",
      subtitle: lines.slice(1).join(" · ") || null,
      icon: icon,
      checked: checked,
      disabled:
        (disabled !== null && disabled !== "false") ||
        item.getAttribute("aria-disabled") === "true",
      destructive: /(^|\s)text-destructive(\s|$)/.test(item.className),
      submenu: item.getAttribute("aria-haspopup") === "menu",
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

  var read = function (menu) {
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
    session.observer.disconnect();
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

  var show = function (wrappers, menu) {
    var contents = read(menu);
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
    session.observer.observe(menu, {
      attributes: true,
      attributeFilter: [
        "data-state",
        "data-disabled",
        "aria-checked",
        "aria-current",
      ],
      characterData: true,
      childList: true,
      subtree: true,
    });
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
    var isPending = sheet.querySelector("[" + PLACEHOLDER + "]") !== null;
    pending = isPending ? sheet : null;
    parts.forEach(function (part) {
      part.toggleAttribute(HIDDEN, isPending);
    });
    if (!isPending) show(parts, sheet);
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

  var close = function (session) {
    release(session);
    if (!isOpen(session.menu)) return Promise.resolve();
    var isSheet = session.menu.matches(SHEET);
    var outside = isSheet ? session.wrappers[0] : document.body;
    outside.dispatchEvent(
      new PointerEvent("pointerdown", {
        bubbles: true,
        button: 0,
        pointerType: "mouse",
      }),
    );
    if (isSheet) outside.click();
    return wait(150).then(function () {
      if (isOpen(session.menu)) reveal(session);
    });
  };

  var find = function (session, id) {
    var found = null;
    session.wrappers.forEach(function (wrapper) {
      wrapper.querySelectorAll(ITEM).forEach(function (item) {
        if (item.isConnected && ids.get(item) === id) found = item;
      });
    });
    return found;
  };

  var held = function (token) {
    return active && active.token === token ? active : null;
  };

  window.__bbVisionMenus = {
    choose: function (token, id) {
      var session = held(token);
      if (!session) return Promise.resolve(false);
      var item = find(session, id);
      if (!item) return close(session).then(() => false);
      if (session.menu.querySelector(COMMAND)) {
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
    search: function (token, text) {
      var session = held(token);
      var input = session && session.menu.querySelector(SEARCH);
      if (!input) return;
      Object.getOwnPropertyDescriptor(
        HTMLInputElement.prototype,
        "value",
      ).set.call(input, text);
      input.dispatchEvent(new Event("input", { bubbles: true }));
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
              subtree: true,
            });
            rise(node);
          }
          if (!node.matches(WRAPPER)) return;
          var menu =
            node.querySelector("[role=menu]") ||
            (node.querySelector(COMMAND) &&
              node.querySelector("[role=dialog]"));
          if (menu) appear(node, menu);
        });
      });
    }).observe(document.body, { childList: true });
  };
  if (document.body) watch();
  else document.addEventListener("DOMContentLoaded", watch);
}
