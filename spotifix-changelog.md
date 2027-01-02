# Spotifix changelog

Spotifix's own versions, newest first. The section for the version in `spotifix-version.txt` is what About > What's new
shows in the app (`scripts/whats-new.sh`, run by `tweak/Makefile`): a `## <version>` heading, then `### Features`,
`### Fixes` or `### Performance` over one `* ` line for each change. A version with no section here has no What's new
row. Retrine's own releases are in `CHANGELOG.md`, which the app does not show.

## 1.7.0 (unreleased)

### Features

* Hold the center of the album cover in Now Playing to browse seven player styles. The edges still control playback speed when enabled. You can also open Player styles from a song’s menu. Drag the arc in Poster to seek, tap the lyrics to expand them or tap the handle at the top to change styles. In Click Wheel, use MENU.
* Open Settings → Quick access → Player styles. Tap the preview or Layout to compare all seven styles. Turn on Open with Now Playing to use your choice automatically for songs.
* Swipe through preview cards for App layout, backgrounds, visualizers, lyrics, player controls, covers, colors and Lock Screen options. A checkmark shows the saved choice. Tap a neighboring card to bring it forward, then tap the center card or Set to apply. Close to cancel.
* For a quick pick, hold the value beside a setting with the stacked cards icon.
* Hold a shortcut below Search or tap the sliders beside Guide. Add, replace or remove shortcuts, choose the number of columns, drag tiles to move them and drag a corner to change width and height. Tap Done to save or Cancel to discard your changes.
* Shortcuts start in two columns. Clover takes the place of Audio effects on builds with Clover. Audio effects remains in the shortcut picker and under Audio & playback.
* Tap Guide in Settings to find the controls for a task, from translating lyrics to reducing heat.
* Search points to the switch or choice that unlocks a setting. Disabled controls also show what to turn on first.
* Tap the player in Appearance to compare accent colors. Your current color stays in place until you apply a choice.
* Slide your finger around Click Wheel to seek, then lift to play from that point. Tap the center for lyrics.
* Swipe through live previews and tap Set to expand a card into the player. Pull down to return to Now Playing.
* Poster’s bars move during playback. Lines rise as the song advances, with separate highlights for timed backing vocals. Bedside scrolls the lyrics below the controls.

### Fixes

* Click Wheel keeps the cover, song details, center button and all four wheel controls visible.
* Cinema stays upright in portrait and adapts when you turn the phone. Artwork fades behind the controls to keep text readable on bright covers.
* Turntable spins a round label around a fixed spindle. The needle follows the song, both times sit below the record and playback controls sit together under the title.
* Reversing a swipe keeps the neighboring cards visible. Compact and landscape layouts keep controls clear of lyrics and artwork.

### Performance

* Settings creates previews as cards enter view. Browsing keeps the player, visualizer and lyrics samples still.
* Poster keeps its bars in sync through rotation. Timeline moves its clocks and divider together. Only the selected preview follows playback.
* Playback progress moves smoothly between clock updates. Styles pause off screen and reduce motion as your device warms up.

## 1.6.0 (unreleased)

### Features

