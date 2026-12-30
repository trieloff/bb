# The concepts of DoubbleVision

![One of the three diagrams from afar: a thread in the middle, around it the project, what waits for you, the conversation and GitHub, all with small pictures](preview.webp)

One endless page with every concept of the app and a picture of each way it shows: a
thread in Work, in Search, on the watch, on the Lock Screen. It's there to see what's
missing and what doesn't fit together.

GitHub only shows its source. To look at it, serve this folder and open
<http://localhost:8941>:

```sh
python3 -m http.server 8941 -b 127.0.0.1 -d apps/vision/docs/concepts
```

Drag and pinch or scroll to move around, or press 0 to 4. The buttons show the pictures
of one device. An address can end in a diagram, a concept or a finding:
`#what`, `#thread`, `#f7`.

## The three diagrams

They follow the [Fundamental Modeling Concepts](http://www.fmc-modeling.org):

- **Who does what**: you, the app's screens, bb and its plugins, the agents. What does
  something has corners, what keeps something is round.
- **What happens**: the life of a thread, and how something waits for you. Steps have
  corners, states are round.
- **What there is**: threads, projects, messages and what they have to do with each other. An
  arrow points to the one that each has exactly one of. A triangle says that each is exactly
  one of those below it.

Things alike stand side by side with the same places in the same order, so a gap shows.

## The findings

What didn't fit, with the pictures that show it, what was decided, and the issue. A number
without a finding was dropped.

## Changing it

The pictures are of 27 to 29 December 2026, with the made-up data of the tests. They don't
follow the app by themselves.

| File          | Has                                                             |
| ------------- | --------------------------------------------------------------- |
| `data.js`     | The concepts, their words, signs and pictures, and the findings |
| `diagrams.js` | What's linked with what, and the steps and states               |
| `canvas.js`   | Where everything goes, and moving around                        |
| `img`         | The pictures                                                    |
| `sizes.json`  | How wide and high each picture is shown                         |
| `sign`        | The signs, as masks                                             |

A new picture goes into `img` as WebP, its size into `sizes.json`, and its name to its concept
in `data.js`. A picture without a size is left out, and the browser's console says so. Only
take pictures of made-up data: this repository is public.
