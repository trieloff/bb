function lookAtPage() {
  const [width, height] = [innerWidth, innerHeight];
  const room = width * height;
  const seen = (element) => {
    const box = element.getBoundingClientRect();
    const across = Math.min(box.right, width) - Math.max(box.left, 0);
    const down = Math.min(box.bottom, height) - Math.max(box.top, 0);
    if (across <= 0 || down <= 0) return 0;
    const isShown = element.checkVisibility({
      opacityProperty: true,
      visibilityProperty: true,
    });
    return isShown ? (across * down) / room : 0;
  };
  const share = (elements) =>
    [...elements].reduce((sum, element) => sum + seen(element), 0);
  const all = (selector) => document.querySelectorAll(selector);

  const signIn =
    /\b(?:log|sign) ?(?:in|up)\b|anmelden|einloggen|se connecter|iniciar sesi/i;
  const consent =
    /cookie|consent|gdpr|datenschutz|privacy|onetrust|usercentrics|didomi|sp_message/i;
  const check =
    /just a moment|checking your browser|you are (?:a )?human|not a robot|access denied|enable javascript/i;
  const around = (element) =>
    element.parentElement ?? element.getRootNode().host ?? null;
  const at = (x, y) => {
    let element = document.elementFromPoint(x, y);
    while (element?.shadowRoot) {
      const inside = element.shadowRoot.elementFromPoint(x, y);
      if (!inside || inside === element) break;
      element = inside;
    }
    return element;
  };
  const points = Array.from({ length: 36 }, (_, index) => [
    (((index % 6) + 0.5) * width) / 6,
    ((Math.floor(index / 6) + 0.5) * height) / 6,
  ]);
  const isPage = (element) =>
    element === document.body || element === document.documentElement;
  const findCovers = () => {
    const covers = new Map();
    for (const [x, y] of points) {
      for (let element = at(x, y); element; element = around(element)) {
        if (isPage(element)) break;
        const isOver =
          element.matches("dialog, [role='dialog'], [aria-modal='true']") ||
          getComputedStyle(element).position === "fixed";
        if (!isOver) continue;
        covers.set(element, (covers.get(element) ?? 0) + 1 / 36);
        break;
      }
    }
    return [...covers];
  };
  const describe = (element) => {
    const frame = element.matches("iframe")
      ? element
      : element.querySelector("iframe");
    return `${element.innerText ?? ""} ${element.id} ${element.className} ${frame?.src ?? ""} ${frame?.title ?? ""}`;
  };
  const hide = (element) =>
    element.style.setProperty("display", "none", "important");

  const hidden = (globalThis.hiddenConsents ??= new Set());
  const isConsent = (element) => {
    const about = describe(element);
    return (
      consent.test(about) &&
      !signIn.test(about) &&
      !element.matches("header, nav") &&
      !element.querySelector("input[type='email'], input[type='password']")
    );
  };
  const isVeil = (element) =>
    hidden.size > 0 &&
    !element.innerText?.trim() &&
    !element.querySelector("img, svg, video, canvas, iframe") &&
    !element.matches("iframe");
  for (let round = 0; round < 4; round += 1) {
    const over = findCovers()
      .map(([element]) => element)
      .filter((element) => isConsent(element) || isVeil(element));
    if (over.length === 0) break;
    for (const element of over) {
      hidden.add(element);
      hide(element);
    }
  }
  if (hidden.size > 0) {
    for (const [x, y] of points) {
      for (let element = at(x, y); element; element = around(element))
        if (getComputedStyle(element).filter.includes("blur("))
          element.style.setProperty("filter", "none", "important");
    }
  }
  const isCovered = findCovers().some(([element, part]) => {
    const about = describe(element);
    return (
      part > 0.4 ||
      (consent.test(about) && !element.matches("header, nav")) ||
      (part > 0.2 && signIn.test(about))
    );
  });

  let words = "";
  const texts = document.createTreeWalker(
    document.body ?? document.documentElement,
    NodeFilter.SHOW_TEXT,
  );
  for (let left = 4000; left > 0 && texts.nextNode(); left -= 1) {
    const text = texts.currentNode.data.trim();
    const parent = texts.currentNode.parentElement;
    if (!text || parent.closest("script, style, noscript")) continue;
    if (seen(parent) > 0) words += `${text} `;
  }

  const images = [...document.images].filter((image) => seen(image) > 0);
  const isDone = (image) => image.complete && image.naturalWidth > 1;
  const pictures =
    share(images.filter(isDone)) + share(all("canvas, svg, video"));
  const unfinished = [
    ...all(
      '[aria-busy="true"], [role="progressbar"]:not([aria-valuenow]), [class*="skeleton" i], [class*="shimmer" i], [class*="spinner" i]',
    ),
  ].some((element) => seen(element) > 0);

  const headings = [document.title]
    .concat([...all("h1, h2")].map((heading) => heading.textContent))
    .join(" ");
  const isWall =
    isCovered ||
    /\/(?:log-?in|sign-?in|sso|oauth\d?|authorize|captcha)(?:\/|$)/i.test(
      location.pathname,
    ) ||
    [...all('input[type="password"]')].some((field) => seen(field) > 0) ||
    (words.length < 600 && check.test(words)) ||
    (words.length < 400 && signIn.test(headings));

  const isPoor = words.length < 60 && pictures < 0.12;

  return JSON.stringify({
    isLoading:
      document.readyState !== "complete" ||
      document.fonts.status !== "loaded" ||
      images.some((image) => !image.complete) ||
      unfinished,
    isWall: isWall || (hidden.size > 0 && isPoor),
    isPoor,
    mark: `${hidden.size} ${words.length} ${images.length} ${Math.round(pictures * 100)}`,
  });
}
