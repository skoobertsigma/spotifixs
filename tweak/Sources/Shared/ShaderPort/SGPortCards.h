#import "SGShaderPort.h"

// Main queue. One text-free snapshot of an imported design per track.
UIImage *SGPortCardFor(SGPortShader *pick, UIImage *cover, void (^refresh)(void));
void SGPortCardsReset(void);
