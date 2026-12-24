# Spotifix tab effects

Spotifix original Metal implementations of Metaballs, Ripple, Sheen and Waveform,
inspired by the tab effects in [Chroma](https://chroma.pw/). Orbit Cat is a new
design. No generated Chroma source or third-party character artwork is included.

The frame uses the [Workshop bar contract documented in Clover](https://github.com/SpyGdev/Clover/blob/11cb5579/docs%20shaders/TabBarShader.md).
The host and renderer build on SpyGdev/Clover under GPL-3.0. These effects ship
under the same licence as Spotifix.

All 14 built-in tab effects, including Prism, sample two colors from the
current cover. A black and white cover gives silver reflections. The
existing spectrum reader detects sudden increases in energy, giving more
weight to low frequencies. A sustained sound does not repeatedly trigger
the same hit.

The tabs and mini player are windows into a single scene. Each frame uses
one clock, one audio sample and one Metal command buffer. The player glass
is projected into the tab row’s coordinates, including the space between
them. Only clipping and contrast around the controls are local to each
window. The second viewport is skipped when the player is hidden.

## Cinema

The eight original scenes in Cinema use a shared glass mask and the live tab
positions. Night City, Periapsis, Digital Rain, Aurora and Route 66 extend
the visual modes. Spotlight follows the selected tab like a stage light.
Taps drive a leading point, a delayed trail and a brief animation of the
button image. Night City uses droplets to bend the light from passing cars.
Headlights lead the selection and brake lights mark its arrival. Aurora
clears frost, Periapsis shifts the sunlit face of a moon, and Route 66
steers toward the tapped icon. Digital Rain scans a phosphor display
and Spotlight advances a strip of film.

Album Echo sends rings across the glass in cover colors. Light Leak
widens the reflected light with the bass. Setting Beat response to zero
releases the Cinema effect’s reader. The mini player uses its live glass
layer, independent of the touch frame.

The glass study drew on
[Casey Primozic’s notes on rain and refraction](https://cprimozic.net/notes/posts/building-realistic-rainy-window-pane-in-threejs/).
Navigation
motion references include [Lane Mograph’s interactive tab bar](https://dribbble.com/shots/27164595-Interactive-Tab-Bar-Lottie-Animation).
Visual references include [Gleb Kuznetsov’s star navigation](https://dribbble.com/shots/24207423-Time-and-Space-star-navigation-for-Brain),
[Limelight Nav](https://www.shadcn.io/ui/limelight-nav) and
[Mattgyver’s pixel skyline tutorial](https://www.mattgyver.com/tutorials/2024/2/20/synthwave-pixel-art-skyline).
The effects use Metal and Core Animation. No external code or
artwork from these references is bundled.