* Albums and playlists open from the cover you tap and fold back into place. Turn this off in Appearance under Open pages from their artwork.
* The mini player opens with a softer reveal. Skip a track to slide between covers while the playback controls stay in place.
* On a fresh launch, two ribbons flow together as a beat disappears. Playback buttons, track highlights and Settings icons respond to taps. Choose Standard, Snappy or Reduced under Motion to adjust the feel.
* Look for the New pill beside tools you haven’t tried. Open Listening tools to find them by category and learn where to use menu shortcuts.
* Undo a queue edit, take a break to play another song or album, or use Finish By to fit music into the time you have. Queue Timeline estimates when each song starts. Custom Song Trimming remembers where to start and stop a song.
* Bridge two songs with Echo. See why a pick fits, choose a host personality, space out artists and steer the mood while listening.
* Save songs and albums for later, compare playlists, choose preferred recordings, tag songs and explore producers through song credits.
* Revisit this date in earlier years, explore a listening heatmap and replay a past session. See which songs you skip more often and how your listening changes over time.
* Try adaptive visual modes, train with quieter vocals each pass, or read lyrics with pronunciation and translation together. Keep a music journal and rate songs before revealing them in Blind listening.
* Open Listening tools from the player menu or Audio & playback. True Shuffle spaces out artists and favours songs you rarely hear. Link songs to keep them together, or preview a smoother order for selected songs.
* Create Smart Playlists from Liked Songs or your listening history. Saved rules update the list each time you open it.
* Turn on Playlist Time Machine in Playlist settings to compare visits and recover removed songs. Tracking starts with your first complete visit.
* Bookmark a moment from the player menu. Open Song Bookmarks to jump back to it.
* Save a Queue Preset to resume a session later. Snooze a song for a day, week or month and bring it back early in Listening tools.
* Album Mode pauses shuffle, Echo and AutoMix while you play an album. Turn on Protect album transitions to skip mixing between consecutive tracks on the same disc, even in a playlist.
* Shape an Echo journey from calm to upbeat or back again. Set the balance of familiar and new songs, avoid repeats for up to 30 days and swap individual picks in a five-song preview.
* Check how a song will mix with the end of your queue from its menu or an album search result before you add it.
* Save AutoMix transitions as templates. Apply the same sound and bar offsets to another pair, then adjust the result before saving.
* Preview artwork and track details when importing files or a folder. Choose the songs to copy. Find matching local albums on artist pages or link the artist yourself.
* Open Local Files settings to review missing tags and split albums, compare possible duplicates and choose which imported copy to keep.
* Choose Practice lyrics in the lyrics menu to loop a range of timed lines. Hold a line to save it to Favourite lyrics. Find songs by searching your saved lyrics.
* Schedule daytime and evening modes in Look & navigation. An album theme takes priority while that album plays, then your schedule or usual mode returns.
* Tap or drag controls in the player preview to change your layout. Choose Immersive mode in the player menu to see just the artwork and synced lyrics. Tap to return.
* Preview the mini player, full player and a playlist together without interrupting playback.
* All 28 modes add a subtle tint to the player and Liquid Glass playlist controls. Artist pages keep the artist’s own backdrop.
* Animated artwork now tries Apple Music first, then Spotify Canvas, on the player and Lock Screen. Your saved artwork choices still come first.
* Artist logos appear automatically when available. Touch and hold a name or logo to choose your own.
* Turn Lyrics Line on or off from the player menu. The change takes effect immediately.
* With VoiceOver, use Move Up and Move Down to reorder songs in your queue. You’ll hear each song’s new position.
* Preview your tabs and mini player when choosing an app layout. Settings search shows recent destinations as soon as you open it.
* Open Local Files in Your Library to browse albums and search editions. Play new imports in Spotify’s usual player, see which song is playing and queue tracks from any album.
* A new animated waveform shows when pages and songs are loading. It stays still with Reduce Motion enabled.

### Fixes

* The More button beside the song title keeps a single glass background when you change visual modes.
* Playlists and mixes slide in without waiting for the cover. Late artwork fades in on its own, and Home keeps its color while the top mixes refresh.
* Tap + in Local Files to import songs directly through the same Files picker as Review import. Hold + to preview or paste songs, or drag audio onto the list.
* Song titles and artist names stay readable when you switch tracks or reopen the player.
* Lyric timing follows speed changes, seeks and per-song delays, even when you pause or switch tracks.
* Changing accounts or replacing a cover no longer lets an older artwork request overwrite the new selection.
* Closing the landscape player no longer stops it from reopening when you return and rotate your phone.

### Performance

* Lyrics and podcast transcripts update at the next line or cue. Opening the queue or landscape player stops updates to hidden lyrics. Animated covers and lyric effects pause during buffering.
* Animated lyric backgrounds draw fewer pixels. The mini player does less work when you swipe through a long queue or leave the controls idle.
* Album pages update individual rows as song titles arrive and keep your place when tracks change height.
* Settings search builds results as you type. Appearance and Modes load nearby thumbnails first, and browsing pages share artwork requests.
* Splitting a song with Offline stems uses less memory. You can cancel while the model is loading.

## 1.5.2 (2026-12-27)

### Features

