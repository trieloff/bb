import { createHash } from "node:crypto";

const PATH = "/api/v1/plugins/audio/http/voice";
const HANDSHAKE = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
const TEXT = 1;
const BINARY = 2;
const CLOSE = 8;
const PING = 9;
const PONG = 10;
const BREAKS_AFTER = 1500;
const SUBJECT = {
  threadId: "thr_demo00000001",
  entryId: "question:thr_flock_harbor:31",
};
const RATE = 24_000;

const SPEECH = Array.from({ length: 40 }, (_, piece) => {
  const sound = Buffer.alloc(RATE / 5);
  const peak = 6000 + 5000 * Math.sin(piece * 1.3);
  for (let at = 0; at < sound.length; at += 2)
    sound.writeInt16LE(Math.round(peak * Math.sin(at / 40)), at);
  return sound;
});

const WORDS = [
  ["Harbor asks ", "which teal."],
  ["You said the bright one. ", "Harbor has it now."],
];

let breaksLeft = 1;
let said = 0;
let isMissing = false;
export const restoreLine = (talks) => {
  breaksLeft = 1;
  said = 0;
  isMissing = talks === "none";
};

export const isLine = (request) => request.url === PATH;

function frame(kind, payload) {
  const size = payload.length;
  const head =
    size < 126
      ? Buffer.from([0x80 | kind, size])
      : Buffer.from([0x80 | kind, 126, size >> 8, size & 255]);
  return Buffer.concat([head, payload]);
}

function nextFrame(bytes) {
  if (bytes.length < 2) return null;
  let size = bytes[1] & 127;
  let at = 2;
  if (size === 126) {
    if (bytes.length < 4) return null;
    size = bytes.readUInt16BE(2);
    at = 4;
  } else if (size === 127) {
    if (bytes.length < 10) return null;
    size = Number(bytes.readBigUInt64BE(2));
    at = 10;
  }
  const isMasked = (bytes[1] & 128) !== 0;
  const start = at + (isMasked ? 4 : 0);
  if (bytes.length < start + size) return null;
  const payload = Buffer.from(bytes.subarray(start, start + size));
  if (isMasked)
    for (let index = 0; index < size; index += 1)
      payload[index] ^= bytes[at + (index % 4)];
  return {
    kind: bytes[0] & 15,
    payload,
    rest: bytes.subarray(start + size),
  };
}

export function holdLine(request, socket, head, hear) {
  if (isMissing) {
    socket.end("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n");
    return;
  }
  const key = request.headers["sec-websocket-key"];
  const accept = createHash("sha1")
    .update(key + HANDSHAKE)
    .digest("base64");
  socket.write(
    `HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`,
  );
  const tell = (message) =>
    socket.write(frame(TEXT, Buffer.from(JSON.stringify(message))));
  let sound = 0;
  const receive = {
    start({ view }) {
      hear({ line: "start", about: view.threadId });
      tell({ type: "ready", provider: "Stand-in", providerId: "openai" });
      tell({ type: "subject", subject: SUBJECT });
      const words = WORDS[Math.min(said, WORDS.length - 1)];
      said += 1;
      const itemId = `item_${said}`;
      tell({ type: "item", itemId });
      for (const text of words)
        tell({ type: "transcript", role: "agent", itemId, text, final: false });
      for (const sound of SPEECH) socket.write(frame(BINARY, sound));
      if (breaksLeft > 0) {
        breaksLeft -= 1;
        setTimeout(() => socket.destroy(), BREAKS_AFTER);
        return;
      }
      tell({
        type: "answer",
        id: "answer_1",
        entryId: SUBJECT.entryId,
        label: "Teal",
        to: "Harbor",
        undoMs: 30_000,
      });
    },
    text() {},
    undo({ answerId }) {
      hear({ line: "undo", answerId });
      tell({ type: "answer_undone", id: answerId });
    },
    answered({ entryId, label, isUndone }) {
      hear({ line: "answered", entryId, label, isUndone });
    },
    view({ view }) {
      hear({ line: "view", about: view.threadId });
    },
    stop() {
      hear({ line: "stop", sound: sound > 0 });
    },
  };
  let bytes = head;
  const read = (chunk) => {
    bytes = Buffer.concat([bytes, chunk]);
    for (let next = nextFrame(bytes); next; next = nextFrame(bytes)) {
      bytes = next.rest;
      if (next.kind === TEXT) {
        const message = JSON.parse(next.payload);
        receive[message.type]?.(message);
      }
      if (next.kind === BINARY) sound += next.payload.length;
      if (next.kind === PING) socket.write(frame(PONG, next.payload));
      if (next.kind === CLOSE) socket.end(frame(CLOSE, next.payload));
    }
  };
  socket.on("data", read);
  socket.on("error", () => socket.destroy());
}
