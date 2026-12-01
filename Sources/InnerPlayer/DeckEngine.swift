import AppKit
import AVFoundation
import MediaPlayer

/// Crossfader and master volume, observed only by the mixer controls.
@MainActor
final class MixerState: ObservableObject {
    /// -1 = only Deck A, 0 = both, 1 = only Deck B.
    @Published var crossfader: Double = 0 { didSet { onCrossfaderChange?() } }
    @Published var masterVolume: Float = 0.9 { didSet { onMasterChange?() } }
    var onCrossfaderChange: (() -> Void)?
    var onMasterChange: (() -> Void)?
}

/// Two decks mixed through a crossfader, with tempo and beat sync.
@MainActor
final class DeckEngine: ObservableObject {
    let engine = AVAudioEngine()
    let decks: [Deck]

    /// -1 = only Deck A, 0 = both, 1 = only Deck B.
    /// Crossfader and master volume live in `mixer` so moving them only redraws the mixer.
    let mixer = MixerState()
    var crossfader: Double {
        get { mixer.crossfader }
        set { mixer.crossfader = newValue }
    }
    var masterVolume: Float {
        get { mixer.masterVolume }
        set { mixer.masterVolume = newValue }
    }
    /// Snap cue, play and jumps to the beatgrid.
    @Published var quantize = UserDefaults.standard.object(forKey: "quantize") as? Bool ?? true {
        didSet { UserDefaults.standard.set(quantize, forKey: "quantize") }
    }
    /// DJ mode: two decks + mixer. Player mode: Deck A only, plays straight through a list.
    @Published var djMode = UserDefaults.standard.object(forKey: "djMode") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(djMode, forKey: "djMode")
            if oldValue && !djMode { carryFaderIntoMaster() }
            applyMode()
        }
    }
    /// Player mode: the list Deck A plays through.
    private var queue: [Track] = []
    /// The deck last used (media keys, Space, album art panel).
    @Published private(set) var activeDeckID = 0

    var activeDeck: Deck { decks[activeDeckID] }

    private var timer: Timer?
    private var ticks = 0
    private var lastTickHost: UInt64 = mach_absolute_time()
    private var isMatchingTempo = false
    private var configObserver: NSObjectProtocol?

    init() {
        decks = [Deck(id: 0, engine: engine), Deck(id: 1, engine: engine)]
        for deck in decks {
            deck.onMixChange = { [weak self] in self?.applyMix() }
            deck.onTempoChange = { [weak self, weak deck] in
                guard let self, let deck else { return }
                self.tempoChanged(on: deck)
            }
        }
        engine.mainMixerNode.outputVolume = masterVolume
        mixer.onCrossfaderChange = { [weak self] in self?.applyMix() }
        mixer.onMasterChange = { [weak self] in
            guard let self else { return }
            self.engine.mainMixerNode.outputVolume = self.mixer.masterVolume
        }
        decks[0].onFinished = { [weak self] in self?.trackFinished() }
        applyMode()
        engine.prepare()
        try? engine.start()

        // The output device changed (headphones plugged in, etc.): the engine stops, so restart it.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for deck in self.decks where deck.isPlaying { deck.pause() }
                try? self.engine.start()
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        setupRemoteCommands()
    }

    func other(_ deck: Deck) -> Deck { decks[1 - deck.id] }

    /// In player mode only Deck A can be used.
    func isEnabled(_ deck: Deck) -> Bool { djMode || deck.id == 0 }

    private func applyMode() {
        if !djMode {
            let b = decks[1]
            b.pause()
            for deck in decks {
                deck.isSynced = false
                deck.setBend(0)
            }
            // Player mode has no pitch fader, so a tempo set in DJ mode couldn't be undone there.
            if decks[0].tempo != 0 { decks[0].setTempo(0) }
            activate(decks[0])
        }
        applyMix()
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = !djMode
        center.previousTrackCommand.isEnabled = !djMode
    }

    /// DJ → Player mode: Player mode has no channel faders (only the main volume), so a lowered
    /// Deck A fader would stay in effect with no way to change it. Fader goes to max and the main
    /// volume takes over its level, so the music is as loud as before the switch. A fader already at
    /// max changes nothing. Switching back to DJ mode leaves both as they are.
    private func carryFaderIntoMaster() {
        let fader = decks[0].volume
        guard fader < 1 else { return }
        masterVolume *= fader
        decks[0].volume = 1
    }

    // MARK: - Player mode

    private func trackFinished() {
        guard !djMode else { return }
        next()
    }

    func next() {
        guard !djMode, let current = decks[0].track,
              let i = queue.firstIndex(where: { $0.url == current.url }), i + 1 < queue.count else { return }
        playInPlayerMode(queue[i + 1], from: decks[0].source)
    }

    /// Restarts the track, or goes to the previous one if within the first 3 seconds.
    func previous() {
        guard !djMode else { return }
        let deck = decks[0]
        if deck.currentPosition() > 3 {
            deck.seek(to: 0)
            return
        }
        guard let current = deck.track,
              let i = queue.firstIndex(where: { $0.url == current.url }), i > 0 else {
            deck.seek(to: 0)
            return
        }
        playInPlayerMode(queue[i - 1], from: deck.source)
    }

    var hasNext: Bool {
        guard let current = decks[0].track, let i = queue.firstIndex(where: { $0.url == current.url }) else { return false }
        return i + 1 < queue.count
    }

    private func playInPlayerMode(_ track: Track, from source: Source?) {
        let deck = decks[0]
        deck.load(track, from: source)
        activate(deck)
        ensureRunning()
        deck.play()
    }

    func activate(_ deck: Deck) {
        if activeDeckID != deck.id { activeDeckID = deck.id }
    }

    // MARK: - Loading

    /// Loads into the given deck, or into a deck that isn't playing.
    /// Player mode: always Deck A, starts playing, and `queue` becomes the list to play through.
    func load(_ track: Track, from source: Source?, into deck: Deck? = nil, queue: [Track]? = nil) {
        if !djMode {
            if let queue { self.queue = queue }
            playInPlayerMode(track, from: source)
            return
        }
        guard let target = deck ?? freeDeck() else {
            NSSound.beep()  // both decks are playing
            return
        }
        target.load(track, from: source)
        activate(target)
        ensureRunning()
    }

    private func freeDeck() -> Deck? {
        let idle = decks.filter { !$0.isPlaying }
        if idle.count == 2 { return idle.first { !$0.isLoaded } ?? decks[0] }
        return idle.first
    }

    /// Files were renamed or moved (old → new): decks and the Player-mode queue follow them.
    func filesMoved(_ moves: [URL: URL]) {
        for deck in decks {
            if let url = deck.track?.url, let new = remap(url, moves) { deck.fileMoved(to: new) }
        }
        queue = queue.map { track in remap(track.url, moves).map { track.moved(to: $0) } ?? track }
    }

    /// True when `url` (a file, or a folder containing it) is playing on a deck.
    func isOnAir(_ url: URL) -> Bool {
        decks.contains { deck in
            guard deck.isPlaying, let playing = deck.track?.url else { return false }
            return remap(playing, from: url, to: url) != nil
        }
    }

    func refreshMetadata(for url: URL) {
        for deck in decks where deck.track?.url == url { deck.refreshMetadata() }
    }

    // MARK: - Transport

    func togglePlay(_ deck: Deck) {
        guard isEnabled(deck) else { return }
        activate(deck)
        ensureRunning()
        if deck.isPlaying {
            deck.pause()
            return
        }
        let master = other(deck)
        guard master.isPlaying,
              let masterGrid = master.analysis.beatgrid, let grid = deck.analysis.beatgrid else {
            deck.play()
            return
        }
        if deck.isSynced { matchTempo(deck) }

        if quantize {
            // Keep the cue exactly where it is and wait (at most one beat) for the moment the
            // other deck reaches the same point in its beat — a cued downbeat lands on the beat.
            let earliest = mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.03)
            let masterPos = master.currentPosition(atHost: earliest)
            var wait = grid.phase(at: deck.position) - masterGrid.phase(at: masterPos)
            wait -= wait.rounded(.down)  // 0 ..< 1 beats
            let seconds = wait * masterGrid.beatLength(at: masterPos) / master.speed
            let start = earliest + AVAudioTime.hostTime(forSeconds: seconds)
            deck.seek(to: deck.position, startAt: AVAudioTime(hostTime: start))
            return
        }
        guard deck.isSynced else {
            deck.play()
            return
        }
        // Synced without quantize: start right away, shifting this deck so its beat phase matches.
        let lead = 0.12
        let startHost = mach_absolute_time() + AVAudioTime.hostTime(forSeconds: lead)
        let masterPos = master.currentPosition(atHost: startHost)
        var diff = masterGrid.phase(at: masterPos) - grid.phase(at: deck.position)
        diff -= diff.rounded()  // shortest way: -0.5 … 0.5 beats
        var target = deck.position + diff * grid.beatLength(at: deck.position)
        if target < 0 { target += grid.beatLength(at: 0) }
        deck.seek(to: target, startAt: AVAudioTime(hostTime: startHost))
    }

    /// CUE button (snaps to the grid when quantize is on).
    func cue(_ deck: Deck) {
        guard isEnabled(deck) else { return }
        activate(deck)
        deck.cue(snap: quantize)
    }

    /// Click on the waveform. With quantize: while playing, jump by whole beats so the deck stays
    /// on the beat; while stopped, land on the nearest beat.
    func jump(_ deck: Deck, to target: Double) {
        activate(deck)
        guard quantize, let grid = deck.analysis.beatgrid else {
            deck.seek(to: target)
            return
        }
        guard deck.isPlaying else {
            deck.seek(to: max(0, grid.nearestBeat(to: target)))
            return
        }
        let start = mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.05)
        let position = deck.currentPosition(atHost: start)
        let length = grid.beatLength(at: position)
        let beats = ((target - position) / length).rounded()
        deck.seek(to: max(0, position + beats * length), startAt: AVAudioTime(hostTime: start))
    }

    /// Pitch bend while a nudge button is held.
    func nudge(_ deck: Deck, _ direction: Int) {
        activate(deck)
        deck.isNudging = true
        deck.setBend(0.04 * Double(direction))
    }

    func endNudge(_ deck: Deck) {
        deck.isNudging = false
        deck.setBend(0)
    }

    /// Two-finger swipe on the big waveform, like touching a CDJ platter: the track moves by
    /// `seconds` (what the fingers covered on screen). Playing: applied as a brief speed change so
    /// the sound stays continuous. Stopped: moves the playhead.
    func jog(_ deck: Deck, by seconds: Double) {
        guard isEnabled(deck), deck.isLoaded, seconds != 0 else { return }
        activate(deck)
        if deck.isPlaying {
            deck.jogOffset = max(-0.018, min(0.018, deck.jogOffset + seconds))
        } else {
            deck.seek(to: deck.position + seconds)
        }
    }

    /// Works off a playing deck's jog offset with a short bend (3–10 %), like touching the edge of
    /// a spinning platter; back to the set tempo within ~0.6 s at most.
    private func applyJog(_ deck: Deck, dt: Double) {
        guard deck.isPlaying else {
            if deck.jogOffset != 0 { deck.jogOffset = 0; deck.setBend(0) }
            return
        }
        // Done once less than 1 ms is left (inaudible), so it doesn't creep toward zero.
        if abs(deck.jogOffset) < 0.001 {
            deck.jogOffset = 0
            if !deck.isNudging, !deck.isSynced { deck.setBend(0) }
            return
        }
        // Proportional, but never below 3 %, so the last bit finishes quickly instead of tailing off.
        let wanted = deck.jogOffset / (deck.rate * 0.05)
        let size = max(0.03, min(0.10, abs(wanted)))
        let bend = wanted < 0 ? -size : size
        deck.setBend(bend)
        deck.jogOffset -= bend * deck.rate * dt
    }

    // MARK: - Sync

    func toggleSync(_ deck: Deck) {
        guard djMode else { return }
        activate(deck)
        if deck.isSynced {
            deck.isSynced = false
            deck.setBend(0)
            return
        }
        let master = other(deck)
        guard master.currentBPM != nil, deck.originalBPM != nil else {
            NSSound.beep()  // need a BPM on both decks
            return
        }
        master.isSynced = false
        master.setBend(0)
        deck.isSynced = true
        matchTempo(deck)
    }

    /// Sets a synced deck's tempo so its BPM equals the other deck's.
    private func matchTempo(_ deck: Deck) {
        guard deck.isSynced, !isMatchingTempo,
              let target = other(deck).currentBPM, let original = deck.originalBPM, original > 0 else { return }
        let tempo = target / original - 1
        guard abs(tempo - deck.tempo) > 1e-6 else { return }
        isMatchingTempo = true
        deck.setTempo(tempo)
        isMatchingTempo = false
    }

    private func tempoChanged(on deck: Deck) {
        if deck.isSynced { matchTempo(deck) }
        if other(deck).isSynced { matchTempo(other(deck)) }
    }

    /// Phase lock, run 30× a second for the synced deck. The time-stretcher doesn't run at
    /// *exactly* the requested speed, so open-loop tempo matching slowly drifts; this measures the
    /// beat offset and applies a small proportional speed correction (key lock keeps pitch steady).
    private func lockPhase(_ deck: Deck) {
        let master = other(deck)
        guard deck.isPlaying, master.isPlaying, !deck.isNudging, deck.isSettled, master.isSettled,
              let masterGrid = master.analysis.beatgrid, let grid = deck.analysis.beatgrid else {
            if !deck.isNudging, deck.bendAmount != 0 { deck.setBend(0) }
            return
        }
        // Only compare readings from the same audio buffer: occasionally one deck has already
        // been rendered for the next buffer and the other not yet, which looks like a one-buffer
        // (~11 ms) jump that isn't real.
        guard let deckRender = deck.player.lastRenderTime, let masterRender = master.player.lastRenderTime,
              deckRender.isHostTimeValid, masterRender.isHostTimeValid,
              max(deckRender.hostTime, masterRender.hostTime) - min(deckRender.hostTime, masterRender.hostTime)
                < AVAudioTime.hostTime(forSeconds: 0.001) else { return }
        let now = mach_absolute_time()
        let position = deck.currentPosition(atHost: now)
        var diff = masterGrid.phase(at: master.currentPosition(atHost: now)) - grid.phase(at: position)
        diff -= diff.rounded()  // shortest way: -0.5 … 0.5 beats
        // Seconds of this track to catch up (+) or give back (−). Remove it over ~0.3 s,
        // bending at most 2 % for small errors and 8 % for big ones.
        let error = diff * grid.beatLength(at: position)
        let limit = abs(error) > 0.02 ? 0.08 : 0.02
        let bend = max(-limit, min(limit, error / (deck.rate * 0.3)))
        deck.setBend(bend)
    }

    // MARK: - Mix

    private func applyMix() {
        // Both decks at full volume in the middle; each fades out smoothly toward the far side.
        // Player mode: Deck A at full level, crossfader ignored.
        let x = djMode ? crossfader : -1
        let gainA = x <= 0 ? 1 : cos(x * .pi / 2)
        let gainB = djMode ? (x >= 0 ? 1 : cos(-x * .pi / 2)) : 0
        decks[0].channel.outputVolume = decks[0].volume * Float(gainA)
        decks[1].channel.outputVolume = decks[1].volume * Float(gainB)
    }

    private func ensureRunning() {
        if !engine.isRunning { try? engine.start() }
    }

    private func tick() {
        // The phase lock runs at 30 Hz; the on-screen position (overview playhead, times)
        // only needs 10 Hz. The scrolling strip reads the exact position itself every frame.
        // Real time since the last tick (the timer can fire a little late).
        let now = mach_absolute_time()
        let dt = min(0.1, AVAudioTime.seconds(forHostTime: now - lastTickHost))
        lastTickHost = now
        if ticks % 3 == 0 { for deck in decks { deck.updatePosition() } }
        for deck in decks {
            if deck.jogOffset != 0 {
                applyJog(deck, dt: dt)  // jogging takes over until the movement is done
            } else if deck.isSynced {
                lockPhase(deck)
            }
        }
        for deck in decks {
            deck.meter.update(dt: dt)
            if !djMode, deck.id == 0 { deck.vu.update(dt: dt) }   // the VU meter shows only in Player mode
            deck.pulse.update(beat: deck.analysis.beatgrid?.beat(at: deck.currentPosition()), isPlaying: deck.isPlaying)
        }
        ticks += 1
        if ticks % 30 == 0 { updateNowPlaying() }
    }

    // MARK: - Media keys & Control Center (control the active deck)

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.activeDeck.isPlaying else { return }
                self.togglePlay(self.activeDeck)
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.activeDeck.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.togglePlay(self.activeDeck)
            }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = e.positionTime
            Task { @MainActor in self?.activeDeck.seek(to: position) }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
    }

    private func updateNowPlaying() {
        let center = MPNowPlayingInfoCenter.default()
        let deck = activeDeck
        guard let track = deck.track else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: deck.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: deck.position,
            MPNowPlayingInfoPropertyPlaybackRate: deck.isPlaying ? deck.rate : 0.0,
        ]
        if let image = deck.artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        center.nowPlayingInfo = info
        center.playbackState = deck.isPlaying ? .playing : .paused
    }
}

// MARK: - Profiling hook

extension DeckEngine {
    /// For performance testing only. Launch with
    /// `INNERPLAYER_PROFILE="/path/a.mp3|/path/b.mp3"` to load both decks, sync B, and play
    /// both silently. Does nothing on a normal launch.
    func startProfilingRunIfRequested() {
        guard let spec = ProcessInfo.processInfo.environment["INNERPLAYER_PROFILE"] else { return }
        let paths = spec.split(separator: "|").map(String.init)
        guard paths.count == 2 else { return }
        masterVolume = 0
        load(Track(url: URL(fileURLWithPath: paths[0])), from: nil, into: decks[0])
        load(Track(url: URL(fileURLWithPath: paths[1])), from: nil, into: decks[1])
        Task {
            try? await Task.sleep(for: .seconds(2))
            decks[0].seek(to: 30)
            togglePlay(decks[0])
            try? await Task.sleep(for: .seconds(0.5))
            toggleSync(decks[1])
            decks[1].seek(to: 40)
            togglePlay(decks[1])
        }
    }
}
