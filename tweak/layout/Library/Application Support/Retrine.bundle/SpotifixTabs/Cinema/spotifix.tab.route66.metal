#include "TabScene.metalh"

// A notched sandstone skyline. The foreground moves faster than the distant mesas.
float mesa(float x, float span) {
    float id = floor(x/span);
    float a = abs(fract(x/span)-0.5f);
    float cap = 1.0f-smoothstep(0.13f,0.18f,a);
    float skirt = 1.0f-smoothstep(0.11f,0.49f,a);
    return (0.47f*cap+0.53f*skirt)*(0.14f+0.86f*seed(id+71.0f));
}

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float x = s.p.x, y = s.p.y, t = s.time;
    float dx = x-s.x;
    float3 gold = float3(1.0f,0.64f,0.17f), red = float3(1.0f,0.093f,0.22f);
    float3 sky = mix(float3(1.0f,0.24f,0.17f),float3(0.17f,0.045f,0.38f),smoothstep(0.36f,1.0f,y/s.size.y));
    float2 sun = float2(dx,y-s.size.y*0.55f-1.5f*sin(t*0.47f));
    float r = length(sun);
    float radius = s.size.y*0.395f;
    float disk = 1.0f-smoothstep(radius-1.0f,radius,r);
    float stripe = smoothstep(0.12f,0.4f,fract(y/5.2f)) + smoothstep(37.0f,46.0f,y);
    sky += gold * soft(r/37.0f) * (0.63f+s.pulse*0.29f)*s.light;
    sky = mix(sky,mix(red,float3(1.0f,0.97f,0.52f),smoothstep(23.0f,57.0f,y)),disk*saturate(stripe)*s.light);
    float horizon = 21.0f + 5.0f*sin(x*0.048f) + 19.0f*mesa(x+t*0.65f,42.0f);
    if (y < horizon) sky = mix(float3(0.54f,0.105f,0.25f),red,0.29f*soft(dx/56.0f));
    float front = 12.0f+17.0f*mesa(x+11.0f+t*1.4f,31.0f)+4.0f*mesa(x,9.0f);
    if (y < front) sky = float3(0.14f,0.025f,0.18f);
    // Road paint widens towards the viewer along the very bottom of the glass.
    float lane = max(0.0f,11.0f-y);
    if (lane > 0.0f && s.light > 0.0f) {
        float width = 3.2f*lane;
        float edge = abs(dx)-width;
        if (edge < 0.0f) sky = float3(0.045f,0.028f,0.11f);
        sky += red*soft(edge/2.4f) + gold*soft((edge+2.0f)/1.0f);
        float marks = step(0.52f,fract(12.0f/(lane+1.0f)+t*1.5f));
        sky += gold*marks*soft(dx/1.3f);
    }
    return sceneColor(s,sky,0.93f,f.paramSlots.x);
}
