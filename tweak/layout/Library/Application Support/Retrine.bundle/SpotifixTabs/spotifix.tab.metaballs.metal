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
    // Let the same pools pass through both facing edges of the glass.
    float t = f.time * (0.54f * f.paramSlots.y);
    float4 phase = float4(0.0f, 1.7f, 3.2f, 5.1f) + t * float4(1.0f, -0.8f, 1.3f, -1.1f);
    float4 x = local.x - span.x * (0.5f + 0.46f * cos(phase));
    float4 height = float4(1.0f,0.0f,1.0f,0.0f);
    float squeeze = 3.15f;
    if (f.elementRects[0].z > 0.0f) {
        height = 0.50f + 0.46f * sin(1.6f * phase);
        squeeze = 1.25f;
    }
    float4 y = (local.y - span.y * height) * squeeze + 9.0f * sin(1.6f * phase);
    float4 field = (1160.0f + f.bass*620.0f + f.beat*1740.0f) / (x*x + y*y + 340.0f);
    float total = dot(field, float4(1.0f));
    float blend = (field.z + field.w) / total;
    float2 delta = pane.screen - tabCenter(f);
    float wave = length(delta) - 230.0f*f.barTab.z;
    total += (1.0f - smoothstep(0.0f, 1.1f, f.barTab.z)) * 1550.0f / (wave*wave + 360.0f);
    float3 ink = mix(f.color0.rgb, f.color1.rgb, smoothstep(0.24f, 0.76f, blend));
    float body = smoothstep(0.42f, 1.85f, total);
    float lip = 1.0f - smoothstep(0.02f, 0.22f, abs(total - 1.15f));
    float alpha = (body * (0.11f + (0.45f+0.43f*f.beat) * bevel) + lip * (0.08f + 0.42f * bevel)
                   + rim * (0.08f + 0.27f * body)) * f.paramSlots.x;
    ink = mix(ink, float3(1.0f), 0.28f * lip * bevel + 0.18f * rim);
    alpha = min(0.9f, alpha) * clip;
    return float4(ink * alpha, alpha);
}
