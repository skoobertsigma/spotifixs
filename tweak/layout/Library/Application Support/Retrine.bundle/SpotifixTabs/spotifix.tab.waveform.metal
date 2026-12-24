#include <metal_stdlib>
using namespace metal;

vertex float4 cloverVertex(uint i [[vertex_id]]) {
    return float4(float2((i << 1) & 2u, i & 2u) * 2.0f - 1.0f, 0.0f, 1.0f);
}

struct Frame {
    float2 resolution, viewSize;
    float pixelRatio, level, playing;
    float4 color1, paramSlots, barTab, elementRects[32];
};

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]],
                               texture2d<float> cloverSoundTexture [[texture(3)]]) {
    float2 p = float2(pos.x, f.resolution.y - pos.y) / f.pixelRatio;
    float4 glass = f.elementRects[16 + int(f.elementRects[17].z > 0.0f && p.x >= f.elementRects[17].x * f.viewSize.x)];
    if (glass.z <= 0.0f) return float4(0.0f);
    float2 h = glass.zw * f.viewSize * 0.5f;
    float2 center = glass.xy * f.viewSize + h;
    float2 q = abs(p - center) - h + min(h.x, h.y);
    float d = length(max(q, 0.0f)) + min(max(q.x, q.y), 0.0f) - min(h.x, h.y);
    if (d >= 0.0f) return float4(0.0f);
    constexpr sampler sampleWave(coord::normalized, filter::linear, address::clamp_to_edge);
    // Row one of the shared 256 x 2 sound texture holds the signed waveform.
    float u = p.x / f.viewSize.x;
    float wave = cloverSoundTexture.sample(sampleWave, float2(u, 0.75f), level(0.0f)).r;
    // A tab tap sends a visible pulse along the baseline even in silence.
    float4 tab = f.elementRects[28];
    float pulse = 0.0f;
    if (f.barTab.z < 1.4f) {
        float dx = abs(p.x - (tab.x + 0.5f * tab.z) * f.viewSize.x) - f.barTab.z * 310.0f;
        pulse = sin(dx * 0.18f) * (1.0f - smoothstep(0.0f, 56.0f, abs(dx)));
    }
    float y = center.y - h.y * 0.65f + clamp(wave * f.playing + pulse, -1.0f, 1.0f) * h.y * f.paramSlots.w;
    float dist = abs(p.y - y) / max(1.0f, fwidth(y));
    float trace = 1.0f - smoothstep(0.0f, 1.9f, dist);
    float glow = 1.0f - smoothstep(0.0f, 7.0f, dist);
    float alpha = (0.66f * trace + glow * (0.1f + 0.11f * f.level)) * smoothstep(0.0f, 3.0f, -d);
    float3 ink = mix(f.paramSlots.rgb, f.color1.rgb, 0.34f * u);
    return float4(ink * alpha, alpha);
}
