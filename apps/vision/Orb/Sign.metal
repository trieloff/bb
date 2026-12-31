#include "OrbTokens.h"

/// The sign of the button to talk while its thread is at work: the two drops of the app's icon, flat,
/// with the colours of `orb.json`. `SignDrops.swift` says where they are; at rest it's the picture
/// `TalkSign`. `p` is as in `orb.shader`, where that goes from -0.833 to 0.833.
struct Pose {
    float2 room;    // one pixel, and how far the picture goes from its middle
    float4 light;   // x, y, its radius, and how far there's an eye
    float4 flow;    // how far they're one stream and each has its own light side, and how much they join
};

constant int DROPS = 8;
/// By how much of a pixel the system makes the picture smaller, as it's scaled down.
constant float SHRINK = 0.22;

struct SignPlace {
    float4 at [[position]];
    float2 p;
};

/// One triangle over all of it.
vertex SignPlace signPlace(uint index [[vertex_id]], constant Pose &o [[buffer(0)]]) {
    float2 corner = float2(index == 1 ? 3.0 : -1.0, index == 2 ? 3.0 : -1.0);
    return { float4(corner, 0, 1), corner * o.room.y };
}

static float inside(float away, float w) { return 1.0 - smoothstep(-w, w, away); }

static float joined(float a, float b, float k) {
    if (k <= 0.0001) { return min(a, b); }
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

/// As `painted` in `orb.shader` has them, lightest where they meet.
static float3 blueAt(float far) {
    return mix(mix(BLUE_LIGHT, BLUE, smoothstep(0.0, 0.35, far)), BLUE_RIM, smoothstep(0.3, 1.0, far));
}
static float3 greenAt(float far) {
    return mix(mix(GREEN_LIGHT, GREEN, smoothstep(0.0, 0.35, far)), GREEN_RIM, smoothstep(0.3, 1.0, far));
}

static float4 sign(float2 p, constant Pose &o, constant float4 *drops, float w) {
    float2 a = drops[0].xy, b = drops[1].xy, middle = (a + b) * 0.5;
    float stream = o.flow.x, single = o.flow.y;
    float away = 10.0, blue = 0.0, far = 0.0, all = 0.0;
    // How far it is from the middle of the icon, which both share.
    float shared = clamp((length(p - middle) / 0.52 - 0.35) / 1.1, 0.0, 1.0);
    for (int i = 0; i < DROPS; i++) {
        float4 drop = drops[i];
        if (drop.z < 0.01) { continue; }
        float2 q = p - drop.xy;
        float each = length(q) - drop.z;
        // Where they run into each other, each has its share of the colour.
        float share = exp(-max(each, -0.2) * 40.0);
        float own = 0.95 * clamp(length(q / drop.z - float2(-0.10, 0.22)) - 0.12, 0.0, 1.0);
        far += share * mix(shared, own, single);
        blue += share * smoothstep(-0.015, 0.015, q.y - drop.w * drop.z);
        all += share;
        away = i == 0 ? each : joined(away, each, o.flow.z);
    }
    if (stream > 0.01) {
        float2 q = p - a, d = b - a;
        float each = length(q - d * clamp(dot(q, d) / max(dot(d, d), 1e-6), 0.0, 1.0)) - 0.12 * stream;
        float share = exp(-max(each, -0.2) * 40.0);
        far += share * 0.35;
        blue += share * smoothstep(-0.015, 0.015, p.y - middle.y);
        all += share;
        away = joined(away, each, 0.16);
    }
    if (away > w || all <= 0.0) { return float4(0.0); }
    far /= all;
    blue /= all;
    float3 c = mix(greenAt(far), blueAt(far), blue);

    // The eye, where both are.
    float da = length(p - a) - drops[0].z, db = length(p - b) - drops[1].z;
    float isIn = inside(da, w) * inside(db, w) * o.light.w;
    float gleam = (length(p - o.light.xy) - o.light.z) / 0.52;
    float isLit = smoothstep(0.0, 0.05, o.light.z);
    c = mix(c, mix(NAVY_DEEP, BLUE_DEEP * 0.55, 0.45), isIn);
    c = mix(c, GREEN_PALE, isIn * isLit * exp(-max(gleam, 0.0) * 4.2));
    c = mix(c, float3(1.0), isIn * isLit * inside(gleam * 0.52 + SHRINK * o.room.x, w));
    float line = min(abs(da), abs(db));
    c = mix(c, float3(1.0), 0.38 * o.light.w * mix(0.6, 1.0, isIn) * (1.0 - smoothstep(0.0, 2.2 * w + 0.012, line)));
    return float4(c, 1.0) * inside(away + SHRINK * o.room.x, w);
}

fragment float4 signPicture(SignPlace in [[stage_in]], constant Pose &o [[buffer(0)]], constant float4 *drops [[buffer(1)]]) {
    // Smooth at this size only if it's drawn finer: `TalkSign` is made that way, too.
    float4 sum = float4(0.0);
    for (int i = 0; i < 16; i++) {
        float2 part = (float2(i % 4, i / 4) + 0.5) / 4.0 - 0.5;
        sum += sign(in.p + part * o.room.x, o, drops, o.room.x / 8.0);
    }
    return saturate(sum / 16.0);
}
