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
  "AAAAFGZ0eXBxdCAgAAACAHF0ICAAAAQBbW9vdgAAAGxtdmhkAAAAAAAAAAAAAAAAAAAD6AAAB9AAAQAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAAvR0cmFrAAAAXHRraGQAAAADAAAAAAAAAAAAAAABAAAAAAAAB9AAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAEAAAACAAAAAAAAkZWR0cwAAABxlbHN0AAAAAAAAAAEAAAfQAAAQAAABAAAAAAJsbWRpYQAAACBtZGhkAAAAAAAAAAAAAAAAAAAoAAAAUAB//wAAAAAALWhkbHIAAAAAbWhscnZpZGUAAAAAAAAAAAAAAAAMVmlkZW9IYW5kbGVyAAACF21pbmYAAAAUdm1oZAAAAAEAAAAAAAAAAAAAACxoZGxyAAAAAGRobHJ1cmwgAAAAAAAAAAAAAAAAC0RhdGFIYW5kbGVyAAAAJGRpbmYAAAAcZHJlZgAAAAAAAAABAAAADHVybCAAAAABAAABq3N0YmwAAACrc3RzZAAAAAAAAAABAAAAm2F2YzEAAAAAAAAAAQAAAABGRk1QAAACAAAAAgAAQACAAEgAAABIAAAAAAAAAAEMTGF2YyBsaWJ4MjY0AAAAAAAAAAAAAAAAAAAAAAAAAAAY//8AAAA1YXZjQwFkAAr/4QAYZ2QACqzZRBGwEQAAAwABAAADAAoPEiWWAQAGaOvjyyLA/fj4AAAAABBwYXNwAAAAAQAAAAEAAAAYc3R0cwAAAAAAAAABAAAACgAACAAAAAAUc3RzcwAAAAAAAAABAAAAAQAAAGBjdHRzAAAAAAAAAAoAAAABAAAQAAAAAAEAACgAAAAAAQAAEAAAAAABAAAAAAAAAAEAAAgAAAAAAQAAKAAAAAABAAAQAAAAAAEAAAAAAAAAAQAACAAAAAABAAAQAAAAABxzdHNjAAAAAAAAAAEAAAABAAAACgAAAAEAAAA8c3RzegAAAAAAAAAAAAAACgAAAuQAAAAPAAAADQAAAA0AAAANAAAAFQAAAA8AAAANAAAADQAAABUAAAAUc3RjbwAAAAAAAAABAAAEJQAAAJl1ZHRhAAAAkW1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAG1kdGEAAAAAAAAAAAAAAAAAAAAAMmtleXMAAAAAAAAAAQAAACJtZHRhY29tLmFwcGxlLnF1aWNrdGltZS5hdXRob3IAAAAyaWxzdAAAACoAAAABAAAAImRhdGEAAAABAAAAAFJlcGxheUtpdFJlY29yZGluZwAAAAh3aWRlAAADdW1kYXQAAAKtBgX//6ncRem95tlIt5Ys2CDZI+7veDI2NCAtIGNvcmUgMTY1IHIzMjIyIGIzNTYwNWEgLSBILjI2NC9NUEVHLTQgQVZDIGNvZGVjIC0gQ29weWxlZnQgMjAwMy0yMDI1IC0gaHR0cDovL3d3dy52aWRlb2xhbi5vcmcveDI2NC5odG1sIC0gb3B0aW9uczogY2FiYWM9MSByZWY9MyBkZWJsb2NrPTE6MDowIGFuYWx5c2U9MHgzOjB4MTEzIG1lPWhleCBzdWJtZT03IHBzeT0xIHBzeV9yZD0xLjAwOjAuMDAgbWl4ZWRfcmVmPTEgbWVfcmFuZ2U9MTYgY2hyb21hX21lPTEgdHJlbGxpcz0xIDh4OGRjdD0xIGNxbT0wIGRlYWR6b25lPTIxLDExIGZhc3RfcHNraXA9MSBjaHJvbWFfcXBfb2Zmc2V0PS0yIHRocmVhZHM9NCBsb29rYWhlYWRfdGhyZWFkcz0xIHNsaWNlZF90aHJlYWRzPTAgbnI9MCBkZWNpbWF0ZT0xIGludGVybGFjZWQ9MCBibHVyYXlfY29tcGF0PTAgY29uc3RyYWluZWRfaW50cmE9MCBiZnJhbWVzPTMgYl9weXJhbWlkPTIgYl9hZGFwdD0xIGJfYmlhcz0wIGRpcmVjdD0xIHdlaWdodGI9MSBvcGVuX2dvcD0wIHdlaWdodHA9MiBrZXlpbnQ9MjUwIGtleWludF9taW49NSBzY2VuZWN1dD00MCBpbnRyYV9yZWZyZXNoPTAgcmNfbG9va2FoZWFkPTQwIHJjPWNyZiBtYnRyZWU9MSBjcmY9MjMuMCBxY29tcD0wLjYwIHFwbWluPTAgcXBtYXg9NjkgcXBzdGVwPTQgaXBfcmF0aW89MS40MCBhcT0xOjEuMDAAgAAAAC9liIQAE//+6uP8yyqY3NesEKVQ2FbldTT0hJEwhbL/gfWzNCBfuPO4ZhArfA0KyQAAAAtBmiRsQS/+tSqCFgAAAAlBnkJ4gh8AbEEAAAAJAZ5hdEP/ANmAAAAACQGeY2pD/wDZgQAAABFBmmhJqEFomUwIIf/+qlUELQAAAAtBnoZFESwQ/wBsQQAAAAkBnqV0Q/8A2YEAAAAJAZ6nakP/ANmAAAAAEUGaqUmoQWyZTAh///6plg2Y",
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
