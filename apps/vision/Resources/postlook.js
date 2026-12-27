function lookAtPost() {
  const post = document.querySelector("article");
  if (!post) return null;
  const frame = (element) => {
    const { x, y, width, height } = element.getBoundingClientRect();
    return [x, y, width, height];
  };
  const face = '[data-testid^="UserAvatar"]';
  const [, quoted] = post.querySelectorAll(face);
  const isOwn = (element) =>
    !quoted ||
    Boolean(
      element.compareDocumentPosition(quoted) &
      Node.DOCUMENT_POSITION_FOLLOWING,
    );
  const photo = [...post.querySelectorAll("img, video")].find((element) => {
    const [, , width, height] = frame(element);
    const isPhoto = !element.closest(`${face}, [data-testid="tweetText"]`);
    return isPhoto && isOwn(element) && width >= 120 && height >= 60;
  });
  const portrait = post.querySelector(`${face} img`);
  const isThere = (element) =>
    !element?.matches("img") || (element.complete && element.naturalWidth > 1);
  if (!photo || !isThere(photo) || (portrait && !portrait.complete))
    return null;
  return JSON.stringify({
    photo: frame(photo),
    face: portrait && isThere(portrait) ? frame(portrait) : null,
  });
}
