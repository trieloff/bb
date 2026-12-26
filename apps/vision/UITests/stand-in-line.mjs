import { createHash } from "node:crypto";

const PATH = "/api/v1/plugins/audio/http/voice";
const HANDSHAKE = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
const TEXT = 1;
const BINARY = 2;
const CLOSE = 8;
const PING = 9;
const PONG = 10;
const BREAKS_AFTER = 1500;

let breaksLeft = 1;
export const restoreLine = () => {
  breaksLeft = 1;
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
    start() {
      hear({ line: "start" });
      tell({ type: "ready", provider: "Stand-in", providerId: "openai" });
      tell({ type: "item", itemId: "item_1" });
      const line = { type: "transcript", role: "agent", itemId: "item_1" };
      tell({ ...line, text: "Harbor asks ", final: false });
      tell({ ...line, text: "which teal.", final: false });
      socket.write(frame(BINARY, Buffer.alloc(4800)));
      if (breaksLeft > 0) {
        breaksLeft -= 1;
        setTimeout(() => socket.destroy(), BREAKS_AFTER);
      }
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
      if (next.kind === TEXT) receive[JSON.parse(next.payload).type]?.();
      if (next.kind === BINARY) sound += next.payload.length;
      if (next.kind === PING) socket.write(frame(PONG, next.payload));
      if (next.kind === CLOSE) socket.end(frame(CLOSE, next.payload));
    }
  };
  socket.on("data", read);
  socket.on("error", () => socket.destroy());
}
