# Spotifix tab effects

Spotifix original Metal implementations of Metaballs, Ripple, Sheen and Waveform,
inspired by the tab effects in [Chroma](https://chroma.pw/). Orbit Cat is a new
design. No generated Chroma source or third-party character artwork is included.

The frame uses the [Workshop bar contract documented in Clover](https://github.com/SpyGdev/Clover/blob/11cb5579/docs%20shaders/TabBarShader.md).
The host and renderer build on SpyGdev/Clover under GPL-3.0. These effects ship
under the same licence as Spotifix.

## Cinema

The six original scenes in Cinema use a shared glass mask and the live tab
positions. Night City, Periapsis, Digital Rain, Aurora and Route 66 extend
the visual modes. Spotlight follows the selected tab like a stage light.
Visual references include [Gleb Kuznetsov’s star navigation](https://dribbble.com/shots/24207423-Time-and-Space-star-navigation-for-Brain),
[Limelight Nav](https://www.shadcn.io/ui/limelight-nav) and
[Mattgyver’s pixel skyline tutorial](https://www.mattgyver.com/tutorials/2024/2/20/synthwave-pixel-art-skyline).
All geometry, light and motion are generated in Metal. No external code or
artwork from these references is bundled.
