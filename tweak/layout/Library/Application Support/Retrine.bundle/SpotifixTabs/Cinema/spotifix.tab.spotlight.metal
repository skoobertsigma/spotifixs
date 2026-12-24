#include "TabScene.metalh"

// A theatre lamp, a moving cone of light and a foreshortened pool on stage.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float dx = s.p.x - s.x;
    float y = s.p.y, drop = s.size.y - y;
    float t = s.time;
    float width = 11.0f + drop*(0.59f + 0.13f*s.pulse);
    float u = dx/width;
    float cone = 1.0f-smoothstep(0.78f,1.13f,abs(u));
    float rays = 0.85f + 0.11f*sin(u*16.0f + t*0.74f) + 0.04f*sin(u*43.0f-t);
    float smoke = cone*rays*(0.30f+0.92f*soft(drop/26.0f));
    float dust = star(s.p+float2(1.7f*sin(t*0.8f),-3.8f*t),t);
    float lamp = (1.0f-smoothstep(9.0f,13.0f,abs(dx)))*soft((drop-2.6f)/1.45f);
    float pool = soft((y-4.0f)/2.45f) * (1.0f-smoothstep(12.0f,42.0f,abs(dx)));
    float3 blue = float3(0.048f,0.083f,0.205f);
    float3 gold = float3(1.0f,0.53f,0.12f), warm = float3(1.0f,0.91f,0.68f);
    float3 ink = blue + dust*0.19f;
    ink += gold*0.18f*soft((y-4.0f)/3.2f);
    ink += s.light*(warm*(1.8f*lamp+cone*dust+0.61f*pool) + gold*(pool+smoke+0.28f*soft(dx/34.0f)));
    return sceneColor(s,ink,0.93f,f.paramSlots.x);
}