* Choose from 19 new visual modes, including Luna XP and Tokyo Stereo. Adjust the wallpaper strength for each mode, or set it to 0% to keep just the controls.
* All 20 Cinema modes pair the mini player and tab bar with subtle, music-responsive lighting. Six player scenes include silent offline video loops. In Wildfire, choose Fire → Close-up for a closer view.
* Choose Compact in the redesigned player to see the current lyric above the progress bar, even with animated artwork. Tap the line to open lyrics.
* Choose Italiano in Language or let Spotifix follow your iPhone’s language.
* Spotifix is becoming Elision over the next few updates. Your settings and backups stay the same.

### Fixes

* Playlist and album Play buttons now match the active mode. Mix titles, artwork crops, playback controls and lyrics are easier to read across light and dark backgrounds.
* In every build, AutoMix now goes straight from Match tempo to Your transitions. Saved transitions and DJ’s Show on player switch still work.
* Lock Screen settings explain why artwork stays still on iOS versions before 26.
* Spotifix no longer includes the in-app WireGuard and proxy module. Any routing rules you set there no longer apply.

### Performance

* Playlist pages keep the cover and track thumbnails without loading a second wallpaper behind them.
* Opening the player does less work and keeps the cover on a consistent path during taps and drags. Fluid backgrounds and visualizers space frames more evenly.
* Playback skips the old AutoMix previews and their background work. Tilt effects stop reading motion sensors when Reduce Motion is on.

## 1.5.1 (2026-12-24)

### Performance

* Tab effects skip empty space around the controls and read playback state once per frame. The animation still flows across the tabs and mini player.
* Automatic, Balanced and Battery Saver limit the resolution of the light behind the mini player on high-density screens. All modes reduce it when the phone gets warm. Text, artwork and controls stay sharp.
* Waveform skips unused frequency and pitch calculations. Other effects share the audio data they need while visible.

## 1.5.0 (2026-12-16)

### Features

* On iPhone Duo, unfold to see lyrics or the queue beside the player. In a laptop pose, the controls stay below the fold when there’s room. Albums and playlists can show the cover beside the title in wide windows.
* All 14 built-in tab effects follow the beat in colors from the album cover. The animation flows between the tabs and mini player, even when they sit side by side. For Cinema effects, adjust Beat response in Clover’s Tab bar settings.
* Choose from 18 new Home Screen icons in Appearance → App icon, including the standard green Spotify logo, glass and vinyl designs.
* Word timing first can keep your preferred lyrics and use matching word timings from another enabled source, even when the lines break in different places.
* Join the Spotifix Discord from the bottom of Spotifix settings.
* Visual modes now extend to the side drawer and more covers in Search, playlists, albums, artist pages and the queue.
* Try Night City, Periapsis, Digital Rain, Aurora or Route 66 alongside Aero Day, Aero Night, Pixel City and Bubbles in Look & navigation → Mode. Restart Spotify to apply the look. Select Normal to bring back your usual theme.
* Choose Metaballs, Ripple, Sheen, Waveform or Orbit Cat in Clover → Tab bar or Tab bar → Tab bar shader. You can also keep Prism, import a compatible Chroma bar shader or choose Off.
* Open Look & navigation → Clover → Player to explore 20 interactive cinema effects across After Dark, Animation, Drama & Suspense and Sci-Fi.
* In Wings of Light, tap a wing to start Third Impact. Tap the red sphere to reveal the album cover.
* Choose Match Player in Clover → Lock Screen to follow your scene. Animated cards show artwork by default. Turn on Trace lyrics (experimental) for word highlights. iOS may start them late.
* Try Trace, Levels or Iris in Clover → Full-screen lyrics. Synced words light up with a hint of colour from the album cover.
* Choose Gallery for large square covers on Home. Swipe through the previews to compare all four layouts.
* Choose OpenAI (ChatGPT) in DJ → Brain and add your own API key for DJ picks, sets and Ask Echo.
* In Ask Echo, choose Listening history to build a playlist without an API key. Uncheck songs to leave them out when you save or share.

### Fixes

* The tab bar no longer shows through a docked keyboard. Search completions line up with what you type, and the save circle fits inside the highlighted result.
* Tab bar effects stay on the tabs and preview for four seconds when selected, even with playback paused. Tap a tab to trigger the effect again.
* Echo refreshes its picks after a skip and waits for playback to resume before starting a new automatic pick.
* Translations and backing vocals stay visible with lyric effects on.
* The sleep timer waits for track details to load before deciding a song or album has ended.
* Showcase keeps album covers square and shows more of each playlist thumbnail.
* Karaoke now works with 48 kHz stereo output.

