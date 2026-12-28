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

export async function takeShots({ device, names }) {
  const folder = await mkdtemp(path.join(os.tmpdir(), "stand-in-shots-"));
  try {
    const files = names.map((name) => path.join(folder, `${name}.png`));
    await Promise.all(
      files.map((file, index) =>
        writeFile(
          file,
          asScreenshot(pictureAt(`/demo/pictures/${names[index]}.png`)),
        ),
      ),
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
