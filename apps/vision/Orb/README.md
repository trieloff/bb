# DoubbleV's orb

`orb.json` has the states, titles, colours, times and sizes. `orb.shader` has the shapes and the light, in a
language that is both Metal and WebGL 2. All else only feeds them:

| File                | For                                                                 |
| ------------------- | ------------------------------------------------------------------- |
| `OrbRenderer.swift` | Pictures: CarPlay's frames, the watch's sheet, stills               |
| `tools/orb.swift`   | Writes the tokens and the frames, and checks seams, edges and sizes |

`orb.json` and `orb.shader` are the one source for every surface. The browser's control in bb-audio has a copy of them.

## States

|            | Quicksilver does                                      | Loop  | CarPlay's frames                     |
| ---------- | ----------------------------------------------------- | ----- | ------------------------------------ |
| Connecting | six drops touch and part, never quite one             | 2.4 s | 30 (12.5 a second)                   |
| Listening  | round; rings run from the edge to the middle          | 2.0 s | 24 (12)                              |
| Working    | a ring with a thick side that runs around             | 2.4 s | 30 (12.5)                            |
| Speaking   | large; the skin swings, from the middle out           | 2.4 s | 36 (15)                              |
| Muted      | flat, dull and still, with the crossed-out microphone | –     | 1                                    |
| Ended      | one small dull drop                                   | –     | not in CarPlay: its talk view closes |

When several are true: connecting, speaking, working, muted, listening.

## CarPlay

`UIImage.animatedImage(with: frames, duration: loop)` at scale 2, also on a 3x screen, `repeats: true`. No
`UIImageAsset`: the one set works on both grounds. Five states are the most CarPlay takes, and these are five.
Order them connecting first. With Reduce Motion, give it the frame at `still * frames` alone.

The frames lie in `../Sources/Car/Orb`. After a change to `orb.json` or `orb.shader`, make them anew there with
`orb frames`; the top of `tools/orb.swift` says how. The loop times and stills are also written in
`../Sources/Car/CarSign.swift`.

Send the frames as files. Drawing them in the app needs the GPU, which iOS may refuse while the phone is locked.

## Apple Watch

SwiftUI's shaders are unavailable on watchOS. Take a sheet instead: per state 10 phases a second, and for
listening and speaking at 4 levels (0, 1/3, 2/3, 1), drawn with `OrbRenderer.picture` and the same level in all
eight places. Show the nearest level, and fade between two phases. At 222 px and only the state in view decoded,
that is at most 24 x 4 pictures, 19 MB. With the wrist down: the still at 45 %.

## Where the level comes from

| Surface                    | Level                               | Working                                                     |
| -------------------------- | ----------------------------------- | ----------------------------------------------------------- |
| App (`PageTalk.levels`)    | input and output, about 15 a second | there, as `.thinking`; `TalkVoice` draws it like the person |
| Watch (`OpenLine.level`)   | about 10 a second                   | `OpenLine.isWorking`                                        |
| CarPlay (`OpenLine`)       | known, but CarPlay can't show it    | the same                                                    |
| Browser (`voice.levels()`) | at any time                         | `state.thinking` is there; `statusText` doesn't use it      |
| Live Activity, widgets     | none needed                         | the app has none for the talk yet                           |

## Widgets

In a tinted widget keep the picture in full colour (`widgetAccentedRenderingMode(.fullColor)`), or its light and
dark go.
