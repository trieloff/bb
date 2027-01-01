const TURNS = 48;

function turned(outline) {
  const [places, normals, spots, corners] = [[], [], [], []];
  for (let step = 1; step < outline.length; step++) {
    const [[r0, y0], [r1, y1]] = [outline[step - 1], outline[step]];
    const long = Math.hypot(r1 - r0, y1 - y0) || 1;
    const [out, up] = [(y1 - y0) / long, (r0 - r1) / long];
    const first = places.length / 3;
    for (let turn = 0; turn <= TURNS; turn++) {
      const at = (turn / TURNS) * 2 * Math.PI;
      const [x, z] = [Math.cos(at), Math.sin(at)];
      places.push(r0 * x, y0, r0 * z, r1 * x, y1, r1 * z);
      normals.push(out * x, up, out * z, out * x, up, out * z);
      spots.push(turn / TURNS, 1, turn / TURNS, 0);
      if (turn === TURNS) continue;
      const next = first + turn * 2;
      corners.push(next, next + 1, next + 2, next + 2, next + 1, next + 3);
    }
  }
  return { places, normals, spots, corners };
}

function crate([wide, high, deep]) {
  const [places, normals, spots, corners] = [[], [], [], []];
  const sides = [
    [
      [0, 0, 1],
      [1, 0, 0],
      [0, 1, 0],
    ],
    [
      [0, 0, -1],
      [-1, 0, 0],
      [0, 1, 0],
    ],
    [
      [1, 0, 0],
      [0, 0, -1],
      [0, 1, 0],
    ],
    [
      [-1, 0, 0],
      [0, 0, 1],
      [0, 1, 0],
    ],
    [
      [0, 1, 0],
      [1, 0, 0],
      [0, 0, -1],
    ],
    [
      [0, -1, 0],
      [1, 0, 0],
      [0, 0, 1],
    ],
  ];
  const half = [wide / 2, high / 2, deep / 2];
  for (const [front, right, up] of sides) {
    const first = places.length / 3;
    for (const [x, y] of [
      [-1, -1],
      [1, -1],
      [1, 1],
      [-1, 1],
    ]) {
      places.push(
        ...half.map((size, i) => size * (front[i] + x * right[i] + y * up[i])),
      );
      normals.push(...front);
      spots.push((x + 1) / 2, (1 - y) / 2);
    }
    corners.push(...[0, 1, 2, 0, 2, 3].map((corner) => first + corner));
  }
  return { places, normals, spots, corners };
}

const padded = (data, fill = 0) =>
  Buffer.concat([data, Buffer.alloc((4 - (data.length % 4)) % 4, fill)]);

function chunk(kind, data) {
  const head = Buffer.alloc(8);
  head.writeUInt32LE(data.length, 0);
  head.writeUInt32LE(kind, 4);
  return Buffer.concat([head, data]);
}

function glb(parts) {
  const [pieces, views, accessors] = [[], [], []];
  let length = 0;
  const view = (data) => {
    const piece = padded(data);
    pieces.push(piece);
    views.push({ buffer: 0, byteOffset: length, byteLength: data.length });
    length += piece.length;
    return views.length - 1;
  };
  const numbers = (values, type, count) => {
    const isIndex = type === "SCALAR";
    const data = Buffer.from(
      (isIndex ? Uint32Array : Float32Array).from(values).buffer,
    );
    const some = values.length / count;
    const all = [0, 1, 2].map((axis) =>
      values.filter((_, i) => i % 3 === axis),
    );
    accessors.push({
      bufferView: view(data),
      componentType: isIndex ? 5125 : 5126,
      count: some,
      type,
      ...(type === "VEC3" && {
        min: all.map((one) => Math.min(...one)),
        max: all.map((one) => Math.max(...one)),
      }),
    });
    return accessors.length - 1;
  };
  const [images, materials, primitives] = [[], [], []];
  for (const { shape, colour, metal, rough, glow, picture } of parts) {
    if (picture)
      images.push({ bufferView: view(picture), mimeType: "image/png" });
    materials.push({
      pbrMetallicRoughness: {
        baseColorFactor: [...colour, 1],
        metallicFactor: metal,
        roughnessFactor: rough,
        ...(picture && { baseColorTexture: { index: images.length - 1 } }),
      },
      ...(glow && { emissiveFactor: glow }),
    });
    primitives.push({
      attributes: {
        POSITION: numbers(shape.places, "VEC3", 3),
        NORMAL: numbers(shape.normals, "VEC3", 3),
        TEXCOORD_0: numbers(shape.spots, "VEC2", 2),
      },
      indices: numbers(shape.corners, "SCALAR", 1),
      material: materials.length - 1,
    });
  }
  const content = {
    asset: { version: "2.0" },
    scene: 0,
    scenes: [{ nodes: [0] }],
    nodes: [{ mesh: 0 }],
    meshes: [{ primitives }],
    materials,
    accessors,
    bufferViews: views,
    buffers: [{ byteLength: length }],
    ...(images.length && {
      images,
      textures: images.map((_, source) => ({ source })),
    }),
  };
  const body = Buffer.concat([
    chunk(0x4e4f534a, padded(Buffer.from(JSON.stringify(content)), 0x20)),
    chunk(0x004e4942, Buffer.concat(pieces)),
  ]);
  const head = Buffer.alloc(12);
  head.write("glTF", 0);
  head.writeUInt32LE(2, 4);
  head.writeUInt32LE(body.length + 12, 8);
  return Buffer.concat([head, body]);
}

export const lamp = () =>
  glb([
    {
      shape: turned([
        [0, 0],
        [0.42, 0],
        [0.42, 0.05],
        [0.38, 0.09],
        [0.05, 0.13],
        [0.04, 0.95],
        [0, 0.95],
      ]),
      colour: [0.72, 0.5, 0.2],
      metal: 1,
      rough: 0.28,
    },
    {
      shape: turned([
        [0.56, 0.72],
        [0.3, 1.25],
        [0.28, 1.25],
        [0.54, 0.72],
        [0.56, 0.72],
      ]),
      colour: [0.05, 0.3, 0.28],
      metal: 0,
      rough: 0.5,
    },
    {
      shape: turned([
        [0, 0.8],
        [0.1, 0.84],
        [0.13, 0.94],
        [0.1, 1.04],
        [0, 1.08],
      ]),
      colour: [1, 0.9, 0.7],
      metal: 0,
      rough: 1,
      glow: [1, 0.85, 0.55],
    },
  ]);

export const box = (picture) =>
  glb([
    {
      shape: crate([1.2, 0.76, 0.7]),
      colour: [1, 1, 1],
      metal: 0,
      rough: 0.45,
      picture,
    },
  ]);
