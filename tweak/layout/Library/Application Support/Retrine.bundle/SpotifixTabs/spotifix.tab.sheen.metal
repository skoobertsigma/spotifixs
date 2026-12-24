#include "TabScene.metalh"

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Pane pane = paneAt(pos,f);
    if (pane.clip <= 0.0f) return float4(0.0f);
    float2 span = f.barRect.zw;
    float2 local = pane.screen - f.barRect.xy;
    float inset = pane.edge;
    float clip = pane.clip;
    float rim = 1.0f - smoothstep(0.8f, 3.0f, inset);
    float bevel = 1.0f - smoothstep(1.0f, 11.0f, inset);
    float remaining = max(f.barHits.x,max(f.barHits.y,f.barHits.z));
    float phase = f.playing>0.5f ? 0.18f+0.82f*smoothstep(0.0f,0.53f,1.0f-remaining) : fract(0.22f + f.time*0.31f);
    if (f.playing>0.5f && fract(f.beatCount*0.5f)>0.25f) phase = 1.0f-phase;
    float travel = f.barTab.z < 0.86f ? f.barTab.z / 0.86f : phase;
    if (f.barTab.z < 0.86f && f.barTab.x > f.barTab.y) travel = 1.0f - travel;
    float width = min(f.paramSlots.w*(1.0f+0.53f*f.beat), span.x * 0.6f);
    float offset = local.x - 0.58f * (local.y - 0.5f * span.y);
    float x = (offset - mix(-width - 16.0f, span.x + width + 16.0f, travel)) / width;
    float glare = 1.0f - smoothstep(0.0f, 1.0f, abs(x));
    float glint = 1.0f - smoothstep(0.0f, 0.10f, abs(x + 0.3f));
    float second = 1.0f - smoothstep(0.0f, 0.065f, abs(x - 0.32f));
    float3 tint = mix(f.color0.rgb,f.color1.rgb,smoothstep(-0.6f,0.6f,x));
    float3 ink = mix(tint, f.paramSlots.rgb, 0.1f * bevel);
    ink = mix(ink, float3(1.0f), 0.68f * glint);
    float alpha = rim * (0.12f + 0.4f*f.beat + 0.55f * glare) + (0.14f + 0.46f * bevel) * (glare + 0.6f * glint + 0.35f * second);
    alpha = min(0.95f, alpha) * clip;
    return float4(ink * alpha, alpha);
}
