#include "TabScene.metalh"

// A strip of wet pavement mirrors the street signs below the waterline.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float2 p = s.p;
    float t = s.time, water = max(0.0f, 8.0f - p.y);
    if (water > 0.0f) {
        p.x += 3.2f * sin(water*3.7f + t*3.2f + p.x*0.18f);
        p.y = 8.0f + water * 4.5f;
    }
    float sky = saturate(p.y / s.size.y);
    float focus = s.light * soft((p.x-s.x)/23.0f);
    float3 pink = float3(1.0f,0.06f,0.51f), blue = float3(0.04f,0.91f,1.0f);
    float3 ink = mix(float3(0.79f,0.04f,0.49f),float3(0.09f,0.03f,0.32f),smoothstep(0.42f,1.0f,sky));
    ink += star(p,t) + blue * focus * (0.24f + 0.4f*s.pulse);
    float distant = 0.45f + 0.35f*seed(floor((p.x+7.0f)/8.0f));
    if (sky < distant) ink = mix(ink, float3(0.15f,0.06f,0.39f),0.68f);

    float block = floor(p.x/12.0f), x = p.x - block*12.0f;
    float height = floor((0.37f+0.47f*seed(block+13.0f))*s.size.y);
    float3 neon = mix(pink,blue,step(0.5f,seed(block+41.0f)));
    float antenna = max(abs(x-6.0f)-0.65f,abs(p.y-height-3.0f)-4.0f);
    if (antenna < 0.0f) ink = neon * (0.65f + 0.35f*sin(t*2.0f+block));
    if (p.y < height && x < 11.0f) {
        float row = floor(p.y/4.0f);
        float on = seed(floor(x/3.0f) + row*11.0f + block*29.0f);
        float windows = step(0.42f,on)*step(0.32f,fract(x/3.0f))*step(0.45f,fract(p.y/4.0f));
        float trim = max(1.0f-step(1.4f,x),1.0f-step(1.2f,height-p.y));
        ink = float3(0.028f,0.02f,0.13f) + neon*(0.1f+trim*0.76f+windows*on*0.9f);
        if (x > 7.0f && p.y > height-13.0f && seed(block+3.0f)>0.48f)
            ink = neon * (0.65f + 0.35f*sin(row*3.0f+t*2.0f));
    }
    float streak = p.x + 0.27f*p.y;
    float rain = step(0.91f,fract(streak/8.0f))*smoothstep(0.77f,1.0f,fract(p.y/24.0f+t*1.9f+seed(floor(streak/8.0f))));
    ink += float3(0.53f,0.68f,1.0f)*rain;
    if (water > 0.0f) ink = ink*0.86f + neon*(0.24f+0.2f*sin(water*4.0f+t*2.0f));
    else ink += (blue+0.48f)*focus*soft((s.size.y-p.y-2.5f)/1.7f);
    return sceneColor(s,ink,0.89f,f.paramSlots.x);
}
