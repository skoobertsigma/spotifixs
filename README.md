<h1 align="center">
  <img src="docs/spotifix.svg" width="100%" alt="Spotifix">
</h1>

<p align="center">
  A DJ for your Spotify queue and a transition editor for the space between songs.<br>
  <strong>iPhone · <a href="spotifix-changelog.md">1.5.2</a></strong>
</p>

<p align="center">
  <a href="#first-listen">First listen</a> &nbsp;·&nbsp;
  <a href="#compatibility">Compatibility</a> &nbsp;·&nbsp;
  <a href="#build-it">Build it</a> &nbsp;·&nbsp;
  <a href="#privacy">Privacy</a>
</p>

Spotifix is a personal fork of [Retrine](https://github.com/oneulddu/Retrine) for Spotify on iOS.
You can keep Spotify’s familiar player or switch to Liquid Glass on iOS 26. **DJ** and **AutoMix**
work independently in either layout. The disc in settings lights up on the left for Echo
and on the right for AutoMix.

Spotifix tracks [Retrine](https://github.com/oneulddu/Retrine) and keeps its bundled version of Pixie.
See [Pixie compatibility](docs/pixie.md) for the supported Spotify versions and known issues.

You’ll need your own decrypted Spotify IPA and a way to sign it. You can build without a Mac or a
jailbreak. No Spotify IPA is included.

## First listen

Open Spotify’s **Settings → Spotifix** and play a playlist with at least two songs.

### Make it yours

On a fresh install with **Redesigned UI** on iOS 26 or later, Home shows the layout picker
once after sign-in. Tap a name or swipe across the preview to compare all four layouts.
The preview uses artwork already loaded on Home, with sample covers while it loads.
Choose **Classic** to start listening right away. For the other layouts, tap **Restart Spotify**
and reopen the app.

To switch later, go to **Spotifix → Look & navigation → App layout**. Tap **Save** and restart
Spotify when convenient. Closing the preview without saving keeps your current layout.

| Layout | What changes |
| --- | --- |
| **Classic** | The default glass layout with square Top picks and two columns of shortcuts. |
| **Showcase** | A wide sleeve with the title beside the cover. Eight shortcuts fit into two rows of four. |
| **Focus** | Glass navigation, compact album stacks, Home shelves you can pin or hide and an inline player queue. |
| **Gallery** | Large square covers with matching captions, Focus controls and icon-only tabs by default. |

#### Using Focus and Gallery

[Juxtopposed’s Spotify redesign](https://youtu.be/suhEIUapSJQ) inspired the controls for choosing
what stays on Home. With Spotify’s standard four tabs on iPhone, **Home**, **Search** and
**Your Library** share a glass bar. The separate **+** opens **Create** in one tap. Saved tab layouts
and label preferences take priority. Use **Search** to browse and your avatar for profile
and settings.

- **Home** — The first shelf has a larger heading. “Jump back in” greets you by time of day.
  Turn on **Home look**. Tap **⋯** on a shelf to hide it. With **Top picks** on,
  choose **Keep at the top** for one shelf. Choosing another replaces it. Other shelves keep
  their order. Tap **Use Spotify’s order** to undo it or **Choose first shelf** under the sliders
  to switch. Hiding the first shelf also clears your choice. Select **Music** or
  **Podcasts** to see **Following** for that category when available.
- **Sliders beside your avatar** — Find filters that don’t fit on screen, bring back a shelf
  with **Restore shelf**, or open **Customize Home**. Spotify supplies the available categories.
- **Mini-player** — Hold the title or artwork on the full Focus bar for Queue, Lyrics, Next track
  and Sleep Timer. Like replaces Next by default. Change either button or turn on
  **Minimize while scrolling** under **Player**.
- **Sleep Timer** — Tap the moon in either queue view. Pick 5, 10, 15, 30, 45 or 60 minutes,
  the end of the song, or the end of the album or playlist. Open the menu again to see
  the stop time, add 15 minutes or cancel. Echo goes quiet when the music starts to fade.
  If you extend the timer past the fade, Echo can speak again.
- **Now Playing** — Tap the heart to add a track to Liked Songs or hold it to choose a playlist.
  A filled heart follows Spotify’s saved status, which includes tracks in other playlists.
  **⋯** still opens song options, playback and lyrics. The inline queue keeps shuffle and repeat
  in the player controls.
- **Player → Add button** — Choose **Heart** for every song or **Heart for Echo picks** for
  Spotifix’s DJ recommendations, including ones you accepted with **Play next**. Restart Spotify
  after changing this setting. Focus and Gallery start with Heart. Other redesigned layouts start with
  Heart for Echo picks. Existing choices carry over.
- **Playlists** — Artwork fills the width of the header by default. For a compact square,
  choose **Playlists → Cover layout → Card**. The **⋯** menu keeps frequent actions at
  the top and groups longer lists by task.

Every redesigned layout starts with **Animated** behind the player. Songs without a clip use
**Fluid** by default. In Now Playing, open **⋯ → Background** to choose **Pure Black** or another style.
Saved cover, player, queue and menu choices take priority over the defaults.

### Personal touches

- **Spotifix → Look & navigation → Optimized mode** follows iOS Low Power Mode by default.
  Spotifix pauses animated artwork, the visualiser and decorative motion while keeping playback
  and lyrics running. Your visual settings return automatically when Low Power Mode ends.
  An explicit opt-out or a reset to stock keeps it off. Clover still pauses independently in Low Power Mode or excessive heat.
- In the redesigned **Spotifix → Screens → Player → Controls**, **Blur behind controls** is on by
  default. It softens the background behind the song title and controls. Switch it off for a clear
  background. Optimized mode and Reduce Transparency temporarily suppress the effect.
- Open **Your Library** and tap the pencil on a folder cover to choose, replace or remove its photo.
  Spotifix saves a square thumbnail on this device. It stays out of Spotify sync and device backups.
  If Spotify doesn’t supply a folder ID, Spotifix matches the folder and parent names. Matching names
  can share a picture, including across accounts, and a rename can require picking it again.
- Go to **Spotifix → Look & navigation → Appearance → Accent → Burgundy** for berry highlights. Redesigned UI also
  blends the cover colors into deep wine tones. Picking Burgundy turns off automatic accent selection.
- In **Appearance**, pick an accent and switch on **Tint backgrounds** for a soft fade on Home,
  Search and Library. Each colour remembers its own switch. Existing page backgrounds and custom
  glass tints take priority. The redesigned mini-player also picks up the colour on regular glass.
- In the redesigned layout, choose **Mode → Cinema** to pair the mini player with
  the tab bar. Preview their lighting together before you restart Spotify.
  Adjust **Photo strength** for each mode. At 0% the controls keep their styling
  and the wallpaper disappears. Playlists keep their own cover and track thumbnails.
  Full-screen video effects are a separate choice in **Clover → Player**.
- In **Appearance → App icon**, tap the collection name to browse 120 designs in 13 groups.
  Choose **Search icons** to find a visible design by name or collection. You can combine
  words in any order, like “ribbon spotifix”. Choose **Default** for the violet
  disco globe on a standard build. **Edit** lets you hide icons or restore hidden collections.
  [Build with your own folder or ZIP of PNGs](icons/README.md)
  to add icons, remove built-ins or replace the whole selection.

### Clover effects

Open **Spotifix → Look & navigation → Clover**, switch it on and choose an effect
for the player, full-screen lyrics or Lock Screen. Each screen has its own selection.
Choose **Off** on any screen to bring back its usual look. The main switch keeps
all three selections for later. Pausing a song freezes the player effect and
returns lyrics to their usual scrolling view. Clover slows down as the phone
warms up and stops in Low Power Mode or when the phone gets hot.

Open **Clover → Player** to find 20 cinema effects and 25 selections from the [Clover library](https://github.com/SpyGdev/Clover/tree/3c1fc529d5a4b653ba562360229e7c3407057da1). The other Player collections are **Listening Room**, **Atmospheres**,
**Typography** and **Visualizers**. In interactive scenes, tap above the playback controls. In **Wings of Light**, tap a wing
to start Third Impact, then tap the red sphere to reveal the album cover.

| Category | Effects |
| --- | --- |
| **After Dark** | [After Hours], [Last Ride], [Night Watch], [The Signal], [Twist Contest] |
| **Animation** | [After the Blackout], [Blue Session], [Jellyfish Jam], [Sixth Station], [Snoopy - October Flight], [Wings of Light] |
| **Drama & Suspense** | [Caravan], [Last Floor], [Wildfire] |
| **Sci-Fi** | [Arrakis], [Bullet Time], [Joi · The Bridge], [Periapsis], [Time Signal], [Totem] |

[After Hours]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/After%20Dark/After%20Hours.json
[Last Ride]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/After%20Dark/Fallen%20Angels.json
[Night Watch]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/After%20Dark/Heat.json
[The Signal]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/After%20Dark/The%20Batman.json
[Twist Contest]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/After%20Dark/Pulp%20Fiction.json
[After the Blackout]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Animation/Neon%20Genesis%20Evangelion.json
[Blue Session]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Animation/Cowboy%20Bebop.json
[Jellyfish Jam]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Animation/SpongeBob%20SquarePants.json
[Sixth Station]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Animation/Spirited%20Away.json
[Snoopy - October Flight]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Animation/Snoopy.json
[Wings of Light]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Animation/The%20End%20of%20Evangelion.json
[Caravan]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Drama%20%26%20Suspense/Whiplash.json
[Last Floor]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Drama%20%26%20Suspense/The%20Shining.json
[Wildfire]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Drama%20%26%20Suspense/Portrait%20of%20a%20Lady%20on%20Fire.json
[Arrakis]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Sci-Fi/Dune%20Part%20Two.json
[Bullet Time]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Sci-Fi/The%20Matrix.json
[Joi · The Bridge]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Sci-Fi/Blade%20Runner%202049.json
[Periapsis]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Sci-Fi/Interstellar.json
[Time Signal]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Sci-Fi/Back%20to%20the%20Future.json
[Totem]: tweak/layout/Library/Application%20Support/Retrine.bundle/ChromaShaders/Sci-Fi/Inception.json

**Twist Contest**, **Wildfire**, **Caravan**, **Bullet Time**, **After the Blackout**
and **Wings of Light** include silent video loops. Choose the scene to play its
video offline. The player opens only the active scene’s file. Pausing the song
pauses the loop. Reduce Motion keeps the still. In **Wildfire**, choose
**Adjust selected shader → Fire → Close-up** for a tighter shot. Tap the scene
to pull back to the bonfire.

In **Adjust selected shader**, turn off **Use included video** to return to the
original animation, including the beat-timed dance in Twist Contest or the
interactive sequences in After the Blackout and Wings of Light.

**Choose scene video** lets you use a local MP4 or MOV from Files (up to
30 seconds and 100 MB). Your own clip takes priority and stays on the device.
**Remove scene video** removes your copy and restores your choice of the
included video or the original animation.

A newer bundled revision takes priority over an older copy you imported.
Workshop updates with the same ID keep their place in the list. Other files
appear under **Imported**. If rendering fails, tap the affected row to retry.
Some effects need a folder of images beside their JSON file. Keep those
folders in the build. Importing the JSON alone leaves the images behind.

Player and lyrics effects use **Redesigned UI**. If you just turned that on,
restart Spotify. Lock Screen effects require iOS 26 and support for animated
artwork. Keep Spotify open with music playing while Prism prepares its loop.
It reuses that loop across songs.

In **Clover → Full-screen lyrics → Spotifix**, choose a visualiser for the music.

- **Trace** follows the live waveform with soft ribbons of light.
- **Levels** diffuses the frequency bands into a row of soft lights.
- **Iris** surrounds the lyrics with two curves that open with the bass.

All three use the iPhone system font. The current line stays sharp while
nearby lines fade out of focus. Scroll to read them clearly. Grey words
light up as they’re sung, with a faint tint from the album cover. On songs timed by line, **Adjust effect →
Simulate word timing** uses estimated word times. It shares the switch in
Lyrics settings. With it off, those songs highlight one line at a time. Unsynced
text stays readable without highlights.

Each visualiser takes a tint from the album cover. With monochrome covers,
Trace uses silver, Levels uses terracotta and Iris uses champagne. Set
**Cover tint** to zero in **Adjust effect** to keep your own accent. You
can also turn off **Visualiser** for a still wash of colour with the same
word timing. This stops the effect’s audio analysis. Reduce Motion keeps the
background still. The other lyric effects are under **Workshop**
and **Imported**. Opening Control Center briefly holds the current scene until
you return.

Choose **Clover → Lock Screen → Match Player** to follow your Player selection.
You can also choose any of these designs independently.

- **Cinema** uses a 3:4 poster from the selected scene. Look for the jukebox strip in **Twist Contest** and the carpet in **Last Floor**.
- **Listening Room** pairs a record sleeve with a turntable. **Atmospheres** fades the artwork into its own colours.
- **Typography** sets the lyric like a concert poster. **Visualizers** refracts the cover through glass strips.
- **Classics** brings back **Messages**, **Duotone** and **Newspaper** as native cards. They use the current cover and work without WebKit.
- **Prism** plays a six-second loop of shifting light without lyrics.
- **Synced lyrics card** frames the sleeve in a film strip. This is also the fallback for unmatched effects.

**Clover → Lock Screen → Animate cards** is on by default. Cinema, album cards,
Classics and imported lyric cards all use the same word-by-word highlight.
Upcoming words stay dim. The current phrase fades away after the last word.
Match Player follows the same rules. Prism and other video-only effects keep
their original loops without lyrics.

Still previews, pauses, Reduce Motion and warm phones show artwork alone.
Songs without word timing also show artwork alone unless you explicitly enable
simulated words for line-timed lyrics. Turning off **Animate cards** keeps the
artwork still and removes the words.

Spotifix encodes a silent clip only when iOS requests video. It samples the song
clock when encoding starts, cancels outdated work and reuses the background.
iOS controls when a clip starts and can display only the preview, so word sync
on the Lock Screen is approximate. Player shaders and custom scene videos
stay in the app.

When Lock Screen motion is enabled, Spotifix keeps the regular album cover
available for Control Center. If the cover arrives late, the motion poster
can fill in until Spotify supplies it.

The shorter built-in lists leave local imports alone. If an old selection
is no longer bundled, Player falls back to **Off** and Lock Screen to
**Synced lyrics card**. Importing the original effect with the same ID
restores the saved choice unless you have since selected another effect.

Imported lyric cards use the same native renderer by default. It keeps
basic typography and alignment. For a custom HTML layout, select that card
and turn on **Use original design**. This uses WebKit to prepare snapshots
while Spotify is open and can use more battery. The setting applies to that
file only. Changing the file resets it. Player effects and Prism use Metal.

Use **Import from Files** for a trusted Workshop JSON with generated Metal,
a standalone `.metal` file or a self-contained player draft ZIP containing
`manifest.json` and `shader.wgsl`. The import limit is 8 MB. Draft ZIPs with
external images or labels need a Workshop export. Choose **Use now** after
importing, or select the effect later. **Adjust effect** appears for player
and lyrics shaders with controls. The app compiles imports on the device.

### Artist Artwork

Open **Artists > Artist Artwork** in either appearance. Hold or secondary-click a
name or logo on an artist page. In the redesigned editor, tap **Artist Artwork**
to see other versions, their credits, colour, size and vertical placement.
The refresh button checks all enabled providers. A manual choice or **Restore
artist name** takes precedence until you pick another version or reset to
automatic. Reset leaves an existing studio logo available under **Custom logo**.
VoiceOver keeps the artist's name.

Spotifix uses the public Spotify artist link with [MusicBrainz](https://musicbrainz.org/doc/MusicBrainz_API)
and [Wikidata](https://www.wikidata.org/wiki/Property:P1902). A name alone is
insufficient. The default order is Fanart.tv, Apple Music, TheAudioDB, Commons
logos, local contributions and bundled artwork, Commons signatures, then
reviewed extracts. Drag sources to change their priority. With no verified
artwork the artist name stays visible.

- [Fanart.tv](https://fanart.tv/get-an-api-key/) accepts a personal client key.
  Builds can also supply a project key. No developer key is included here.
- For Apple Music, tap **Connect Apple Music** and allow the iOS permission.
  [MusicKit handles catalogue authentication](https://developer.apple.com/documentation/musickit/using-automatic-token-generation-for-apple-music-api)
  when MusicKit is enabled for the app ID used to sign the installed build.
  Re-signing with another ID can remove access. The connection check tests
  catalogue access. It never reads your library. The optional manual developer
  token still works on builds without MusicKit. Remove it to use MusicKit alone.
  [Artist records](https://developer.apple.com/documentation/applemusicapi/get-a-catalog-artist)
  may omit logo fields. Spotifix skips portraits, album art and page scraping.
  Apple image data stays in memory. A selected version may need a connection.
- [TheAudioDB](https://www.theaudiodb.com/free_music_api) uses its development
  endpoint by default. Supply a premium key for v2. Keep trademark colours
  intact and review the [terms](https://www.theaudiodb.com/docs_terms_of_use.php)
  before publishing an app.
- [Wikimedia Commons](https://commons.wikimedia.org/) provides thumbnails,
  file credits and licence links. Signed photos from a verified category are
  offered for review only when identified as public domain or CC0.

Save credentials in the device Keychain. For development the app process also
reads `SG_FANART_PROJECT_KEY`, `SPOTIFIX_APPLE_MUSIC_TOKEN` and
`SPOTIFIX_AUDIODB_KEY`. An environment variable on a build runner alone does
not configure an installed app. Do not commit or package private tokens.

**Add transparent PNG or SVG** stores a rasterised copy locally. Use static SVG
paths and shapes without scripts, references or embedded images. Approve the
submission before selecting it. Votes, reports and moderation stay on that
device. For a signed photo you are authorised to use, drag around the signature,
tap the ink and adjust tolerance. Only approve the preview if the original
strokes are intact. The full photo is discarded.

Clearing the cache preserves selections and local submissions. Background
refresh checks older results when opening an artist. Successful artist mappings
last 14 days and provider results 7 days. A confirmed miss lasts 12 hours and
a failed request retries after 2 minutes, subject to provider backoff.

To contribute a bundled mark, add a transparent PNG to
`tweak/layout/Library/Application Support/Retrine.bundle/ArtistMarks/`.
Name it with the 22-character Spotify artist ID followed by `.png`.
Include the source and permission to distribute it.

The bundled Yeat wordmark is an AI-assisted cutout adapted from a contributed screenshot.
The Nine Vicious monogram comes from the [artist’s shop](https://ninevicious.us/).

### Ask Echo for a playlist

Open **Spotifix → DJ → Ask Echo** or **Ask Echo for a playlist** on the DJ sheet. You can leave
the DJ off. With an AI model, try “I need to lock in, give me loads of PinkPantheress” and follow up with “keep the
first three, make the rest faster”. Echo aims for 15 tracks by default and accepts 3–20.
Swipe across the suggestions and tap one to fill the message field. Edit it or send it as written.
Tap the pencil to name the playlist. That name carries through edits and stays out of the AI prompt.
The undo arrow restores up to four earlier drafts, including your track selections, without asking
Echo again. This history clears when you create the playlist or close the sheet. The share button
exports the draft as text. Echo asks before discarding an unsaved draft.

**Without an API key** you can use **Listening history**. Echo selects it
automatically when no model is available. You can also choose **Listening
history** from the suggestions before your first request. Try “10 songs with Sade”
or “without Sade”. Echo ranks recent tracks by artist, title, album, play
count and available tempo information. It uses local matching, so free-form
requests work best with an AI model. If there are fewer than 15 usable
songs, Echo can ask Spotify for the current song’s radio. Your typed request
stays on the phone. Review the checkboxes and tap **Add to Playlist** to
choose or create a playlist in Spotify. This path needs no developer app.

- In **DJ → Brain**, choose **OpenAI (ChatGPT)**, then **OpenAI API key → Paste key** on
  the DJ screen. Use an [OpenAI API key](https://platform.openai.com/api-keys). API usage is
  [billed separately from ChatGPT](https://help.openai.com/en/articles/9039756-managing-billing-for-chatgpt-and-the-api-platform).
  Echo uses GPT-5.4 mini for DJ picks, sets, introductions, vibes, optional transition planning and playlist drafts.
- **On iPhone** uses Apple Intelligence for drafting. **Automatic** can fall back to Claude
  if you added a Claude key. Selecting **Claude** or **OpenAI (ChatGPT)** uses only that provider
  for cloud requests. A playlist request includes up to four recent messages and Echo’s previous draft.
  To remove a key, select its provider and tap the key row, then **Remove key**.
- **Match tracks on Spotify** uses a separate Spotify developer app. In the
  [Spotify dashboard](https://developer.spotify.com/dashboard), register
  `spotifix-echo://callback` as a redirect URI and allow your Spotify account access to the app.
  Enter its public **Client ID** in Echo and sign in to the account that should receive the playlist.
  Keep the client secret out of the app. Echo remembers the client ID. The
  [PKCE login](https://developer.spotify.com/documentation/web-api/tutorials/code-pkce-flow)
  requests private playlist access and keeps the access token in memory for this chat.
- Matching sends artist and title searches to Spotify. Echo can reuse exact matches during this
  chat. Missing songs stay unchecked. If none match, you can try again without rewriting the draft.
  Tap matching songs to adjust the selection. Songs you uncheck stay unchecked if they move in
  the next draft. Use **Save privately** to create the playlist.
  Spotify results stay out of the AI prompt. If Spotify confirms creation but the tracks fail,
  check your Library before creating another playlist.

### Keep your playlist, borrow a pick

Turn on **Suggestions only** in **DJ**, then switch on the DJ. Open **View suggestion** to see
what fits the song playing now. Tap **Play next** to queue that pick, or leave it alone and your
playlist keeps going. Switching modes leaves songs already in the queue in place.

For a full set, turn **Suggestions only** off. **Follow playlist** uses the playing playlist as
the default vibe and follows the song elsewhere. Pin a mix or choose **Follow the song** to
override it. Turn on **Show pick details** for the local ranking, score breakdown, tempo and
key where available. A cloud model can choose a different song from the local favourite.

Use **Talk** to choose how often Echo speaks and **DJ voice volume** to adjust the next line.
**Announce before the transition** uses the iPhone voice to name the next pick without spending
voice credits. Echo skips the announcement if the transition is too close.

Under **DJ memory backup**, choose a private folder in iCloud Drive or Files to save learned
preferences and exclusions automatically. Anyone with folder access can read the backup.
**Restore from Files** asks before replacing local memory. Restoring or forgetting stops
automatic backups and leaves existing files in place.

### Hear a venue without running the DJ

Open **DJ → Echo Stage**, choose **Club**, enable **Keep the stage on without DJ** and select
**Bands** in **Spatial mixer**. You can now switch off DJ and AutoMix. Bands gives you stereo
placement and room reverb without running live stem separation. Try **Festival** for a longer
tail or **Studio** for a subtler effect. Adjust **Music effect** to blend in the original mix.
**Reverb** controls the room sound independently of placement. Each venue remembers the level
across Bands and AI stems. At 100% you hear the preset, 0% turns off its reverb and 200% doubles
the reverb signal. **Music effect** at 0% bypasses the whole stage, including reverb.

### Mix two tracks by ear

1. Turn on **AutoMix**. Set the maximum overlap from 4 to 20 seconds and choose whether to **Match tempo**.
2. In the player, open **⋯ → AutoMix transition**. Adjust where the first song leaves and the second comes in.
3. Tap **Play transition** to hear the blend, then **Hold to save**. Spotifix remembers the pair in that
   order, even if it comes up in another playlist.

Use **1×** playback speed. AutoMix can fall back to a crossfade when the beats don’t line up, or
skip the blend if the next song hasn’t buffered. It pauses Spotify’s own Automix and Crossfade
while active and restores your settings when you turn it off.

**Menu language** lives under **Spotifix → Look & navigation → Language**. Choose System, English, Korean, Spanish,
French, Russian, Vietnamese, Simplified Chinese or Italian (Italiano) and restart Spotify. Some screens still contain English text.

## Compatibility

| Component | What to expect |
| --- | --- |
| Spotify **9.2.6** | The primary Retrine and Pixie build target. |
| Spotify **9.1.90**, **9.2.0**, **9.2.2**, **9.2.4** | Also supported by the upstream base. |
| Spotify **9.2.10** | Experimental compatibility. Check playback and transitions on your device. |
| iOS **16.1+** | Spotify’s familiar layout. Live Activity requires iOS 17+ and app extensions. |
| iOS **26+** | Liquid Glass redesign. |

A successful build alone can’t confirm that playback works on a new Spotify version.
[Spotifix’s version](spotifix-version.txt) identifies the app release. [Retrine’s version](version.txt)
identifies the upstream code it builds on.

## Build it

### GitHub Actions

1. Fork this repository and enable **Actions** in your fork.
2. Choose **Build IPA from your own Spotify IPA** and click **Run workflow**.
3. Enter a direct download URL for your original decrypted IPA. Dropbox share links work too.
   Keep **artifacts** selected and set **Bundle ID** to match your signing App ID.
   Start with **macos-latest**. The workflow switches to **macos-26-intel** if a runner stays unavailable.
4. When the run finishes, download **Artifacts → Spotifix.ipa**. Extract `Spotifix.ipa` from the
   archive and sign it with your preferred signer, such as SideStore or Feather.

The GitHub Actions build uses Disco Violet and defaults to `app.spotifix.player`.
It can install alongside the earlier `app.retrine.player` build. Each app keeps its own settings
and downloads. Reusing an existing bundle ID can replace that installation.
A mismatch with your signing App ID can stop the Lock Screen player from opening the app.

<details>
<summary>Build options and troubleshooting</summary>

- [Pixie](docs/pixie.md) is included by default. Uncheck it if you don’t use it or if your IPA fails its compatibility check.
- Source builds use the same player and settings as other Spotifix builds. The legacy WireGuard and proxy module is excluded.
- Leave **Remove every app extension** unchecked to keep Live Activity and Open in Spotifix.
- If validation reports an HTML page, check that the URL downloads the IPA without asking you to sign in.
- For playback problems, open **Spotifix → AutoMix** and copy the AutoMix or playback log.
  For song choices, use **Spotifix → DJ → Copy DJ log**. Review logs for personal information before sharing.

</details>

<details>
<summary>Build locally on a Mac</summary>

Install Theos in `~/theos`, select Xcode with the iOS 26 SDK or newer, and install Homebrew and uv.
Clover also needs stable Rust and Cargo. With [rustup](https://rustup.rs/), run
`rustup target add aarch64-apple-ios`. The build can install this target automatically
and downloads the dependencies pinned in [Cargo.lock](vendor/clover-wgsl/Cargo.lock).
The Actions workflow uses an iOS 26.5 SDK or newer. Put your IPA in `ipa/` and run these commands
from the repository root for a build without Pixie.

```sh
brew install make ldid dpkg
uv tool install --with pillow "cyan @ git+https://github.com/asdfzxcvbn/pyzule-rw"
make release PIXIE=0
```

Sign the resulting `out/Spotifix-<version>.ipa`. To include Pixie, run `make release`.

For a development install, install `zsign` and `libimobiledevice` with Homebrew, copy
[.signing.env.example](.signing.env.example) to `.signing.env`, fill in your local signing details
and run `make install PIXIE=0`. Keep signing files private.
See [the contributor notes](AGENTS.md) for source checks and test selection.

</details>

## Privacy

**Block telemetry** is off by default. Turn it on and restart Spotify to block selected
third-party analytics requests. Spotify’s own listening events still go through.

**Listening.** Basic picks, spoken introductions and AutoMix work without a third-party AI key.
Use **DJ → What the DJ has learned → Forget** to clear learned preferences.
Artist exclusions have their own list under **Not for now**.

**Optional services.** Requests to Anthropic or OpenAI can include track names, artists,
listening preferences and musical details such as tempo and key. With an ElevenLabs key, the
service receives the lines to speak, including song and artist names. The DJ stores these keys
in the iOS Keychain. Provider charges may apply.

**Builds.** GitHub Actions fetches your IPA on a hosted runner. Treat the download link as sensitive
and check who can access your fork’s artifacts. Selecting **filebin** or **both** also uploads the
result to a third-party file host. Build locally to keep the IPA on your Mac.

## Credits and license

Spotifix builds on [Retrine](https://github.com/oneulddu/Retrine) by oneulddu,
[Vitrine](https://github.com/My-Name-Is-Jeff/vitrine) 1.0.0-beta.18 and
[spoti.pw](https://github.com/skopevoj/spoti.pw) by Vojtěch Škopek, from its GPL-3.0
release 0.21.1 (`c790445`). This fork includes further modifications.

[Clover](https://github.com/SpyGdev/Clover/tree/3c1fc529d5a4b653ba562360229e7c3407057da1)
by SpyGdev supplies the GPL-3.0 shader renderer, importers, host adapters and
[WGSL translator](vendor/clover-wgsl/src/lib.rs) using [Naga](https://github.com/gfx-rs/wgpu).
Spotifix adapted the player, audio analysis, lyrics, artwork, settings and build
integration on 15 December 2026. Clover supplies Prism and the bundled
Workshop effects. The Spotifix cinema collection uses artwork from the films
and series named in the player. Lock Screen posters are frames from those
Player effects. Scene videos stay on the device.

[Theos](https://theos.dev) builds the tweak and [cyan](https://github.com/asdfzxcvbn/pyzule-rw)
packages it. Development builds can use hopeless’s AutoFLEX build of
[FLEX](https://github.com/FLEXTool/FLEX). The ad blocking, Premium state and SponsorBlock
code comes from [EeveeSpotify Reincarnated](https://github.com/SideloadLabs/EeveeSpotifyReincarnated).

[GPL-3.0](LICENSE) · Independent project, unaffiliated with Spotify.
