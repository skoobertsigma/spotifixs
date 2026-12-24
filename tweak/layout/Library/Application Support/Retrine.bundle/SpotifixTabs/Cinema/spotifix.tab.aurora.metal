#include "TabScene.metalh"

float ridge(float x, float span) {
    float k = floor(x/span);
    return mix(seed(k+91.0f),seed(k+92.0f),fract(x/span));
}

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float x = s.p.x, y = s.p.y, t = s.time;
    float3 mint = float3(0.09f,1.0f,0.69f), violet = float3(0.58f,0.24f,1.0f);
    float3 sky = float3(0.021f,0.064f,0.21f) + float3(0.72f,0.89f,1.0f)*star(s.p,t);
    float focus = soft((x-s.x)/31.0f)*s.light;
    float u = x + 0.21f*y + 5.5f*sin(x*0.091f+t*0.66f);
    float fold = sin(u*0.054f+t*0.44f) + 0.46f*sin(u*0.117f-t*0.82f);
    float line = s.size.y*(0.55f+0.136f*fold) + 4.0f*focus*sin(t);
    float ribbon = y-line;
    float rays = 0.7f+0.21f*sin(u*0.73f+t)+0.09f*sin(u*2.04f-t);
    float curtain = smoothstep(-2.7f,2.5f,ribbon)*soft(ribbon/14.0f);
    float3 light = mix(mint,violet,smoothstep(3.0f,25.0f,ribbon));
    sky += light*(1.22f*curtain*rays + 0.54f*soft(ribbon/2.8f));
    sky += violet*soft((ribbon-10.0f-5.0f*sin(x*0.047f-t*0.45f))/5.4f)*0.54f;
    sky += mint*focus*(0.25f+s.pulse*0.43f);
    float peak = 9.0f + 22.0f*ridge(x,21.0f) + 5.0f*ridge(x,4.0f);
    float face = ridge(x-4.0f,21.0f) - ridge(x,21.0f);
    if (y < peak) {
        float snow = smoothstep(peak-3.2f,peak,y+face*23.0f);
        sky = mix(float3(0.045f,0.09f,0.24f),float3(0.58f,0.81f,1.0f),0.85f*snow);
    }
    if (y < 6.0f+13.0f*ridge(x+15.0f,15.0f)) sky = float3(0.02f,0.037f,0.13f);
    if (y < 6.5f) {
        float wave = 0.48f+0.19f*sin(y*3.5f-t*1.7f+0.07f*x);
        sky += mix(mint,violet,0.45f+0.4f*fold)*wave;
    }
    sky += (mint+0.46f)*focus*soft((s.size.y-y-2.0f)/1.9f);
    return sceneColor(s,sky,0.9f,f.paramSlots.x);
}
