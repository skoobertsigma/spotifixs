#include "TabScene.metalh"

// A common clock sends waves from the record across the edge of the
// glass. The distance between crests remains constant across a split bar.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float2 q = s.p-float2(s.x,s.size.y*0.5f);
    float radius = length(q);
    float pitch = max(53.0f,f.viewSize.x*0.27f);
    float phase = fract((radius-21.0f)/pitch-s.time*0.78f+0.5f)-0.5f;
    float d = phase*pitch;
    float edge = soft((s.edge-1.0f)/1.55f);
    float source = soft((radius-0.39f*s.size.y)/7.2f)*s.light;
    float beat = s.hit+0.54f*s.low;
    float ring = soft(d/(4.6f+beat*2.4f));
    float inside = soft(d/2.0f);
    float focus = soft(radius/(0.44f*s.size.x+22.0f));
    float3 ink = mix(s.primary,s.secondary,smoothstep(12.0f,185.0f,radius));
    float sparkle = inside*edge*(0.46f+s.high+beat);
    ink += sparkle*0.8f+source*0.16f;
    float wave = (0.13f+0.69f*edge+0.19f*beat)*ring+0.13f*soft(d/15.0f);
    float flash = soft((radius-24.0f-68.0f*(1.0f-s.pulse))/5.0f)*s.pulse;
    float alpha = wave*focus+source*(0.29f+0.43f*beat)+flash*0.73f+edge*wake(s);
    return finish(s,ink,alpha,f.paramSlots.x);
}
