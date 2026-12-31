#include "OrbTokens.h"

// The orb as a body in the room. What it looks like from the front is all in orb.shader; here
// it gets its back and sides, as a mesh around its field. OrbBody.swift runs these, one after
// the other, for each frame.
//
// A cube of cells lies around it, from -1.12 to 1.12 each way. Each cell the skin goes through has one
// point of the mesh, and each edge of the grid it goes through one face between four of those.
// So it's closed however the drops join and part.

namespace body {
// Its functions are in Orb.metal as well, and a library has each only once.
#include "orb.shader"

struct Room {
    uint cells;     // along each side of the cube
    uint points;    // as many as there's room for
    uint indices;
    float apart;    // how far the icon's two drops are from meeting, 1 when each is by itself
    float lean;     // how much of the depth is used: 0 is as flat as the pictures
};

struct Point {
    packed_float3 place;
    packed_float3 normal;
    packed_float4 paint; // a colour of its own, and how much of it there is over what it mirrors
};

inline float softMax(float a, float b, float k) { return -softMin(-a, -b, k); }

/// Turned around the upright axis, then around the one from left to right.
inline float3 turned(float3 p, float2 by) {
    float2 c = cos(by), s = sin(by);
    p = float3(c.x * p.x - s.x * p.z, p.y, s.x * p.x + c.x * p.z);
    return float3(p.x, c.y * p.y - s.y * p.z, s.y * p.y + c.y * p.z);
}

/// The light between the two drops of the icon, and its radius.
inline float4 pearlOf(Mark m) {
    return float4(float2(-0.20, 0.32) * m.drift * m.radius, 0.10 * (1.0 - m.ball), m.light * m.radius);
}

/// The icon in the round: two drops, open where they overlap, and in there its light.
inline float iconOf(float3 p, Mark m, float apart) {
    if (apart > 0.0) {
        // On their way each is by itself.
        m.radius *= 1.0 - 0.28 * apart;
        m.apart = mix(m.apart, 1.42, apart);
        m.light *= 1.0 - apart;
    }
    float2 a = axisOf(m);
    float up = length(p - float3(a, 0.0)), down = length(p + float3(a, 0.0));
    float d = softMin(up, down, 0.05) - m.radius;
    float open = max(length(p.xy - a), length(p.xy + a)) - m.radius;
    // The opening closes from its edge.
    float closed = m.ball * (m.radius * (1.0 - m.apart) + 0.10);
    d = softMax(d, -(open + closed), 0.09);
    float4 pearl = pearlOf(m);
    return pearl.w > 0.0 ? min(d, length(p - pearl.xyz) - pearl.w) : d;
}

/// What leans, and how far, around both axes. All of it closes with the loop.
inline float2 leanOf(float s, Orb o, Room room) {
    float t = TAU * phaseOf(s, o.time);
    if (s < 0.5) { return room.lean * float2(0.42 * sin(t), 0.62 + 0.10 * cos(t)); }
    if (isAtWork(s)) { return room.lean * float2(0.26 * sin(t), 0.20 * cos(t)); }
    return float2(0.0);
}

inline float stateOf(float s, float3 p, Orb o, Room room) {
    const float scale = 1.1;
    p = unturned(o, p);
    p = turned(p, leanOf(s, o, room));
    return isAtWork(s) ? iconOf(p, workOf(o), 0.0) : dropOf(s, p / scale, o) * scale;
}

/// How far the voice and the fingers push the skin out, all around: as `skinAt` in orb.shader. The
/// voice runs from the edge the person sees to the middle, and on the back alike.
inline float skinAround(float3 p, Orb o, Life life) {
    // Close to the middle, where drops are, no direction is far from any other.
    float3 n = p / sqrt(dot(p, p) + 0.004);
    float h = touchedAt(life, n) * mix(givesWay(o.from), givesWay(o.to), o.blend);
    float hears = isHearing(o);
    return hears > 0.0 ? h + heardAt(life, min(length(n.xy), 1.0)) * hears : h;
}

/// As `arriving` in orb.shader, with depth.
float field(float3 p, Orb o, Room room, Life life) {
    float d = stateOf(o.from, p, o, room);
    if (o.blend > 0.0) {
        float m = o.blend;
        d = mix(d, stateOf(o.to, p, o, room), m) - 0.055 * m * (1.0 - m);
    }
    if (o.alive > 0.5) { d -= skinAround(p, o, life); }
    if (o.way >= 1.0) { return d; }
    float a = iconOf(p, markAt(meeting(o), 0.0), room.apart), m = becoming(o);
    return m <= 0.0 ? a : mix(a, d, m) - 0.05 * m * (1.0 - m);
}

inline float3 slope(float3 p, Orb o, Room room, Life life, float e) {
    const float2 k = float2(1.0, -1.0);
    return k.xyy * field(p + k.xyy * e, o, room, life) + k.yyx * field(p + k.yyx * e, o, room, life)
        + k.yxy * field(p + k.yxy * e, o, room, life) + k.xxx * field(p + k.xxx * e, o, room, life);
}

/// Its light, and what that lights up around it.
inline float4 lit(float3 p, float3 n, float facing, Mark m, float2 lean, Orb o) {
    float4 pearl = pearlOf(m);
    if (pearl.w <= 0.0) { return float4(0.0); }
    float3 to = pearl.xyz - turned(p, lean);
    float away = length(to) - pearl.w;
    float isLit = smoothstep(0.0, 0.10, m.light) * (1.0 - m.ball);
    float3 pale = lightOf(mix(o.belowBefore, float4(1.0), 0.45), o.aboveBefore.w, mix(o.below, float4(1.0), 0.45), o.above.w, o.melt, GREEN_PALE);
    float self = 1.0 - smoothstep(0.010, 0.030, away);
    // Only what faces it. It's white, with a little colour where it turns away from the person.
    float near = 0.90 * exp(-max(away, 0.0) * 4.0) * smoothstep(-0.05, 0.60, dot(turned(n, lean), normalize(to)));
    float3 own = mix(pale, float3(1.0), smoothstep(0.10, 0.70, facing));
    return float4(mix(pale, own, self), 1.0) * max(self, near) * isLit;
}

/// A colour of its own over what it mirrors: the icon's, and its light.
float4 paintOf(float3 p, float3 n, Orb o, Room room) {
    float4 c = float4(0.0);
    float work = (isAtWork(o.from) ? 1.0 - o.blend : 0.0) + (isAtWork(o.to) ? o.blend : 0.0);
    if (work > 0.0) { c = lit(unturned(o, p), unturned(o, n), n.z, workOf(o), leanOf(2.0, o, room), o); }
    if (o.way < 1.0) {
        Mark m = markAt(meeting(o), 0.0);
        float metal = smoothstep(0.0, 0.34, o.way);
        Orb icon = iconLit(o);
        float4 light = room.apart > 0.0 ? float4(0.0) : lit(p, n, n.z, m, float2(0.0), metal < 1.0 ? icon : o);
        float4 ground = float4(painted(p.xy, m), 1.0) * (1.0 - metal);
        c = mix(over(light, ground), c, becoming(o));
    }
    return c;
}

/// The colours are a screen's. The room's light counts evenly.
inline float3 even(float3 c) { return select(pow((c + 0.055) / 1.055, 2.4), c / 12.92, c < 0.04045); }

inline uint cornerAt(uint3 at, uint n) { return (at.z * (n + 1) + at.y) * (n + 1) + at.x; }
inline uint cellAt(uint3 at, uint n) { return (at.z * n + at.y) * n + at.x; }
/// It swings and gives way, and what's beyond the cube would be cut off.
#define REACH 1.12
inline float3 placeOf(float3 at, uint n) { return (at / float(n) * 2.0 - 1.0) * REACH; }
}

