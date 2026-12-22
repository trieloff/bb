# bb Vision

A native bb app for Apple Vision Pro, iPhone and iPad: SwiftUI around the web
app that your bb server already serves. It is a community prototype, not the
official bb app, and ships under the bundle identifier you give it.

The official app (`apps/mobile`) is React Native and Expo, and neither supports
visionOS, so this shell is written for the system instead. It speaks the same
bridge protocol (`packages/mobile-bridge`) as `apps/mobile`, so the web app
treats both alike.

`Sources/Vision` has the windows on Apple Vision Pro, `Sources/Handheld` those on
iPhone and iPad. Both share the rest.

## What's native everywhere

- **Thread list**: a native list with the threads that need you, failed, run or
  just finished on top.
- **Menus**: long-press a thread for the web app's thread actions: open, copy
  link, share, read, pin, rename, archive (with undo) and delete. The page's own
  "…", long-press and dropdown menus open as system menus too, submenus
  included. Menus the system can't show whole stay the page's: those with a
  search field or long descriptions.
- Voice input, sharing, downloads and pairing codes from the clipboard use the
  system's own.

Push notifications aren't supported: bb sends them to its official app only.

## On Apple Vision Pro

- **Windows**: any thread opens in a window of its own, which visionOS brings
  back where you left it.
- **Rows** in the list are sized for eyes, and Look to Scroll works in it.
- **Agents**: a volume with an orb for each live thread. Tap one to open it.
- **Ornament**: the window's controls sit under it, out of the page's way.
- **Glass**: the page's backdrop is clear, so the window looks like the
  system's. The More menu turns it off and changes the text size.
- **Dim surroundings** while you read or write.

Each page starts with bb's larger touch targets on. A server whose web app
doesn't have them yet is enlarged as a whole instead.

Vision Pro apps can't scan QR codes, so pairing takes the code itself: from bb
Settings → Mobile, or `bb connect machine-code`.

## On iPhone and iPad

- The list and the page show one after the other, or side by side where both
  fit. The page's own sidebar button leads to the native list, and so does a
  swipe from the edge.
- Swipe a thread to archive it, mark it read or pin it.
- On iPad, a thread opens in a window of its own from its menu. The page's
  sidebar button there takes it back to the main window.
- The page's haptics play on iPhone, and pairing scans the QR code.
- The list's Servers menu also has the text size and Reload.

### iPhone Duo

- Closed, it's an iPhone, with the page's controls in the column under the
  camera. Open, the list and the page show side by side, and the controls stay
  beside the camera, whichever way it's held.
- Folded like a book, the list and the page keep to a half each.
- Standing like a laptop, the page is on the upright half and the threads on the
  flat one. The keyboard opens over the threads, so the page stays in view.

`Sources/Layout/Fold.swift` finds the fold. The simulator for it needs the iOS
27.1 runtime Apple made for iPhone Duo; the ordinary one refuses the device.
Device Hub folds it. Without a screen, `xcrun devicectl device appResize start
--preferred-size 951x669` shows the app at the size of the open display.

## Links

| Link                             | Opens                                                           |
| -------------------------------- | --------------------------------------------------------------- |
| `bbvision://threads/<id>`        | that thread in the main window; any other page's path works too |
| `bbvision://window/threads/<id>` | that thread in a window of its own, if the device has windows   |
| `bbvision://agents`              | the Agents volume, on Apple Vision Pro                          |
| `bbvision://pair?code=<code>`    | pairing, with the code filled in                                |

## Building

Needs Xcode 27.1 or later with the iOS and visionOS SDKs, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
cd apps/vision
xcodegen generate
open BBVision.xcodeproj
```

Run the unit tests with the `BBVision` scheme. The UI tests tap through the app
and are skipped without a server. `UITests/stand-in-server.mjs` adds what they
need to `apps/demo-server`: live threads, thread changes and a bb connect.
Start it anew for each run, since it keeps the changes.

```sh
(cd ../demo-server && pnpm exec wrangler dev --local --port 8787) &
node UITests/stand-in-server.mjs 8788 8787 &
TEST_RUNNER_BB_SERVER=http://127.0.0.1:8788 TEST_RUNNER_BB_CONNECT=http://localhost:8788 \
  xcodebuild -project BBVision.xcodeproj \
  -scheme BBVision -destination 'platform=visionOS Simulator,name=Apple Vision Pro' \
  CODE_SIGN_IDENTITY=- test
```

For iPhone and iPad, use a destination such as
`'platform=iOS Simulator,name=iPhone 18 Pro'`.

Don't build with `CODE_SIGNING_ALLOWED=NO` for the Simulator: an unsigned app
has no keychain, so it can't pair.

## TestFlight

1. In the Apple Developer portal, register an App ID of your own and make an App
   Store profile for it. Install the profile.
2. In App Store Connect, create the app with that bundle ID, and iOS and
   visionOS as its platforms.
3. Write `Config/Local.xcconfig`, which git ignores:

   ```
   BB_VISION_BUNDLE_ID = com.example.bbvision
   DEVELOPMENT_TEAM = ABCDE12345
   BB_VISION_PROFILE = bb Vision App Store
   ```

4. Upload with an App Store Connect API key, once for each platform:

   ```sh
   ASC_KEY_ID=… ASC_ISSUER_ID=… Scripts/testflight.sh ios
   ASC_KEY_ID=… ASC_ISSUER_ID=… Scripts/testflight.sh visionos
   ```

## The bridge

`Resources/bridge.js` is the page's half, adapted from
`packages/mobile-bridge/src/inject.ts`, and `Sources/Shell/BridgeMessage.swift`
and `BridgeHandshake.swift` are the app's. When `packages/mobile-bridge` changes
its version, messages or handshake, change them too.

## Page menus

`Resources/menus.js` watches for the menus the web app opens (Radix's
`[role=menu]`, and on a phone the sheets it shows instead), hides them, and describes them to
`Sources/Shell/PageMenu.swift`, which shows a `UIMenu` in their place and clicks
the page's item for the one chosen. It relies on their ARIA roles and
`data-icon` names only; a menu it can't read stays as the page drew it.

## The page on iPhone and iPad

`Resources/page.js` sends the page's sidebar button to the native list and tells
the app the page's theme. It relies on `[data-sidebar="trigger"]`,
`data-no-sidebar-swipe` and the stored `bb.theme`.

WebKit pauses a page that isn't in sight, as behind the list on an iPhone, and
its cookies with it. `Sources/Model/PageCookies.swift` keeps the list working
meanwhile.
