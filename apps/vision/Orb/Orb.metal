#include "OrbTokens.h"
#include "orb.shader"

/// For SwiftUI's colorEffect; see OrbView.swift.
[[ stitchable ]] half4 orbLook(
    float2 at, half4 ignored, float4 room, float3 what /* from, to, blend */,
    float4 how /* time, day, small, zoom */, float4 early, float4 late,
    float4 above, float4 below, float4 aboveBefore, float4 belowBefore, float melt, float2 way /* and opens */,
    float alive, float4 spin, device const float *life, int count, texture2d<half> about
) {
    Orb o;
    o.from = what.x; o.to = what.y; o.blend = what.z;
    o.time = how.x; o.day = how.y; o.small = how.z;
    float side = min(room.z, room.w);
    // Two pixels a point; a little soft at 3x, which nobody sees on metal.
    o.fine = 1.0 / side / how.w;
    o.early = early; o.late = late;
    o.above = above; o.below = below; o.aboveBefore = aboveBefore; o.belowBefore = belowBefore; o.melt = melt;
    o.way = way.x; o.opens = way.y;
    o.alive = alive; o.spin = spin; o.skin = 0.0; o.slope = float2(0.0);
    float2 p = (at - room.xy - room.zw * 0.5) / side * 2.0 / how.w;
    return half4(saturate(orb(o, float2(p.x, -p.y), about, life)));
}
