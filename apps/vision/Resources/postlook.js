function lookAtPost() {
  const post = document.querySelector("article");
  if (!post) return null;
  if (!document.querySelector('meta[name="viewport"]')) {
    const size = document.createElement("meta");
    size.name = "viewport";
    size.content = "width=device-width";
    document.head.append(size);
    return null;
  }
  const frame = (element) => {
    const { x, y, width, height } = element.getBoundingClientRect();
    return [x, y, width, height];
  };
  const inView = (element) => {
    let { left, top, right, bottom } = element.getBoundingClientRect();
    for (let around = element; around !== post; around = around.parentElement) {
      if (getComputedStyle(around).overflow === "visible") continue;
      const box = around.getBoundingClientRect();
      [left, top] = [Math.max(left, box.left), Math.max(top, box.top)];
      right = Math.min(right, box.right);
      bottom = Math.min(bottom, box.bottom);
    }
    return [left, top, right - left, bottom - top];
  };
  const face = '[data-testid^="UserAvatar"]';
  const [, quoted] = post.querySelectorAll(face);
  const isOwn = (element) =>
    !quoted ||
    Boolean(
      element.compareDocumentPosition(quoted) &
      Node.DOCUMENT_POSITION_FOLLOWING,
    );
  const photo = [...post.querySelectorAll("img")].find((image) => {
    const [, , width, height] = frame(image);
    const isPhoto = !image.closest(`${face}, [data-testid="tweetText"]`);
    return isPhoto && isOwn(image) && width >= 120 && height >= 60;
  });
  if (!photo?.complete || photo.naturalWidth < 2) return null;

  for (let around = photo; around !== post; around = around.parentElement)
    around.style.borderRadius = "0";
  const video = photo.closest('[data-testid="videoComponent"]');
  for (const above of video?.querySelectorAll("a, svg, [role], [aria-label]") ??
    [])
    if (!above.contains(photo)) above.style.visibility = "hidden";

  const portrait = post.querySelector(`${face} img`);
  return JSON.stringify({
    photo: inView(photo),
    face: portrait?.naturalWidth > 1 ? frame(portrait) : null,
    isVideo: Boolean(video),
    width: innerWidth,
    isWaiting: portrait?.complete === false,
  });
}
