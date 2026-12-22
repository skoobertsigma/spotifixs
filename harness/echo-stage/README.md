# Echo Stage checks

Run the portable checks from the repository root.

```sh
cc -std=c11 -Wall -Wextra -Werror harness/echo-stage/check.c -lm -o /tmp/echo-stage
/tmp/echo-stage
```

These checks exercise the stereo renderer, geometry, edit snapshots and activity rules. They do not run UIKit or measure battery use.

## iPhone smoke test

1. Play a song locally through stereo headphones. Open **DJ → Echo Stage**, enable DJ and choose **Club**. Check previous, pause, resume and next, including the artwork change.
2. Select a sound, move it around the listener and pull the ends of the arc. Compare the angle, radius and spread readouts with what you hear. Move the blue listener towards the bottom of the stage. Check that other controls remain reachable when two sounds coincide.
3. In both the compact and expanded mixer, drag each knob up and down, including a fast downward drag from 100%. The panel should stay still even when the finger slides outside the rail. Scroll a short screen from the gaps between rails. Tap a rail to change level, then continue dragging. With Bands selected, check that lowering all four faders to zero silences both channels at 0%, 75% and 100% Music effect. Raise each fader independently. The four parts are frequency and attack estimates, so individual instruments may overlap. Repeat with AI stems once the status confirms four stems are mixing.
4. Set Music effect to zero, move a sound and reopen the mixer. Check that the effect stays at zero. Switch venues and back to check saved positions and levels. Reset positions and check that muted faders stay muted. Try the focus menu, sliders and VoiceOver adjustments on a small screen.
5. With tracking enabled, test a spatial announcement at zero music effect. Motion should stop when the announcement ends. Repeat with system spatial audio enabled and check that Echo does not add its own tracking. Switch to remote playback and back, pause, lock and unlock.

## Performance comparison

Use the same unplugged phone, audio route, downloaded track, volume and display brightness. Avoid screen recording. Repeat ten-minute runs from comparable device temperatures, varying the order. Record the device, OS, battery level, thermal state and settings for each run.

- Compare ordinary playback, DJ with the venue off, and DJ with the stage active but the mixer closed.
- Keep the map visible first without touching it, then repeat the same drags and venue changes. Compare with expanded faders and Low Power Mode.
- Repeat with head tracking on, then with the screen locked. Keep unrelated visual effects and network activity consistent.

Use Instruments to compare power, CPU time, wakeups, animation hitches and audio dropouts. Inspect the audio callback separately from the main thread. The map targets 30 lighting updates per second, 20 at fair thermal state and four signal checks per second during silence. Pausing, hiding the map, muting every fader, Reduce Motion, Low Power Mode or serious thermal pressure should stop its timer. Finger movement uses touch events independently of that timer.