using namespace body;

kernel void orbField(
    constant Orb &o [[buffer(0)]], constant Room &room [[buffer(1)]], device float *field [[buffer(2)]],
    Life life [[buffer(7)]], threadgroup float &around [[threadgroup(0)]], uint3 at [[thread_position_in_grid]],
    uint3 group [[threadgroup_position_in_grid]], uint index [[thread_index_in_threadgroup]]
) {
    // Most of the room is far from the skin. There one place says enough for all 4 x 4 x 4.
    uint n = room.cells;
    if (index == 0) { around = body::field(placeOf(float3(group) * 4.0 + 1.5, n), o, room, life); }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    float far = 3.0 * 2.6 * 2.0 * REACH / float(n);
    field[cornerAt(at, n)] = abs(around) > far ? around : body::field(placeOf(float3(at), n), o, room, life);
}

kernel void orbPoints(
    constant Orb &o [[buffer(0)]], constant Room &room [[buffer(1)]], device const float *field [[buffer(2)]],
    device uint *cells [[buffer(3)]], device atomic_uint *counts [[buffer(4)]], device Point *points [[buffer(5)]],
    Life life [[buffer(7)]], uint3 at [[thread_position_in_grid]]
) {
    uint n = room.cells;
    float d[8];
    uint inside = 0;
    for (uint i = 0; i < 8; i++) {
        d[i] = field[cornerAt(at + uint3(i & 1, i >> 1 & 1, i >> 2), n)];
        inside += d[i] < 0.0;
    }
    device uint &cell = cells[cellAt(at, n)];
    cell = 0;
    if (inside == 0 || inside == 8) { return; }
    uint index = atomic_fetch_add_explicit(&counts[0], 1, memory_order_relaxed);
    if (index >= room.points) { return; }
    cell = index;
    // In the middle of where the skin goes through the cell's edges.
    float3 sum = float3(0.0);
    float all = 0.0;
    for (uint i = 0; i < 8; i++) {
        for (uint bit = 1; bit < 8; bit <<= 1) {
            uint j = i | bit;
            if (j == i || (d[i] < 0.0) == (d[j] < 0.0)) { continue; }
            float3 a = float3(i & 1, i >> 1 & 1, i >> 2), b = float3(j & 1, j >> 1 & 1, j >> 2);
            sum += mix(a, b, d[i] / (d[i] - d[j]));
            all += 1.0;
        }
    }
    float side = 2.0 * REACH / float(n);
    float3 p = placeOf(float3(at) + sum / all, n);
    // And from there onto the skin itself, so that few cells are enough.
    float3 start = p;
    for (int i = 0; i < 2; i++) {
        float3 s = slope(p, o, room, life, 0.004) / 0.016;
        p -= s * body::field(p, o, room, life) / max(dot(s, s), 0.05);
    }
    p = start + clamp(p - start, -0.5 * side, 0.5 * side);
    points[index].place = p;
    float3 normal = normalize(slope(p, o, room, life, 0.006) + float3(0.0, 0.0, 1e-7));
    points[index].normal = normal;
    float4 paint = saturate(paintOf(p, normal, o, room));
    points[index].paint = float4(even(paint.rgb / max(paint.a, 1e-4)) * paint.a, paint.a);
}