### Performance

* Pausing playback now stops animated covers in the mini-player and lists. Hidden Home and Library backgrounds stop their animation and beat analysis.
* Soft Fluid backgrounds use fewer pixels. Low blur and extra grain keep their original resolution.
* Lock-screen lyrics prepare a moving clip for the next line only while playing and when iOS has requested the current clip.
* Optimized mode reduces visual effects when your phone starts warming up or enters Low Power Mode. You can change this in Look & navigation. Music and synced lyrics keep playing.
* Animated artwork and Fluid backgrounds do less work during playback. Loading artwork and lyrics for the next song waits while your phone is warm.
* Synced lyrics now default to 60 Hz. Turn on Smooth lyrics for 120 Hz on ProMotion displays. Your existing choice is preserved.
* Clover’s Automatic setting now uses up to 30 FPS. Choose Quality for up to 60 FPS. Tab bar effects rest when you pause.
* Clover skips audio analysis for static lyric backgrounds and releases unused effects when Spotify goes into the background.

## 1.0.0 (2026-12-14)

### Features

* Open DJ → Ask Echo to draft a playlist from an artist, mood or activity. Tap a suggestion to edit the prompt before sending it. Echo uses your accent colour.
* Ask for changes, match songs on Spotify and choose which tracks to save in a private playlist.
* Preview Classic, Showcase and Focus the first time you open the redesigned Home. In Focus, use the sliders to choose your first shelf or bring a hidden one back.
* Find DJ and AutoMix at the top of Spotifix settings. Related settings are grouped together, including Pixie’s download controls when installed.
* Edit the app icon list in Appearance to hide designs or bring them back.

### Fixes

* Ask Echo suggestions fit their labels, so short prompts like “Late-night R&B” take up less space.
* Album download arrows and progress indicators stay clear of track titles.
* Ask Echo resumes matching after you sign in to Spotify.

## 0.1.0-beta.1 (2026-12-13)

### Features

* Focus brings back glass navigation and the glass mini-player. On the standard four-tab iPhone layout, Create has its own + beside Home, Search and Your Library.
* Use the sliders beside your avatar for more filters, hidden shelves and Home settings.
* Tap the heart in Now Playing to add a song to Liked Songs. Hold it to choose a playlist. Choose Heart for Echo picks under Player → Add button to show it only for recommendations from Spotifix’s DJ.
* Focus uses plain white playback controls with double triangles for previous and next.
* Try Garnet, Orbit, Relay and Tide under Appearance → App icon.
* Turn on Tint backgrounds in Appearance for a soft fade on Home, Search and Library. Spotifix remembers your choice for each accent.
* The settings header gives the playback status more room. The small mixer symbol stays in the drawer.
* Hold the Focus mini-player for Queue, Lyrics and Next track. The player has brighter controls and groups song options into shorter menus.
* Focus fits Home filters to the available space, shows discovery rows in Search and uses smaller playlist covers by default.
* The folder photo pencil recognises more Library layouts.
* Choose Focus in App layout for quick Home filters, compact shelves, a dark player and an inline queue. Restart Spotify to apply.
* In Focus, tap the three dots beside a Home shelf to pin, unpin or hide it.
* Choose Showcase under App layout for wide record sleeves and four shortcuts per row. Classic remains the default.
* Home has smaller Top Picks, softer shortcuts and a clearer mini-player.
* Tap the pencil on a Library folder to choose a photo. Photos stay on this device.
* Choose Burgundy in Appearance for berry highlights and deep wine colors in Redesigned UI.
* The Disco Violet globe is the Home Screen default.
* Try Suggestions only in DJ. Tap Play next to add a pick or let your playlist continue.
* Choose Spanish, French or Russian from Language in the main menu.
* Open DJ and AutoMix directly from the top of settings. Look for the headphones and the two overlapping records.

### Fixes

* The Spotify green swatch keeps its original colour when you choose another accent.

* Scroll over a waveform without moving a transition marker.
* Scroll through mixes without picking one by accident.
* The DJ menu now contains only Spotifix’s DJ controls.
* AutoMix respects Reduce Motion and keeps late artwork from replacing the current cover.
