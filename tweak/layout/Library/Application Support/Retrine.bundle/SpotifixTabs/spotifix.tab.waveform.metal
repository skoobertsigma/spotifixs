#include "TabScene.metalh"

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]],
                               texture2d<float> cloverSoundTexture [[texture(3)]]) {
    Pane pane = paneAt(pos,f);
    if (pane.clip <= 0.0f) return float4(0.0f);
    float2 p = pane.screen;
    float band = min(9.0f, pane.size.y * 0.155f);
    float fromBottom = pane.local.y;
    bool paired = f.elementRects[0].z > 0.0f;
    if (!paired && fromBottom >= band) return float4(0.0f);
    constexpr sampler sampleWave(coord::normalized, filter::linear, address::clamp_to_edge);
    // Row one of the shared 256 x 2 sound texture holds the signed waveform.
    float u = p.x / f.viewSize.x;
    float wave = cloverSoundTexture.sample(sampleWave, float2(u, 0.75f), level(0.0f)).r;
    // A tab tap sends a visible pulse along the baseline even in silence.
    float2 q = p-tabCenter(f);
    float pulse = 0.0f;
    if (f.barTab.z < 1.4f) {
        float dx = (paired ? length(q) : abs(q.x)) - f.barTab.z * 310.0f;
        pulse = sin(dx * 0.18f) * (1.0f - smoothstep(0.0f, 56.0f, abs(dx)));
    }
    float signal = clamp(wave*f.playing*(1.5f+1.1f*f.beat)+pulse,-1.0f,1.0f);
    float y = band * (0.49f + 0.41f * signal * f.paramSlots.w);
    float dist = abs(fromBottom - y);
    float trace = 1.0f - smoothstep(0.3f, 1.55f, dist);
    float glow = 1.0f - smoothstep(0.0f, 4.6f, dist);
    float taper = smoothstep(0.0f, 1.2f, band - fromBottom);
    float alpha = pane.mini ? 0.0f : (0.62f * trace + glow * (0.18f + 0.16f * f.level + 0.57f*f.beat)) * taper;
    if (paired) {
        // Carry the signed samples out from the selected tab on each beat.
        float radial = length(q) + signal * band;
        float crest = beatFront(radial, 12.0f, f) + 0.6f * abs(pulse);
        float edge = 1.0f - smoothstep(1.0f, 14.0f, pane.edge);
        alpha += crest * (0.09f + 0.68f * edge);
    }
    alpha = saturate(alpha) * pane.clip;
    float3 ink = mix(mix(f.color0.rgb,f.color1.rgb,u),f.paramSlots.rgb,0.08f);
    ink = mix(ink, float3(1.0f), 0.36f * abs(signal) * trace);
    return float4(ink * alpha, alpha);
}
