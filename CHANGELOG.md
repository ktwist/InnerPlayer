# Changelog

All notable changes to InnerPlayer. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.7.1] - 2026-12-01

### Changed
- Simpler app icon: one scale arc with the key marks instead of a ring of ticks.

### Added
- Website at https://ktwist.github.io/InnerPlayer/ (in `docs/`).

## [0.7.0] - 2026-12-01

First public release.

### Player and DJ modes
- **Player mode**: one deck with a large cover, the queue plays on through the track list, media keys and
  Control Center skip tracks. Its own soft, monochrome look (raised and recessed surfaces lit from the top
  left), a transport bar, current / total time, a large volume knob and an analog VU meter (can be hidden).
- **DJ mode**: two decks and a mixer: 3-band EQ with low kill, channel faders, level meters, crossfader and
  master volume.
- Tempo and beat sync from Rekordbox beatgrids with a continuous phase lock (within ~0.2 ms), quantize, jog
  and nudge, pitch fader with ±8/16/50 % ranges and key lock.
- Scrolling waveforms coloured by frequency, with beatgrid lines and a beat-in-bar indicator.

### Library
- Browse music folders (MP3, M4A/AAC, WAV, AIFF, FLAC, ALAC, CAF); the list follows changes made in Finder.
- InnerPlayer playlists, and a read-only view of Rekordbox 6/7 playlists.
- Rename, move, copy and trash tracks and folders inside the app.
- Search, sorting by any column (keys round the Camelot wheel), and **Match**: only tracks that mix with the
  playing deck by key and tempo.
- List, Large Rows and Grid views; inspector with every tag and file detail.
- Camelot key colours, BPM tint, Rekordbox colour tags, album-art tint.
- Themes: Graphite (system colours), Midnight and Aubergine.

[Unreleased]: https://github.com/ktwist/InnerPlayer/compare/v0.7.1...HEAD
[0.7.1]: https://github.com/ktwist/InnerPlayer/releases/tag/v0.7.1
[0.7.0]: https://github.com/ktwist/InnerPlayer/releases/tag/v0.7.0
