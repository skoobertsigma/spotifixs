#include "TabScene.metalh"

// The far side of the disc is lensed above and below the shadow.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float2 q = s.p - float2(s.x,s.size.y*0.615f);
    float x = q.x + 0.085f*q.y, y = q.y - 0.085f*q.x;
    float r = min(22.0f,s.size.y*0.32f) * (1.0f + s.pulse*0.07f);
    float arm = abs(x);
    float range = length(q);
    float3 amber = float3(1.0f,0.42f,0.11f), white = float3(1.0f,0.91f,0.71f);
    float3 ink = float3(0.025f,0.04f,0.10f) + float3(0.54f,0.76f,1.0f)*star(s.p,s.time);
    float bow = sqrt(max(0.0f,r*r-x*x));
    float bend = (y >= 0.0f ? 1.0f : 0.83f)*bow;
    float d = abs(y) - bend;
    float dust = 0.62f + 0.27f*sin(2.4f*d + arm*0.09f - s.time*2.7f)
                       + 0.11f*sin(4.1f*d - arm*0.13f + s.time*3.1f);
    float reach = soft(arm/118.0f);
    float glow = 0.65f*soft(d/7.0f) + 0.42f*soft((range-r)/6.0f);
    float filament = soft(d/1.25f) + 0.27f*soft((d-3.4f)/0.65f);
    float shadow = smoothstep(r-4.0f,r,range);
    ink *= shadow;
    ink += (amber*(glow + 0.78f*dust*soft(d/4.7f)) + white*filament)*reach*s.light;
    float nearDisc = soft((y+0.24f*r-0.00055f*x*x)/1.15f)*soft(x/68.0f);
    ink += white * (nearDisc*0.82f + 0.48f*soft((range-r+3.0f)/0.84f))*s.light;
    return sceneColor(s,ink,0.91f,f.paramSlots.x);
}
