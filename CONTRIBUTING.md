# Contributing to InnerPlayer

Thanks for your interest! Bug reports, ideas and pull requests are all welcome.

- **Bugs and ideas:** open an [issue](https://github.com/ktwist/InnerPlayer/issues). For bugs, include your macOS
  version, InnerPlayer version (*InnerPlayer → About*), the file format if it's about a specific track, and the
  steps to reproduce it.
- **Pull requests:** for anything bigger than a small fix, open an issue first so we can agree on the approach.
  Keep each pull request to one change, and add or update tests (see below).
- Please follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Build & run

Needs macOS 14 or later and Xcode 16 or later (Swift 6 toolchain). Dependencies are fetched by Swift Package
Manager; nothing else to install.

```sh
./build.sh                    # builds build/InnerPlayer.app (your Mac's architecture)
./build.sh --universal        # Apple Silicon + Intel, as in releases
open build/InnerPlayer.app
```

`swift run` also works for quick iteration. To use Xcode, open `Package.swift`.

**Profiling:** launch with `INNERPLAYER_PROFILE="/path/a.mp3|/path/b.mp3" build/InnerPlayer.app/Contents/MacOS/InnerPlayer`
to load both decks, sync B and play both at zero volume. A normal launch never does this.

## Tests

```sh
swift test                    # ~25 s; all tests
swift test --filter Library   # one suite, e.g. Library, Beatgrid, "Deck engine", "Tag reader"
```

When a change adds or alters behaviour that isn't purely visual (engine, sync, library, file handling, parsing),
add or update tests in `Tests/InnerPlayerTests/` in the same change. Tests must use temporary folders
(`TempDir` in `TestSupport.swift`) and never the real playlists, settings, caches or Rekordbox library. Views
aren't unit-tested; check UI changes in the app.

`phaseLockHoldsBeatsTogether` measures real audio timing and can fail once on a busy machine; rerun before
investigating.

| File | Covers |
|---|---|
| `EngineTests.swift` | Sync and tempo matching, the live phase lock (beats within 1 ms, real audio engine at zero volume), cue / quantize, jog, nudge, crossfader, EQ and low kill, Player mode and queue, decks following moved files |
| `LibraryTests.swift` | Folder listing, playlists, rename / move / copy / new folder / trash safety, folder watching |
| `BeatgridTests.swift` | Beatgrid math and fitting, reading Rekordbox ANLZ files (built in the test) |
| `TagReaderTests.swift` | ID3v2.2–2.4, ID3v1, FLAC, MP3 frame headers, a WAV with an ID3 chunk |
| `ColorfulTests.swift` | Camelot keys and colours, BPM colour, album-art colour, level meter, themes, beat pulse, volume knob |
| `VUMeterTests.swift` | VU scale (voltage spacing), reference level, needle ballistics, real-time slice playback |
| `TrackFilterTests.swift` | Track search, "match the deck" and sorting |
| `ModelsTests.swift` | Time formatting, path remapping, EQ gain curve, waveform analysis and cache, settings migration |
| `ThumbnailTests.swift` | Track list thumbnail downscaling and cache |

## Project layout

| Path | What it does |
|---|---|
| `Sources/InnerPlayer/InnerPlayerApp.swift` | App entry, window, Decks menu, Settings |
| `Sources/InnerPlayer/Views.swift` | Layout, icon bar, panes and resizers, track list, inspector |
| `Sources/InnerPlayer/DeckViews.swift` | Decks, pitch fader, waveforms (overview and scrolling Core Animation strip with jog), mixer, EQ, knobs, faders |
| `Sources/InnerPlayer/HiFiKnob.swift` | The large Player-mode volume knob |
| `Sources/InnerPlayer/Neumorphic.swift` | Player-mode style: raised / recessed surfaces lit at 45°, transport bar, time readout |
| `Sources/InnerPlayer/VUMeter.swift` | Player-mode analog VU meter (RMS slices from the channel tap, VU ballistics) |
| `Sources/InnerPlayer/Deck.swift` | One deck: player → time-stretch → 3-band EQ → channel; `ChannelStrip` (fader/EQ state); waveform analysis, cache and image tiles |
| `Sources/InnerPlayer/DeckEngine.swift` | Audio engine, `MixerState` (crossfader/master), sync / phase lock, jog, quantize, DJ and Player modes, media keys |
| `Sources/InnerPlayer/DeckKeyboard.swift` | Bottom-row deck shortcuts |
| `Sources/InnerPlayer/ScrollWheel.swift` | Scroll-wheel / trackpad input for knobs and faders |
| `Sources/InnerPlayer/LibraryModel.swift` | Folders (watched for changes), InnerPlayer playlists, Rekordbox playlists, track list |
| `Sources/InnerPlayer/FileOps.swift` | Rename, move / copy to folder, Move to Trash, new folder |
| `Sources/InnerPlayer/Models.swift` | `Track`, `Playlist`, `Source`, folder tree, tag/artwork/BPM reading (AVFoundation) |
| `Sources/InnerPlayer/Rekordbox.swift` | Read-only Rekordbox `master.db` access (SQLCipher), beatgrid (ANLZ) reader |
| `Sources/InnerPlayer/TagReader.swift` | All tags and stream info for the track info views (ID3, FLAC, MP4) |
| `Sources/InnerPlayer/Tags.swift` | `TagSet`: tags as written to a file |
| `Sources/InnerPlayer/TrackActions.swift` | Hook for optional extra track actions (button, menu item, sheet) |
| `Sources/InnerPlayer/Theme.swift` | Colour themes, beat pulse (beat-in-bar dots and flash) |
| `Sources/InnerPlayer/Colorful.swift` | Camelot key parsing and colours, BPM colour, Rekordbox colour tags, album-art accent colour, level meters |
| `Sources/InnerPlayer/TrackFilter.swift` | Track-list search, sorting (incl. BPM / key) and "match the deck" filter, filter bar |
| `Sources/InnerPlayer/Thumbnails.swift` | Cached cover thumbnails in three sizes (list, large rows, grid) |
| `Sources/InnerPlayer/TrackGrid.swift` | Grid view of the track list (cover tiles) |
| `Sources/InnerPlayer/TrackInfoView.swift` | ⓘ popover and the shared tag/file info display |
| `Resources/` | App icon (`AppIcon.svg` → `AppIcon.icns` with `tool/make_icon.sh`) |
| `tool/mockups/` | Python generators for SVG design mockups (open and edit them in any vector editor) |

## Things to know

- **Performance:** state that changes many times a second (playhead, selection, crossfader/master, channel
  faders/EQ) lives in small separate objects (`Playhead`, `Inspection`, `MixerState`, `ChannelStrip`) so only the
  views showing it redraw. Putting such state on `LibraryModel`, `DeckEngine` or `Deck` re-renders most of the
  window and makes the scrolling waveforms stutter.
- **Files are the user's:** the app changes files only when the user renames, moves, copies or trashes them in
  the app. Files dragged in from Finder are never moved; existing files are never replaced.
- **Rekordbox** is strictly read-only, and only ever on a copy of its database.
- **Optional extras:** `Package.swift` compiles an optional, separately kept module from
  `Sources/InnerPlayer/Private` (flag `PRIVATE_EXTRAS`) when that folder exists. It isn't part of this repository
  and a normal checkout builds and runs without it.

## Releases

Maintainers push a tag `vX.Y.Z`; the release workflow builds a universal app, zips it and drafts a GitHub
release with the matching [CHANGELOG](CHANGELOG.md) section. Add your changes under *Unreleased* in the changelog.
