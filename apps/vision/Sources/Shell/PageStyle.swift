import SwiftUI

/// How a page is dressed for the device before it draws.
struct PageStyle: Equatable, Sendable {
    /// Lets the window's glass show through the page, on Apple Vision Pro.
    var usesGlass: Bool

    #if os(visionOS)
        static let isRoomSized = true
    #else
        static let isRoomSized = false
    #endif

    /// Runs before the page's own scripts. The defaults apply once: a choice
    /// the person makes in bb's settings afterwards stays. Only the light theme
    /// isn't one on Apple Vision Pro, whose windows are glass with light text.
    var script: String {
        """
        (function () {
          try {
            if (\(Self.isRoomSized) && localStorage.getItem("bb.largeTouchTargets") === null)
              localStorage.setItem("bb.largeTouchTargets", "true");
            if (sessionStorage.getItem("bb.sidebar.open") === null)
              sessionStorage.setItem("bb.sidebar.open", "false");
          } catch (error) {}
          if (\(Self.isRoomSized)) {
            var root = document.documentElement;
            var darken = function () {
              if (!root.classList.contains("dark")) root.classList.add("dark");
            };
            darken();
            new MutationObserver(darken).observe(root, {
              attributes: true, attributeFilter: ["class"],
            });
          }
          var neutral = document.createElement("style");
          neutral.textContent = \(Self.quoted(Self.neutral));
          document.documentElement.appendChild(neutral);
          var glass = document.createElement("style");
          glass.id = "bb-vision-glass";
          glass.media = "\(usesGlass ? "all" : "not all")";
          glass.textContent = \(Self.quoted(Self.glass));
          document.documentElement.appendChild(glass);
        })();
        """
    }

    var updateScript: String {
        """
        (function () {
          var glass = document.getElementById("bb-vision-glass");
          if (glass) glass.media = "\(usesGlass ? "all" : "not all")";
        })();
        """
    }

    /// How large a page is for the size of text chosen on the device. Everything in it
    /// grows with its words, so with the largest ones it stops while there's room for them.
    static func scale(for traits: UITraitCollection) -> Double {
        func words(_ traits: UITraitCollection) -> Double {
            UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits).pointSize
        }
        let usual = words(UITraitCollection(preferredContentSizeCategory: .large))
        return min((words(traits) / usual * 100).rounded() / 100, 1.5)
    }

    static func scale(for size: DynamicTypeSize) -> Double {
        scale(for: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size)))
    }

    /// Enlarges the page and lays it out again for the width that leaves.
    /// WebKit's own pageZoom keeps the layout of a page that asks for the
    /// device's width, as bb's does, so its right edge would leave the window.
    /// On iPhone and iPad the scale is held even at its normal size, since
    /// WebKit otherwise zooms in on a small text field that gets the keyboard.
    static func scaleScript(_ scale: Double, isHeld: Bool = !isRoomSized) -> String {
        """
        (function () {
          var viewport = document.querySelector('meta[name="viewport"]');
          if (!viewport) return;
          if (!viewport.dataset.bbVision) viewport.dataset.bbVision = viewport.content;
          var original = viewport.dataset.bbVision;
          var kept = original.split(",").filter(function (part) {
            return !/^\\s*(width|(initial|minimum|maximum)-scale|user-scalable)\\s*=/.test(part);
          });
          var scale = \(scale);
          viewport.content = scale === 1 && !\(isHeld) ? original : kept.concat([
            "initial-scale=" + scale, "minimum-scale=" + scale, "maximum-scale=" + scale,
            "user-scalable=no",
          ].concat(scale === 1 ? ["width=device-width"] : [])).join(",");
        })();
        """
    }

    /// Puts the page on the same ground as the app's own lists, whatever theme is
    /// chosen in bb: `Shade.ground` and `.paper`. bb mixes its other surfaces and
    /// lines from the first two. Its words are in the device's own letters, its code in
    /// the app's, and what's in a colour is in `Shade.inWords`.
    private static let neutral = """
        \(PageFont.css)
        :root, .light, .dark {
          --font-sans: -apple-system, system-ui, sans-serif !important;
          --font-mono: "\(PageFont.family)", ui-monospace, Menlo, monospace !important;
        }
        :root, .light {
          --canvas: #f2f2f7 !important;
          --ink: #1c1c1e !important;
          --card: #ffffff !important;
          --popover: #ffffff !important;
          --primary: var(--ink) !important;
          --primary-foreground: #ffffff !important;
          --muted-foreground: color-mix(in oklab, var(--ink) 76%, var(--canvas)) !important;
          --readback-foreground: color-mix(in oklab, var(--ink) 72%, var(--canvas)) !important;
          --subtle-foreground: color-mix(in oklab, var(--ink) 68%, var(--canvas)) !important;
          --timeline-accent: #0c6cb0 !important;
        }
        .dark {
          --canvas: \(isRoomSized ? "#171717" : "#000000") !important;
          --ink: #ebebeb !important;
          --card: #1c1c1e !important;
          --popover: #1c1c1e !important;
          --primary-foreground: #1c1c1e !important;
          --timeline-accent: #79bdf0 !important;
        }
        """

    /// Clears the few surfaces that paint the page's backdrop, for the window's
    /// to show; see `Ground`. They're named rather than changing
    /// --background, which dialogs, sticky headers and icons need opaque; a
    /// server whose web app names them differently stays opaque there. Text and
    /// lines are lightened because bb's dark theme picks them for a near-black
    /// page. In a narrow window the sidebar and the right panel lie over the
    /// page and stay opaque, and the sidebar mustn't show through while it's put
    /// away. A thread that can't be loaded says so in the page's middle, in red;
    /// beside a card that's no more than a remark.
    private static let glass = """
        html.dark {
          --ink: oklch(0.97 0 0) !important;
          --muted-foreground: oklch(0.88 0 0) !important;
          --subtle-foreground: oklch(0.82 0 0) !important;
          --readback-foreground: oklch(0.85 0 0) !important;
          --timeline-accent: #a9d6f7 !important;
          --border: color-mix(in oklab, white 24%, transparent) !important;
          --border-hairline: color-mix(in oklab, white 24%, transparent) !important;
          --border-seam: color-mix(in oklab, white 14%, transparent) !important;
          --sidebar-border: color-mix(in oklab, white 14%, transparent) !important;
          background: transparent !important;
        }
        html.dark body,
        html.dark main.bg-background,
        html.dark main header.bg-surface-scrim,
        html.dark main .relative.shrink-0.bg-background {
          background-color: transparent !important;
        }
        html.dark main .bg-gradient-to-b.to-background { background-image: none !important; }
        html.dark main p.py-12.text-center.text-destructive {
          color: var(--muted-foreground) !important;
        }
        @media (min-width: 768px) {
          html.dark .bg-sidebar { background-color: transparent !important; }
        }
        @media (max-width: 767.98px) {
          [data-variant="sidebar"][data-side="left"][role="dialog"][inert] {
            visibility: hidden !important;
          }
        }
        """

    private static func quoted(_ text: String) -> String {
        String(decoding: (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8), as: UTF8.self)
    }
}
