export const homeSection = `<script>
  addEventListener("DOMContentLoaded", function () {
    var SECTIONS = '[data-testid="plugin-homepage-sections"]';
    var COMPOSER = '[data-testid="root-compose-compact-composer"]';
    var NARROW = '[data-testid="root-compose-compact-scroll-viewport"]';
    var show = function () {
      var composer = document.querySelector(COMPOSER);
      var isShown = document.querySelector(SECTIONS) !== null;
      if (!composer || isShown || document.querySelector(NARROW)) return;
      composer.insertAdjacentHTML(
        "afterend",
        '<div data-testid="plugin-homepage-sections" class="mt-6"><section>' +
          "<h2>Decisions</h2><div data-bb-plugin=decisions><p>The page's own list</p></div>" +
          "</section></div>",
      );
    };
    new MutationObserver(show).observe(document.body, { childList: true, subtree: true });
    show();
  });
</script>`;
