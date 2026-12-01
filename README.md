# InnerPlayer

A free, open-source music player and two-deck DJ app for macOS, built with SwiftUI and AVFoundation.
Browse your music folders, keep playlists, mix two decks with tempo and beat sync, and read your
Rekordbox library (playlists, beatgrids, keys) without changing it.

![InnerPlayer in Player mode: deck with waveform, VU meter and volume knob, the track list and the inspector](docs/screenshot.png)

## Download

1. Download `InnerPlayer-<version>.zip` from the [latest release](https://github.com/ktwist/InnerPlayer/releases/latest)
   and unzip it.
2. Move **InnerPlayer.app** to your Applications folder.
3. **First launch:** InnerPlayer isn't notarized by Apple yet, so macOS blocks it the first time
   ("Apple could not verify…"). Click **Done**, then open **System Settings → Privacy & Security**, scroll down
   to *"InnerPlayer" was blocked…* and click **Open Anyway**. You only need to do this once.
   (On macOS 14 you can instead right-click the app → **Open**.)

The first time you add a music folder, macOS asks whether InnerPlayer may access it; click **Allow**.

**Requirements:** macOS 14 Sonoma or later, Apple Silicon or Intel. Rekordbox is optional.

## Modes

Switch with the top icon in the left bar (⌘0). The mode is remembered.

- **DJ mode**: Deck A | mixer | Deck B, with tempo and beat sync.
- **Player mode**: Deck A only. Double-click plays immediately, the next track in the list plays when one ends,
  and ⏮ ⏭ and the media keys skip tracks. Deck B is stopped and hidden, and the crossfader is ignored.
  Player mode has only the main volume: if Deck A's channel fader was lowered in DJ mode, switching to Player mode
  puts the fader at max and lowers the main volume by the same amount, so the level doesn't change. Switching back
  to DJ mode leaves both as they are.

## Features

### Decks (top of the window)
- **Scrolling waveforms** for both decks under one shared playhead, colored by frequency
  (blue = bass, orange = mids, white = highs), with Rekordbox beatgrid lines (brighter on the first beat of each bar).
  Synced decks line up visually. Toggle with ⌘5.
- **Each deck**: cover (click to show the track in the list), title, artist, BPM, key, an overview waveform
  (click to jump), CUE, PLAY, SYNC (⏮ ⏭ in Player mode) and hold-to-nudge ‹ › (±4 % while held).
  The key shows as a coloured Camelot pill, the BPM is tinted by tempo (blue ≤ 110 → red ≥ 140), and the deck glows
  in its cover's main colour. Four dots under the deck letter show the beat in the bar; the letter flashes on each
  beat while playing (stronger on the downbeat; needs a Rekordbox beatgrid).
- **Pitch fader** at the right edge of each deck: tempo % on top (click for ±8/16/50 % range or reset), a vertical
  fader (center = 0 %, up = faster; drag, scroll, double-click to reset) and key lock at the bottom.
- **Jog**: swipe up / down with two fingers (or the mouse wheel) on a deck's row in the scrolling waveforms to nudge
  it faster / slower, like touching a CDJ platter. While playing it's a short bend (3–10 %, at most 18 ms per jog,
  back to tempo within ~0.2 s); while stopped it moves the playhead.
- **Sync**: matches tempo and locks the beats to the other deck. It uses Rekordbox's beatgrid (fitted to
  sub-millisecond precision) plus a continuous 30 Hz phase lock, and holds within ~0.2 ms.
  Without a Rekordbox beatgrid, sync matches tempo only (from the BPM tag).
- **Quantize (Q)**: CUE snaps to the nearest beat; PLAY waits for the other deck's beat; waveform clicks jump by whole beats.
- **Mixer**: per deck a 3-band EQ (H / M / L knobs: high shelf 3 kHz, mid bell 1 kHz, low shelf 150 Hz;
  center = flat, −40 dB … +6 dB), a channel fader and a level meter (after EQ, before the fader; −48 … 0 dB,
  yellow from −12 dB, red from −3 dB, 1 s peak hold); in the middle **Q** (quantize) and the master **VOL** knob;
  the crossfader spans the two channel faders. Knobs and faders also respond to the scroll wheel or two-finger
  trackpad scrolling (trackpad momentum is ignored); double-click resets them.

### Library
- **Folders**: browse local folders. Only audio files are listed (MP3, M4A/AAC, WAV, AIFF, FLAC, ALAC, CAF).
  The list updates by itself when files are added, renamed or removed in Finder; click ↻ to also re-read the
  subfolders after changes made outside the app. Right-click a folder for
  *New Folder…*, *Rename…*, *Show in Finder* and *Move to Trash*. Drag folders in from Finder to add them to the
  sidebar.
- **File management**: right-click tracks for *Rename…*, *Move to Folder…*, *Copy to Folder…* and *Move to Trash*
  (also ⌘⌫ in the list). Drag tracks from the list onto a folder in the sidebar to move them there (hold ⌥ to copy).
  File operations happen only inside the app: files dragged in from Finder are never moved, and folders dragged in
  from Finder are only added to the sidebar.
  Existing files are never replaced. Playlists and loaded decks follow renamed and moved files, and a track
  playing on a deck can't be trashed. Rekordbox tracks can only be copied, so Rekordbox doesn't lose them.
- **Playlists**: InnerPlayer's own playlists. Create one with **+**, drag tracks onto it, or right-click tracks →
  *Add to Playlist*. Press Delete to remove tracks.
