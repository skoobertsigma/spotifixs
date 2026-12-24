#include "TabScene.metalh"

float ring(float travel) {
    float distanceToRing = abs(travel - round(travel));
    return 1.0f - smoothstep(0.0f, 0.13f, distanceToRing);
}

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Pane pane = paneAt(pos,f);
    if (pane.clip <= 0.0f) return float4(0.0f);
    float2 span = f.barRect.zw;
    float2 local = pane.screen - f.barRect.xy;
    float inset = pane.edge;
    float clip = pane.clip;
    float rim = 1.0f - smoothstep(0.8f, 3.0f, inset);
    float bevel = 1.0f - smoothstep(1.0f, 11.0f, inset);
    float2 q = pane.screen - tabCenter(f);
    // Open the ellipse vertically when the player sits above the tabs.
    float stretch = f.barRect.w > f.elementRects[16].w*f.viewSize.y + 12.0f ? 1.12f : 2.75f;
    float radius = length(float2(q.x, q.y * stretch));
    float crest = (1.0f-f.playing)*ring(radius/73.0f-f.time*0.74f);
    float echo = 0.0f;
    for (int i=0; i<3; ++i) {
        float left = f.barHits[i];
        if (left <= 0.0f) continue;
        float offset = radius-33.0f-(1.0f-left)*f.viewSize.x;
        float gain = smoothstep(0.0f,0.28f,left)*f.paramSlots.w;
        crest += gain*(1.0f-smoothstep(0.0f,13.0f,abs(offset)));
        echo += gain*(1.0f-smoothstep(0.0f,8.0f,abs(offset+19.0f)));
    }
    float pulse = 0.0f;
    float age = f.barTab.z;
    if (age < 1.35f)
        pulse = (1.0f - smoothstep(0.0f,18.0f,abs(radius-age*300.0f))) * (1.0f-age/1.35f);
    float energy = crest + 0.4f*echo + pulse + f.beat*f.paramSlots.w*(1.0f-smoothstep(60.0f,138.0f,radius));
    float spill = 1.0f - smoothstep(0.0f, 0.5f*span.x, abs(local.x - 0.5f*span.x));
    float alpha = (0.08f*bevel + (0.12f + 0.32f*bevel + 0.2f*rim)*energy + 0.26f*rim*spill);
    float3 tint = mix(f.color0.rgb, f.color1.rgb, saturate(echo));
    tint = mix(tint,f.paramSlots.rgb,0.08f);
    float3 ink = mix(tint, float3(1.0f), saturate(0.24f * crest * bevel + 0.28f * pulse));
    alpha = min(0.9f, alpha) * clip;
    return float4(ink * alpha, alpha);
}
