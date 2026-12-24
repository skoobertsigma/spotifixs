#include "TabScene.metalh"

float oval(float2 p, float2 radii) {
    return (length(p / radii) - 1.0f) * min(radii.x, radii.y);
}

float coverage(float d) {
    return 1.0f - smoothstep(-0.56f, 0.56f, d);
}

float perch(float4 slot, float4 glass, float width) {
    float mid = slot.x + 0.5f * slot.z;
    float side = clamp(slot.z * width * 0.32f, 12.0f, 28.0f);
    return mid * width + (mid > glass.x + glass.z * 0.78f ? -side : side);
}

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Pane pane = paneAt(pos,f);
    if (pane.clip <= 0.0f) return float4(0.0f);
    float2 p = pane.screen;
    float4 lit = f.elementRects[28];
    if (lit.z <= 0.0f) lit = f.elementRects[22];
    if (lit.z <= 0.0f) return float4(0.0f);
    // Perch beside the icon, inside the selected tab. A compact or split
    // tab has less room. Its companion scales down alongside it.
    float2 size = lit.zw * f.viewSize;
    float scale = clamp((size.x * 0.5f - 14.0f) / 52.0f, 0.29f, 0.56f);
    float top = (lit.y + lit.w) * f.viewSize.y;
    float4 other = f.elementRects[17];
    float4 glass = other.z > 0.0f && lit.x + 0.5f * lit.z >= other.x ? other : f.elementRects[16];
    if (glass.z <= 0.0f) return float4(0.0f);
    float x = perch(lit, glass, f.viewSize.x);
    float leap = 0.0f;
    if (f.barTab.z < 0.48f) {
        float t = saturate(f.barTab.z / 0.48f);
        if (f.barTab.x >= 0.0f && f.barTab.x < 6.0f) {
            float4 old = f.elementRects[22 + int(f.barTab.x)];
            float prev = old.x + 0.5f * old.z;
            if (old.z > 0.0f && prev >= glass.x && prev <= glass.x + glass.z)
                x = mix(perch(old, glass, f.viewSize.x), x, smoothstep(0.0f, 1.0f, t));
        }
        leap = 32.0f * t * (1.0f - t);
        scale *= 1.0f - 1.4f * t * (1.0f - t);
    }
    float bounce = f.paramSlots.w * f.playing * (4.3f*f.beat + 0.35f*sin(4.0f*f.time));
    float2 delta = p - float2(x, top - min(20.0f, size.y * 0.34f) + leap + bounce);
    float2 q = delta / scale;
    // One companion. Its orbital wake can reach the glass above or beside it.
    float4 wakeColor = float4(0.0f);
    if (f.elementRects[0].z > 0.0f) {
        float radius = length(delta);
        float trail = beatFront(radius, 14.0f, f);
        float arc = soft((radius - 13.0f - 230.0f * f.barTab.z)/4.0f);
        float shine = saturate(trail + arc) * (0.09f + 0.6f * soft(pane.edge/6.0f));
        float3 tint = mix(f.color0.rgb, f.color1.rgb, saturate(radius / 160.0f));
        wakeColor = float4(tint * shine, shine) * pane.clip;
    }
    if (pane.mini || abs(q.x) > 28.0f || abs(q.y) > 24.0f) return wakeColor;

    // The cover colors light the cat and its moon. The moon moves in
    // front of and behind its helmet as the cat follows the selected tab.
    float2 plane = float2(0.97f * q.x - 0.24f * q.y, 0.24f * q.x + 0.97f * q.y);
    float ring = coverage(abs(oval(plane, float2(22.0f, 7.5f))) - 1.15f);
    float angle = f.time * 1.9f;
    float moon = coverage(length(plane - float2(22.0f * cos(angle), 7.5f * sin(angle))) - 3.1f);
    float3 gold = f.color1.rgb;
    float3 glow = mix(f.color0.rgb, f.paramSlots.rgb, 0.08f) + 0.16f*f.beat;
    glow = clamp(glow, float3(0.0f), float3(1.0f));
    float alpha = max(ring, moon);
    float3 ink = mix(glow, gold, moon);

    float2 a = float2(abs(q.x), q.y);
    float ear = max(max(a.x - 13.0f, 7.0f - a.y), 0.73f * (a.y - 15.0f) - a.x + 9.0f);
    ear = max(ear, a.y - 15.0f - 0.38f * (a.x - 13.0f));
    float face = min(oval(q, float2(15.0f, 12.8f)), ear);
    float3 fur = mix(0.12f*f.color0.rgb, (0.42f+0.21f*f.beat)*gold, saturate(q.y / 25.0f + 0.5f));
    fur = mix(fur, gold, coverage(ear + 1.65f) * smoothstep(8.8f, 10.6f, q.y));
    float eye = oval(a - float2(5.9f, 1.2f), float2(1.65f, 2.75f));
    if (f.playing < 0.5f || fract(f.time * 0.31f) < 0.045f)
        eye = max(abs(a.y - 0.22f * (a.x - 5.9f) * (a.x - 5.9f)) - 0.62f, abs(a.x - 5.9f) - 2.4f);
    fur = mix(fur, glow, coverage(eye));
    fur = mix(fur, gold, coverage(a.x + abs(a.y + 1.9f) - 1.65f));
    fur = mix(fur, glow, 0.55f * coverage(oval(a - float2(9.2f, -2.0f), float2(2.1f, 1.1f))));
    float border = coverage(face - 1.75f);
    ink = mix(ink, mix(glow, fur, coverage(face)), border);
    alpha = max(alpha, border);
    if (plane.y < 0.0f) ink = mix(ink, glow, ring);
    if (sin(angle) < 0.0f) ink = mix(ink, gold, moon);
    return float4(ink * alpha, alpha) * pane.clip + wakeColor * (1.0f - alpha);
}