- **Rekordbox**: read-only view of your Rekordbox 6/7 playlists and folders. Click ↻ to reload after changes in Rekordbox.
- **Track list**: each row starts with a small cover thumbnail (embedded art or a cover image in the folder). The faint **A** / **B** badges show which deck a track is loaded on (filled while playing); click one
  to load onto that deck. A coloured stripe at the left edge shows the track's Rekordbox colour tag. The **BPM**
  column is tinted by tempo, and the **Key** column shows each track's key as a Camelot code (8A, 9B, …) coloured
  round the wheel, so harmonically compatible keys have similar colours (from Rekordbox's analysis, else the
  file's key tag; musical, Camelot and Open Key notation are read). Double-click loads to a free deck, or plays the track in Player mode. Missing files show ⚠︎.
  - ⓘ **Track info** popover: every tag plus format, bitrate, sample rate, bit depth, size and dates.
- **Search, sort, match** (bar above the track list): type to filter by title, artist, album or key (all words
  must match; accents and case are ignored; "8a" and "am" both find A-minor tracks). ⌘F jumps to the field, Esc
  clears it. Click a column header to sort (BPM and Key too; Key sorts round the Camelot wheel, tracks without a
  value go last); the sort chip on the right goes back to the list's own order. **Match** shows only tracks that
  mix with the last-used deck: compatible key (same, ±1 on the wheel, or relative major/minor) and tempo within
  ±6 % (also at double or half time). It follows the deck as its tempo or track changes. In Player mode the
  queue plays on through the list as shown.
- **Views** (switch at the right of the bar, remembered): **List**, **Large Rows** (40 pt covers) and **Grid**
  (150 pt cover tiles with key, BPM and the A / B deck badges on the art; tracks without art get a colour from
  their title). Selection, double-click, drag, right-click menu, ⌘⌫ and Delete work in all three; arrow keys
  only in the lists.
- **Inspector** (right pane): artwork, artist and title of the selected track, with **Tags** and **File** tabs,
  tinted in the cover's main colour.
  With nothing selected, it shows the last-used deck's track.
- **Icon bar** (left): mode switch, then show or hide panes: ⌘1 Folders, ⌘2 Playlists, ⌘3 Rekordbox, ⌘4 Inspector,
  ⌘5 scrolling waveforms. Drag the lines between panes to resize them; double-click a line to snap that pane back
  to its minimum width.
- **Settings** (⌘,): theme (Graphite = system colours; Midnight and Aubergine are always dark, with their own deck
  colours) and frame rate for the scrolling waveforms (60 / 30 fps).

### Keyboard
| | Low kill | Cue | Play | Sync |
|---|---|---|---|---|
| Deck A | V | Z | X | C |
| Deck B | M | , | . | / |

Low kill turns that deck's **L** knob fully down; pressing again restores it.

The keys are matched by position, so they work on any keyboard layout, and are ignored while typing in a text field.
Also: Space = play/pause the last-used deck (also ignored while typing), ⌘F = search the track list, ⇧⌘A / ⇧⌘B = play/pause a deck. Media keys and Control Center
control the last-used deck.

## Privacy

InnerPlayer works entirely offline: it makes no network connections and collects no data. It reads your music
files and, if Rekordbox is installed, a copy of its library. It writes only its own files:

- Playlists: `~/Library/Application Support/InnerPlayer/playlists.json`
- Sidebar folders, layout and settings: the app's preferences (`io.github.ktwist.innerplayer`)
- Rekordbox snapshot: `~/Library/Caches/InnerPlayer/rekordbox/`. InnerPlayer reads a **copy** of
  `~/Library/Pioneer/rekordbox/master.db` and never touches the original.
- Waveform cache: `~/Library/Caches/InnerPlayer/waveforms/` (~200 KB per track; safe to delete)

Files only change when you rename, move, copy or trash them in InnerPlayer.

## Notes & limitations

- **Rekordbox** is read-only. Smart playlists are listed but not evaluated yet.
- **Sync** aligns beats, not bars. Beat sync needs a Rekordbox beatgrid on both tracks; without one, sync matches
  tempo only (from the BPM tag).

## Ideas / next steps

- Streaming audio (URLs, internet radio)
- Writing playlists back to Rekordbox (XML export)
- Headphone cue, loops and hot cues; audible scrubbing when jogging a stopped deck
- Smart playlist evaluation, shuffle/repeat

Suggestions are welcome in [Issues](https://github.com/ktwist/InnerPlayer/issues).

## Building from source & contributing

```sh
git clone https://github.com/ktwist/InnerPlayer.git
cd InnerPlayer
./build.sh && open build/InnerPlayer.app
```

Needs Xcode 16 or later (Swift 6 toolchain). See [CONTRIBUTING.md](CONTRIBUTING.md) for tests, the project layout
and how to send changes.

## Credits

- Rekordbox database key, schema and analysis-file knowledge: [pyrekordbox](https://github.com/dylanljones/pyrekordbox)
  by Dylan Jones, and Deep Symmetry's [rekordbox export analysis](https://djl-analysis.deepsymmetry.org/rekordbox-export-analysis/).
- Encrypted database access: [SQLCipher](https://www.zetetic.net/sqlcipher/) by Zetetic (BSD-style license, see
  [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)).

InnerPlayer is an independent project, not affiliated with or endorsed by AlphaTheta / Pioneer DJ.
rekordbox and CDJ are trademarks of AlphaTheta Corporation.

## License

[MIT](LICENSE) © 2026 Edin Raimovic
