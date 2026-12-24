#include "TabScene.metalh"

// Rows of invented 3 by 5 glyphs. Keep their edges locked to the grid
// while the white leading cell slides continuously down each column.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float col = floor(s.p.x/7.0f);
    float speed = 0.22f + 0.37f*seed(col+22.0f);
    float cycle = 108.0f;
    float trail = fract(s.p.y/cycle + s.time*speed + seed(col+1.0f))*cycle;
    float dx = s.p.x-s.x;
    float scan = soft((abs(dx) - (1.0f-s.pulse)*51.0f)/5.0f) * s.pulse;
    float glow = 1.0f-smoothstep(2.0f,73.0f,trail);
    float bright = soft((trail-5.0f)/5.0f);
    float row = floor(s.p.y/10.0f);
    float x = floor((s.p.x-7.0f*col)/1.65f), y = floor((s.p.y-10.0f*row)/1.65f);
    float id = col*41.0f + row*3.0f + floor(s.time*2.0f+seed(row));
    float bit = seed(id+x*16.0f+y*9.0f);
    float glyph = x<3.0f && y<5.0f ? step(0.46f,bit) : 0.0f;
    float3 mint = float3(0.12f,1.0f,0.48f);
    float3 ink = float3(0.0f,0.057f,0.048f) + mint * (0.16f*glow+0.19f*scan);
    ink += glyph * (mint * (0.1f + glow*0.85f + scan) + bright*float3(0.97f,1.0f,0.86f));
    ink += (mint+0.62f) * soft((s.size.y-s.p.y-2.0f)/1.9f) * soft(dx/25.0f)*s.light;
    return sceneColor(s,ink,0.87f,f.paramSlots.x);
}
