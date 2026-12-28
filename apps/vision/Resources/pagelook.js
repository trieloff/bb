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

  const signIn =
    /\b(?:log|sign) ?(?:in|up)\b|anmelden|einloggen|se connecter|iniciar sesi/i;
  const consent =
    /cookie|consent|gdpr|datenschutz|privacy|onetrust|usercentrics|didomi|sp_message/i;
  const check =
    /just a moment|checking your browser|you are (?:a )?human|not a robot|access denied|enable javascript/i;
  const headings = [document.title]
    .concat([...all("h1, h2")].map((heading) => heading.textContent))
    .join(" ");
  const covers = new Map();
  for (let row = 0; row < 6; row += 1) {
    for (let column = 0; column < 6; column += 1) {
      let element = document.elementFromPoint(
        ((column + 0.5) * width) / 6,
        ((row + 0.5) * height) / 6,
      );
      for (; element; element = element.parentElement) {
        const isOver =
          element.matches("dialog, [role='dialog'], [aria-modal='true']") ||
          getComputedStyle(element).position === "fixed";
        if (!isOver) continue;
        covers.set(element, (covers.get(element) ?? 0) + 1 / 36);
        break;
      }
    }
  }
  const isCovered = [...covers].some(([element, part]) => {
    const frame = element.matches("iframe")
      ? element
      : element.querySelector("iframe");
    const about = `${element.innerText ?? ""} ${element.id} ${element.className} ${frame?.src ?? ""} ${frame?.title ?? ""}`;
    return (
      part > 0.4 || consent.test(about) || (part > 0.2 && signIn.test(about))
    );
  });
  const isWall =
    isCovered ||
    /\/(?:log-?in|sign-?in|sso|oauth\d?|authorize|captcha)(?:\/|$)/i.test(
      location.pathname,
    ) ||
    [...all('input[type="password"]')].some((field) => seen(field) > 0) ||
    (words.length < 600 && check.test(words)) ||
    (words.length < 400 && signIn.test(headings));

  return JSON.stringify({
    isLoading:
      document.readyState !== "complete" ||
      document.fonts.status !== "loaded" ||
      images.some((image) => !image.complete) ||
      unfinished,
    isWall,
    isPoor: words.length < 60 && pictures < 0.12,
    mark: `${words.length} ${images.length} ${Math.round(pictures * 100)}`,
  });
}
