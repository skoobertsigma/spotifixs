# Onboarding harness

The welcome tour (`App/Onboarding/Tour.m`) and the What's new sheet (`WhatsNew.m`) on the simulator, over a
plain screen standing in for Home. `build.sh` generates the current Spotifix release notes in the build
directory using `spotifix-version.txt` and `spotifix-changelog.md`. An explicit historical version can also
load an upstream section from `CHANGELOG.md`.

    ./build.sh [version]
    xcrun simctl install <udid> build/OnboardingHarness.app
    xcrun simctl launch <udid> com.retrine.onboardingharness [tour | old | whatsnew | layout-check | whatsnew-check | environment] [pick]

`tour` is a first launch on iOS 26 and up with Redesigned picked and the controls available immediately.
`old` fakes an OS below 26 with Native picked and the redesign card marked untested. `pick` taps the other
card as soon as it appears to exercise the note under the cards.
`whatsnew` puts the sheet up instead. `environment` loads a stand-in `EeveeSpotify.dylib` from the
app and runs the install check, which finds it and the harness's own version (1.0, not Spotify's) and says
both in one alert about five seconds in.

`sh harness/onboarding/whatsnew-layout-check.sh` runs the release sheet on Mac Catalyst without a
simulator. It measures the bullet and text widths and scrolls to the final note above Done at 393 and
768 points, then at 320 points with right-to-left layout and the largest accessibility text size.

`sh harness/onboarding/sponsorblock-check.sh` builds into a temporary directory and runs
the environment check, layout picker, release sheet and English/Korean SponsorBlock screens on its own simulator.
`layout-check` compares the Home feed, player and tabs separately, checks the VoiceOver adjustment actions,
and confirms that browsing layouts shares the same feed snapshot. It starts with incomplete tab labels,
then delivers the labels and routes separately while both layout variants are cached. It also covers saved
controls, hidden tabs and older split arrangements. `whatsnew-check` runs the same layout and
accessibility checks on the presented sheet and dismisses it with the pinned Done button.
With the normal IPA plist, the check expects no rows for the supported versions (9.1.90, 9.2.0, 9.2.2, 9.2.4,
9.2.6, 9.2.10). For 9.1.78, 9.1.88 and 1.0, the only warning lists the six supported versions.
It renders the settings and category rows, checks the welcome switch layout and default,
and finishes the tour to verify the opt-in is persisted separately from Premium.