kernel void orbFaces(
    constant Room &room [[buffer(1)]], device const float *field [[buffer(2)]], device const uint *cells [[buffer(3)]],
    device atomic_uint *counts [[buffer(4)]], device uint *indices [[buffer(6)]],
    uint3 at [[thread_position_in_grid]]
) {
    uint n = room.cells;
    bool isIn = field[cornerAt(at, n)] < 0.0;
    for (uint axis = 0; axis < 3; axis++) {
        uint3 along = uint3(axis == 0, axis == 1, axis == 2), u = along.zxy, v = along.yzx;
        // Of the four cells around the edge.
        uint across = at[(axis + 1) % 3], up = at[(axis + 2) % 3];
        if (at[axis] >= n || across == 0 || up == 0 || across >= n || up >= n) { continue; }
        if ((field[cornerAt(at + along, n)] < 0.0) == isIn) { continue; }
        uint first = atomic_fetch_add_explicit(&counts[1], 6, memory_order_relaxed);
        if (first + 6 > room.indices) { continue; }
        uint a = cells[cellAt(at - u - v, n)], b = cells[cellAt(at - v, n)], c = cells[cellAt(at, n)], d = cells[cellAt(at - u, n)];
        if (!isIn) { uint swap = b; b = d; d = swap; }
        indices[first] = a; indices[first + 1] = b; indices[first + 2] = c;
        indices[first + 3] = a; indices[first + 4] = c; indices[first + 5] = d;
    }
}

/// All around the drop, as it's mirrored: in the middle what lies towards the person, and at the
/// edge what lies behind. The far side itself is the material's, as that depends on the eye.
kernel void orbRoom(
    constant Orb &o [[buffer(0)]], Picture about [[texture(0)]], texture2d<half, access::write> out [[texture(1)]],
    uint2 at [[thread_position_in_grid]]
) {
    float2 m = (float2(at) + 0.5) / float2(out.get_width(), out.get_height()) * 2.0 - 1.0;
    m.y = -m.y;
    m *= min(1.0, 0.82 / max(length(m), 0.001));
    float q = dot(m, m);
    float3 r = float3(2.0 * m * sqrt(1.0 - q), max(1.0 - 2.0 * q, -0.35));
    out.write(half4(float4(even(saturate(mirrored(r, o, about))), 1.0)), at);
}

/// The sign for Muted, for its front.
kernel void orbSign(texture2d<half, access::write> out [[texture(0)]], uint2 at [[thread_position_in_grid]]) {
    float side = float(out.get_width());
    float2 p = (float2(at) + 0.5) / side * 2.0 - 1.0;
    float d = microphone((float2(p.x, -p.y) + float2(0.0, 0.03)) / 0.72).x * 0.72;
    out.write(half4(1.0 - smoothstep(-2.0 / side, 2.0 / side, d)), at);
}
