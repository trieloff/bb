import { describe, expect, it } from "vitest";
import { describePictures } from "../src/pictures.js";

const base = {
  threadId: "thr_demo",
  turnId: null,
  sourceSeqStart: 1,
  sourceSeqEnd: 1,
  startedAt: 1000,
  createdAt: 1000,
};

function picture(id: string, path: string | null) {
  return { ...base, id, kind: "work", workKind: "image-view", path };
}

function message(
  role: "user" | "assistant",
  text: string,
  imageUrls: string[] = [],
  localImagePaths: string[] = [],
) {
  return {
    ...base,
    id: text,
    kind: "conversation",
    role,
    text,
    attachments: {
      imageUrls,
      localImagePaths,
      localFilePaths: [],
      localFileDetails: [],
    },
  };
}

function pictures(...rows: object[]): unknown {
  return JSON.parse(describePictures(JSON.stringify({ rows })));
}

describe("describePictures", () => {
  it("has the latest first, each once", () => {
    expect(
      pictures(
        picture("a", "/shop/one.png"),
        message("user", "Like this", ["data:image/png;base64,AA"], ["two.png"]),
        picture("b", "/shop/three.png"),
        picture("c", "/shop/one.png"),
      ),
    ).toEqual([
      "/shop/one.png",
      "/shop/three.png",
      "two.png",
      "data:image/png;base64,AA",
    ]);
  });

  it("has one that was sent and then read only once", () => {
    expect(
      pictures(
        message("user", "Look", [], ["garden-17-ab.png"]),
        picture("a", "/store/files/garden-17-ab.png"),
        picture("b", "/store/files/shed.png"),
      ),
    ).toEqual(["/store/files/shed.png", "garden-17-ab.png"]);
  });

  it("finds those inside of a turn and in an answer's text", () => {
    expect(
      pictures(
        {
          ...base,
          id: "turn",
          kind: "turn",
          children: [picture("a", "/shop/one.png"), picture("b", null)],
        },
        message("assistant", 'Done: ![The page](/shop/two.png "Two").'),
      ),
    ).toEqual(["/shop/two.png", "/shop/one.png"]);
  });

  it("has as many as are asked for", () => {
    const rows = ["a", "b", "c", "d", "e"].map((name) =>
      picture(name, `/shop/${name}.png`),
    );
    expect(pictures(...rows)).toHaveLength(4);
    const all = JSON.parse(describePictures(JSON.stringify({ rows }), 60));
    expect(all).toHaveLength(5);
  });

  it("leaves out films and models, as a cover can't show them", () => {
    expect(
      pictures(
        picture("a", "/shop/one.png"),
        message("assistant", "![Tour](/shop/tour.MP4) ![Lamp](/shop/lamp.glb)"),
        picture("b", "/shop/lamp.stl"),
      ),
    ).toEqual(["/shop/one.png"]);
  });

  it("leaves those of other servers alone", () => {
    expect(
      pictures(
        message("assistant", "![A](https://example.com/a.png)", [
          "https://example.com/b.png",
        ]),
        message("user", "Write ![A](/not/shown.png)"),
      ),
    ).toEqual([]);
  });
});
