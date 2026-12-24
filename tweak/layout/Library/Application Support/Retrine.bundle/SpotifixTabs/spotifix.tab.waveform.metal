#include <metal_stdlib>
using namespace metal;

vertex float4 cloverVertex(uint i [[vertex_id]]) {
    return float4(float2((i << 1) & 2u, i & 2u) * 2.0f - 1.0f, 0.0f, 1.0f);
}

struct Frame {
    float2 resolution, viewSize;
    float pixelRatio, level, playing;
    float4 color1, paramSlots, elementRects[32];
};

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]],
                               texture2d<float> cloverSoundTexture [[texture(3)]]) {
    float2 p = float2(pos.x, f.resolution.y - pos.y) / f.pixelRatio;
    float4 glass = f.elementRects[0];
    if (p.y < glass.y * f.viewSize.y || glass.z == 0.0f)
        glass = f.elementRects[16 + int(f.elementRects[17].z > 0.0f && p.x >= f.elementRects[17].x * f.viewSize.x)];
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
    float y = center.y - h.y * 0.47f + clamp(wave, -1.0f, 1.0f) * h.y * f.paramSlots.w * f.playing;
    float dist = abs(p.y - y) / max(1.0f, fwidth(y));
    float trace = 1.0f - smoothstep(0.0f, 1.9f, dist);
    float glow = 1.0f - smoothstep(0.0f, 7.0f, dist);
    float alpha = (0.42f * trace + glow * (0.08f + 0.11f * f.level)) * smoothstep(0.0f, 3.0f, -d);
    float3 ink = mix(f.paramSlots.rgb, f.color1.rgb, 0.34f * u);
    return float4(ink * alpha, alpha);
}
