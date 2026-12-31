# DoubbleV's orb

`orb.json` has the states, titles, colours, times and sizes. `orb.shader` has the shapes and the light, in a
language that is both Metal and WebGL 2. All else only feeds them:

| File                             | For                                                                                           |
| -------------------------------- | --------------------------------------------------------------------------------------------- |
| `OrbTokens.h`, `OrbState.swift`  | Written from `orb.json`: the shader's colours and times, the views' states                    |
| `Orb.metal`                      | iPhone, iPad, Mac, Apple Vision Pro: SwiftUI's `colorEffect`, for `OrbView` in `Sources/Talk` |
| `OrbBody.metal`, `OrbBody.swift` | Apple Vision Pro: the orb as a mesh, see [In the round](#in-the-round)                        |
| `OrbOrder.swift`                 | Which state shows when several are true                                                       |
| `OrbLook.swift`                  | All that makes one picture of it, as the shader takes it                                      |
| `OrbRenderer.swift`              | Pictures: CarPlay's frames, the watch's sheet, stills                                         |
| `tools/watch.swift`              | Writes the watch's pictures                                                                   |
| `tools/orb.swift`                | Writes what's written from `orb.json` and the frames, and checks seams, edges and sizes       |

`orb sign . ../Resources/Assets.xcassets/TalkSign.imageset` draws the sign of the button to talk.

After a change to `orb.json`, build the tool as its first line says and run `orb tokens .`; a unit test
fails until then. A change of the states, colours or times also needs CarPlay's frames and the watch's pictures
anew.

`orb.json` and `orb.shader` are the one source for every surface. The browser's control in bb-audio has a copy of them.

## States

|            | It does                                               | Loop  | CarPlay's frames                     |
| ---------- | ----------------------------------------------------- | ----- | ------------------------------------ |
| Connecting | six drops touch and part, never quite one             | 2.4 s | 30 (12.5 a second)                   |
| Listening  | round; rings run from the edge to the middle          | 2.0 s | 24 (12)                              |
| Working    | the app's icon, turning half round a loop             | 2.4 s | 30 (12.5)                            |
| Speaking   | large; the skin swings, from the middle out           | 2.4 s | 36 (15)                              |
| Muted      | flat, dull and still, with the crossed-out microphone | –     | 1                                    |
| Ended      | one small dull drop                                   | –     | not in CarPlay: its talk view closes |

When several are true: connecting, speaking, working, muted, listening.

## CarPlay

`UIImage.animatedImage(with: frames, duration: loop)` at scale 2, also on a 3x screen, `repeats: true`. No
`UIImageAsset`: the one set works on both grounds. Five states are the most CarPlay takes, and these are five.
Order them connecting first. With Reduce Motion, give it the frame at `still * frames` alone.

The frames lie in `../Sources/Car/Orb`. After a change to `orb.json` or `orb.shader`, make them anew there with
`orb frames`; the top of `tools/orb.swift` says how. What `OrbPaint` needs for a thread's own is in
`../Sources/Car/OrbMaps`, made by `orb maps`. It can't take the place of the frames: from the maps the icon's
light comes out as one teal instead of blue above and green below, and painting takes longer than a talk may wait.

Send the frames as files. Drawing them in the app needs the GPU, which iOS may refuse while the phone is locked.

## Apple Watch

SwiftUI's shaders are unavailable on watchOS, so the watch has pictures of 222 px with alpha, in `Watch/Orb`: ten
phases a second, and for listening and speaking at four levels (0, 1/3, 2/3, 1). They're 225 in 3 MB. A state is
one HEIC with many pictures in it. The watch decodes one when it's first shown and keeps those of the state in view,
19 MB for speaking, the largest. `OrbReel.swift` picks two and fades between them. With the wrist down it's
the still at 45 %.

Of what the talk is about it has the thread's colour, not its pictures: too small to be seen, and painting them would
cost seconds and battery. `OrbTint.swift` turns the icon's blue into the colour the shader has above the drop, with
SwiftUI's own filters. The icon's green turns along, so below it's another neighbour than on the iPhone. The table there
belongs to `BLUE` in `orb.json`.

After a change to `orb.json` or `orb.shader`, make them anew, here in `Orb`:

```sh
tool=$(mktemp -d)/orb
swiftc -O -parse-as-library Orb[LPRS]*.swift tools/*.swift -o "$tool"
"$tool" watch . ../Watch/Orb
```

## It hears, gives way and spins

With `alive` 1 it isn't a picture any more; at 0, as for the watch and the car, nothing of this is there. `play` in
`orb.json` has the times and sizes. `OrbPlay` works them out for each moment, and the shader draws them:

- `life` is an array of numbers, which the host hands over like the picture. The first `VOICE_STEPS` are the voice's
  heights, now to 0.9 s ago, from the edge to the middle. Then come six for each of `TOUCHES` fingers: the place on
  the ball, how deep the dent is, how far its wave has run, and how high that is.
- `spin` is a quaternion. Shape, light and picture turn by it; the voice and the dents stay where they are.
- `heardAt` and `touchedAt` have the heights for a place on the ball, all around, for whoever draws it as a body.
- `OrbVoice` makes the heights: wide high rings for a low voice, fine ones for a whistle, a single one for a "p".
  Without a wave it makes some of the level.
- `OrbSound` works out the sound of a touch. `orb sound . <file>` writes it, to listen to.
- `OrbSong` has the two of a talk, from the same bowl: a finger goes round its rim while it connects, and
  one tone that goes up says that the person is heard. All of it is numbers. The hum is 12 s long, five of the
  orb's breaths, and goes on from its end without a seam. `orb song . <file>` writes 4 s of it and the tone.
- `OrbCues` decides when which is heard, and `OrbSongTape` plays them where the app has the sound itself.

## Where the level comes from

| Surface                    | Level                                                          | Working                                                |
| -------------------------- | -------------------------------------------------------------- | ------------------------------------------------------ |
| App (`PageTalk.levels`)    | input and output, about 15 a second, and the microphone's wave | there, as `.thinking`                                  |
| Watch (`OpenLine.level`)   | about 10 a second                                              | there, as `OpenLine.isWorking`                         |
| CarPlay (`OpenLine`)       | known, but CarPlay can't show it                               | the same                                               |
| Browser (`voice.levels()`) | at any time                                                    | `state.thinking` is there; `statusText` doesn't use it |
| Live Activity, widgets     | none needed                                                    | the app has none for the talk yet                      |

## Widgets

In a tinted widget keep the picture in full colour (`widgetAccentedRenderingMode(.fullColor)`), or its light and
dark go.

## What the talk is about

The metal mirrors it: `OrbSubject` has two colours and mostly a picture. Without a subject the orb has the
icon's light, to the pixel. `OrbSubject.surroundings` makes the picture from up to three, 40 px square: evenly bright,
soft, and what's grey in it takes the thread's colour. `OrbSubject.pair` puts the last and the present one side by
side, as the shader takes one picture; `melt` goes from one to the other in 1.1 s. Muted and ended mirror nothing.

Where there's no shader, `orb maps . <dir>` writes for each of CarPlay's 120 moving frames how much of each colour
and which place of the picture every pixel has. `OrbPaint.frame` puts a subject in, on any thread and without
the GPU.

## What the thread does

On the button to talk the icon's two drops do what the thread in view does, talk or no talk: they stand
apart and the green one knocks with each key you press, turn about each other while the agent
thinks, are one round drop for each call that runs, up to four, and run together while it writes. At
rest it's `TalkSign`, and nothing is drawn. `Sources/Talk/ThreadSign.swift` shows it.

| File               | Has                                                                          |
| ------------------ | ---------------------------------------------------------------------------- |
| `SignCourse.swift` | What it shows and for how long. It's told what's new and what time it is     |
| `SignDrops.swift`  | Where the drops are on their way there                                       |
| `SignPlay.swift`   | Both together: another thread, a talk that needs the icon, how often to draw |
| `Sign.metal`       | Draws them, with the colours of `orb.json`                                   |

- A state stays for 0.6 s at least. Calls wait 0.5 s for the next one, an answer 0.9 s for more words, and
  typing ends 1.2 s after the last key. The agent's work goes before typing. While it waits for the
  person it doesn't work, so the sign rests.
- The view listens by itself. Never have a key or a word go through SwiftUI for it: the bar and the
  message box would be made anew.
- It's drawn 15 times a second while the agent thinks and 30 times on the way from one state to another,
  while it writes and with each key. A call that just runs takes one picture.
- A bar makes a picture and a title of a button, on the Mac as on an iPhone, and leaves out all that
  moves. A button with a style of its own and without a `Label` is shown as it is, on the same glass, if it's
  as large as one with a picture (`SignView.room`). New pictures would do, too, but on a Mac 30 a
  second take 12 % of a core, for the toolbar is laid out with each, rather than 3 %.
- As the button is pressed the drops hurry back to the icon, and the talk begins once they're there,
  0.15 s later. After it they set out from the icon again.
- The bar takes the button away before the orb shows, so `OrbFlight.keepSign` leaves the icon in its
  place until the talk's ground lies over it.
- With Reduce Motion each state is a still.

## From the app's icon and back

`way` goes from 0, the icon's sign without its tile, to 1, the drop as it then is, with its state and subject.
`opens` picks how: 0, the two circles meet; 1, the light swells and the lids part behind it. Without them (`way` 1)
nothing changes, to the pixel. It may turn round anywhere. `ways` in `orb.json` has the times.

In the app `OrbView` takes an `OrbArrival`. With one it fills the room it's given, so animate that room.

- It begins as the sign. `isHere` sends it to the orb, or back; `isHere: false` from the start is the button's sign.
- `.meets` gives way once the state is more than connecting: at once if it was so from the start, else in 0.12 s.
- Until there's a talk it's connecting, and on its way back it stays what it was. So end the talk and set `isHere`
  to false together, and take the view away after `OrbWay.back`.
- All orbs of a talk share an `OrbMemory`, so that one takes over from another unseen. `OrbFlight` moves the one
  that goes from a button to its place and back.
- With Reduce Motion the sign and the orb fade into each other.

## In the round

On Apple Vision Pro the orb is a body in the room. `OrbBody.metal` takes the field from `orb.shader` and lays a mesh
around it, anew for each frame: one point for each cell the skin goes through, moved onto the skin, and one face for
each edge between. So it's closed however the drops join and part, which `OrbBodyTests` checks. From the front it's the
orb of all other surfaces. With depth, connecting leans and sways, and working is two lids with a light between them.

The heights of the voice and the dents are the shader's own, all around the body (`skinAround`). They stay where they
are while it's spun. The cells are finer while a voice runs over it, for its smallest rings. Most of the room is far from
the skin, and there one place says enough for 64.

Its metal is `../Resources/OrbMetal.usda.txt`, a material for RealityKit. The room comes into it by itself. What the talk
is about is light of its own: `orbRoom` draws all that `mirrored` gives into one picture, and the material looks it up for each
eye. It ends in `.txt` so that Xcode copies it as it is.
