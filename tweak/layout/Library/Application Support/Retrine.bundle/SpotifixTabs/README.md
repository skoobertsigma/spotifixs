# Spotifix tab effects

Spotifix original Metal implementations of Metaballs, Ripple, Sheen and Waveform,
inspired by the tab effects in [Chroma](https://chroma.pw/). Orbit Cat is a new
design. No generated Chroma source or third-party character artwork is included.

The frame uses the [Workshop bar contract documented in Clover](https://github.com/SpyGdev/Clover/blob/11cb5579/docs%20shaders/TabBarShader.md).
The host and renderer build on SpyGdev/Clover under GPL-3.0. These effects ship
under the same licence as Spotifix.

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
widens the reflected light with the bass. All eight use the existing
low-resolution spectrum while playing. Setting Beat response to zero
releases the reader. The mini player borrows the same clock and paints
on its real glass layer, independent of the touch frame.

The glass study drew on
[Casey Primozic’s notes on rain and refraction](https://cprimozic.net/notes/posts/building-realistic-rainy-window-pane-in-threejs/).
Navigation
motion references include [Lane Mograph’s interactive tab bar](https://dribbble.com/shots/27164595-Interactive-Tab-Bar-Lottie-Animation).
Visual references include [Gleb Kuznetsov’s star navigation](https://dribbble.com/shots/24207423-Time-and-Space-star-navigation-for-Brain),
[Limelight Nav](https://www.shadcn.io/ui/limelight-nav) and
[Mattgyver’s pixel skyline tutorial](https://www.mattgyver.com/tutorials/2024/2/20/synthwave-pixel-art-skyline).
The effects use Metal and Core Animation. No external code or
artwork from these references is bundled.
