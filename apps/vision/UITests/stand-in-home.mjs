export const homeSection = `<script>
  addEventListener("DOMContentLoaded", function () {
    var SECTIONS = '[data-testid="plugin-homepage-sections"]';
    var COMPOSER = '[data-testid="root-compose-compact-composer"]';
    var VIEWPORT = '[data-testid="root-compose-compact-scroll-viewport"]';
    var NARROW = '[data-testid="root-compose-compact-bottom-spacer"]';
    var show = function () {
      var composer = document.querySelector(COMPOSER);
      var narrow = document.querySelector(NARROW);
      var shown = document.querySelector(SECTIONS);
      if (!composer || (shown && !narrow === !shown.closest(VIEWPORT))) return;
      if (shown) shown.parentElement.remove();
      (narrow || composer).insertAdjacentHTML(
        narrow ? "beforebegin" : "afterend",
        '<div class="mx-auto w-full px-4"><div data-testid="plugin-homepage-sections" class="mt-6">' +
          "<section><h2>Decisions</h2><div data-bb-plugin=decisions><p>The page's own list</p></div>" +
          "</section></div></div>",
      );
    };
    new MutationObserver(show).observe(document.body, { childList: true, subtree: true });
    show();
  });
</script>`;
