import { execFile } from "node:child_process";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { promisify } from "node:util";
import { chunk, pictureAt } from "./stand-in-pictures.mjs";

const HEADER_END = 33;
const EXIF_POINTER = 0x8769;
const USER_COMMENT = 0x9286;
const LONG = 4;
const UNDEFINED = 7;

function directory(tag, type, count, value) {
  const bytes = Buffer.alloc(18);
  bytes.writeUInt16BE(1, 0);
  bytes.writeUInt16BE(tag, 2);
  bytes.writeUInt16BE(type, 4);
  bytes.writeUInt32BE(count, 6);
  bytes.writeUInt32BE(value, 10);
  return bytes;
}

function asScreenshot(picture) {
  const note = Buffer.from("ASCII\0\0\0Screenshot");
  const exif = Buffer.concat([
    Buffer.from([0x4d, 0x4d, 0, 42, 0, 0, 0, 8]),
    directory(EXIF_POINTER, LONG, 1, 26),
    directory(USER_COMMENT, UNDEFINED, note.length, 44),
    note,
  ]);
  return Buffer.concat([
    picture.subarray(0, HEADER_END),
    chunk("eXIf", exif),
    picture.subarray(HEADER_END),
  ]);
}

const RECORDING = Buffer.from(
  "AAAAFGZ0eXBxdCAgAAAAAHF0ICAAAAQbbW9vdgAAAGxtdmhkAAAAAAAAAAAAAAAAAAACWAAABLAAAQAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAAxl0cmFrAAAAXHRraGQAAAAPAAAAAAAAAAAAAAABAAAAAAAABLAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAEAAAACAAAAAAABEdGFwdAAAABRjbGVmAAAAAABAAAAAgAAAAAAAFHByb2YAAAAAAEAAAACAAAAAAAAUZW5vZgAAAAAAQAAAAIAAAAAAACRlZHRzAAAAHGVsc3QAAAAAAAAAAQAABLAAAAAAAAEAAAAAAk1tZGlhAAAAIG1kaGQAAAAAAAAAAAAAAAAAAAJYAAAEsFXEAAAAAAAxaGRscgAAAABtaGxydmlkZWFwcGwAAAAAAAAAABBDb3JlIE1lZGlhIFZpZGVvAAAB9G1pbmYAAAAUdm1oZAAAAAEAQIAAgACAAAAAADhoZGxyAAAAAGRobHJhbGlzYXBwbAAAAAAAAAAAF0NvcmUgTWVkaWEgRGF0YSBIYW5kbGVyAAAAJGRpbmYAAAAcZHJlZgAAAAAAAAABAAAADGFsaXMAAAABAAABfHN0YmwAAACQc3RzZAAAAAAAAAABAAAAgGF2YzEAAAAAAAAAAQAAAAAAAAAAAAACAAAAAgAAQACAAEgAAABIAAAAAAAAAAEFSC4yNjQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAY//8AAAAmYXZjQwFkAAv/4QALJ2QAC6xWUMEeBB0BAAQo7jyw/fj4AAAAAAAAAAAYc3R0cwAAAAAAAAABAAAABAAAASwAAAAwY3R0cwAAAAAAAAAEAAAAAQAAAAAAAAABAAACWAAAAAEAAAAAAAAAAf///agAAAAgY3NsZwAAAAAAAAJY///9qAAAAlgAAAAAAAAEsAAAABRzdHNzAAAAAAAAAAEAAAABAAAAEHNkdHAAAAAAIBAQGAAAABxzdHNjAAAAAAAAAAEAAAABAAAAAgAAAAEAAAAkc3RzegAAAAAAAAAAAAAABAAAAIwAAAAjAAAAGgAAABkAAAAYc3RjbwAAAAAAAAACAAAEPwAABO4AAACObWV0YQAAACJoZGxyAAAAAAAAAABtZHRhAAAAAAAAAAAAAAAAAAAAAAAya2V5cwAAAAAAAAABAAAAIm1kdGFjb20uYXBwbGUucXVpY2t0aW1lLmF1dGhvcgAAADJpbHN0AAAAKgAAAAEAAAAiZGF0YQAAAAEAAAAAUmVwbGF5S2l0UmVjb3JkaW5nAAAACHdpZGUAAADqbWRhdAAAADUGBS1HVkrcXExDP5TvxRE80UOoAQAAAwABAwAAAwABAgACh/8LAAADAAADAAAUggwDkSsBgAAAAE8luCAf3gjjxv9/cDbLSSqm3rRhnAAAp26fS/kTiuUtqvlIKjHw7X0EYTYTcjAg+9MAy8jQAGs2mg90OEAxw5hJFpvykyQfWsqgHZ/Aza0YAAAAHyHhDF/Eku94VQKkgu1okfxjtUJ21YAVqORVSjgL+UAAAAAWIaiChL+cVPtxmhFADDqby3FuDgfxQAAAABUBqMGP/6fK15GVOBaESrr1ZvuT8qY=",
  "base64",
);

function shot(name) {
  return name === "recording"
    ? { file: "recording.mov", data: RECORDING }
    : {
        file: `${name}.png`,
        data: asScreenshot(pictureAt(`/demo/pictures/${name}.png`)),
      };
}

export async function takeShots({ device, names }) {
  const folder = await mkdtemp(path.join(os.tmpdir(), "stand-in-shots-"));
  try {
    const shots = names.map(shot);
    const files = shots.map(({ file }) => path.join(folder, file));
    await Promise.all(
      shots.map(({ data }, index) => writeFile(files[index], data)),
    );
    await promisify(execFile)("/usr/bin/xcrun", [
      "simctl",
      "addmedia",
      device,
      ...files,
    ]);
  } finally {
    await rm(folder, { recursive: true });
  }
}
