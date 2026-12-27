#include "Shared/AnimatedArtwork/SGMarkInk.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    uint8_t photo[100*80*4];
    memset(photo,255,sizeof(photo));
    for (int x=20; x<70; ++x) for (int y=36; y<39; ++y) {
        uint8_t *p = photo+4*(100*y+x);
        p[0]=34; p[1]=40; p[2]=100;
    }
    memcpy(photo,photo+4*3620,4);
    assert(SGMarkIsolate(photo,100,80,3620,30));
    for (int i=0; i<8000; ++i) {
        int ink = i%100>=20 && i%100<70 && i/100>=36 && i/100<39;
        for (int c=0; c<4; ++c) assert(photo[4*i+c]==(ink ? 255 : 0));
    }
    memset(photo,255,sizeof(photo));
    assert(!SGMarkIsolate(photo,100,80,0,30));
    assert(!SGMarkIsolate(photo,100,80,-1,30));
    assert(!SGMarkIsolate(photo,100,80,8000,30));
    puts("Ink selection, noise rejection, background and bounds passed");
    return 0;
}
