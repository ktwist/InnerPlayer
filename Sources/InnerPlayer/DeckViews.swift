import SwiftUI

extension Deck {
    var color: Color { id == 0 ? Theme.current.deckA : Theme.current.deckB }
}

/// Top section: scrolling waveforms, then Deck A | mixer | Deck B.
struct DecksBar: View {
    @EnvironmentObject private var engine: DeckEngine
    @AppStorage("showBeatStrip") private var showBeatStrip = true
    @AppStorage(SettingsKeys.showVUMeter) private var showVUMeter = true

    var body: some View {
        VStack(spacing: 0) {
            if showBeatStrip {
                BeatStrip()
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            // Every panel fills the row, and the row is as tall as a deck, so the mixer always
            // matches the decks' height (and nothing changes height between modes).
            HStack(alignment: .top, spacing: 10) {
                DeckView(deck: engine.decks[0])
                    .frame(maxHeight: .infinity)
                if engine.djMode {
                    MixerView(engine: engine, mixer: engine.mixer, deckA: engine.decks[0], deckB: engine.decks[1],
                              stripA: engine.decks[0].strip, stripB: engine.decks[1].strip)
                        .frame(maxHeight: .infinity)
                    DeckView(deck: engine.decks[1])
                        .frame(maxHeight: .infinity)
                } else {
                    if showVUMeter {
                        VUMeterView(meter: engine.decks[0].vu)
                            .frame(width: 196, height: DeckView.playerArtSize)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                    PlayerVolume(mixer: engine.mixer, showVUMeter: $showVUMeter)
                        .frame(maxHeight: .infinity)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            Divider()
        }
        // The toggle (⌘5) changes the stored setting from another view, so the animation has to
        // be attached here to apply.
        .animation(.easeInOut(duration: 0.25), value: showBeatStrip)
        .clipped()
        .themeBar()
    }
}

// MARK: - Deck

struct DeckView: View {
    @EnvironmentObject private var engine: DeckEngine
    @EnvironmentObject private var library: LibraryModel
    @ObservedObject var deck: Deck
    @State private var isDropTarget = false

    private var isActive: Bool { engine.activeDeckID == deck.id }
    /// Player mode: one deck across the window, so a big cover leads and there's no deck letter
    /// or pitch fader (tempo is reset to 0 % when switching to Player mode).
    private var isPlayerLayout: Bool { !engine.djMode }
    /// Inner padding of a deck.
    static let padding: CGFloat = 10
    /// Height of header + waveform + controls.
    static let contentHeight: CGFloat = 126
    /// Player-mode cover: square, edge to edge on the left (top, left and bottom of the deck).
    static let playerArtSize: CGFloat = contentHeight + 2 * padding

    var body: some View {
        Group {
            if isPlayerLayout { playerDeck } else { djDeck }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { engine.activate(deck) })
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { audioExtensions.contains($0.pathExtension.lowercased()) })
            else { return false }
            let track = library.tracks.first { $0.url == url } ?? Track(url: url)
            engine.load(track, from: library.source, into: deck)
            return true
        } isTargeted: { isDropTarget = $0 }
    }

    // MARK: DJ mode

    private var djDeck: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 8) {
                header
                WaveformView(deck: deck, playhead: deck.playhead)
                    .frame(height: 46)
                controls
            }
            PitchColumn(deck: deck)
                .frame(maxHeight: .infinity)
        }
        .padding(Self.padding)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(deck.color.opacity(isDropTarget ? 0.18 : isActive ? 0.07 : 0.03))
                // Glow in the cover's colour, strongest behind the artwork.
                if let tint = deck.artColor {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LinearGradient(colors: [tint.opacity(isActive ? 0.32 : 0.2), tint.opacity(0.02)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.6), value: deck.artColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(deck.color.opacity(isDropTarget ? 0.9 : isActive ? 0.45 : 0.12),
                              lineWidth: isDropTarget ? 2 : 1)
        )
        .animation(.easeOut(duration: 0.15), value: isDropTarget)
    }

    // MARK: Player mode (neumorphic, monochrome; see Neumorphic.swift)

    /// Cover | title, BPM · waveform well · transport and time.
    private var playerDeck: some View {
        HStack(alignment: .top, spacing: 14) {
            coverButton(size: Self.playerArtSize - 20, cornerRadius: 4)
                .shadow(color: .black.opacity(0.45), radius: 4, x: 3, y: 3)
                .padding(10)
            VStack(spacing: 8) {
                playerHeader
                WaveformView(deck: deck, playhead: deck.playhead, style: .player)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .frame(height: 46)
                    .neuInset(cornerRadius: 6)
                playerControls
            }
            .padding(.vertical, Self.padding)
            .padding(.trailing, 14)
        }
        .frame(height: Self.playerArtSize)
        .neuRaised(cornerRadius: 8, depth: 0.8)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(isDropTarget ? 0.8 : 0), lineWidth: 2)
        )
        .animation(.easeOut(duration: 0.15), value: isDropTarget)
    }

    private var playerHeader: some View {
        // Centred, so the key pill sits level with the large BPM digits (baseline alignment hangs it low).
        HStack(alignment: .center, spacing: 10) {
            titleLine
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 6)
            if let key = deck.analysis.key {
                let code = CamelotKey.parse(key)?.code ?? key
                Text(code)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .frame(minWidth: 34, minHeight: 20)
                    .padding(.horizontal, 2)
                    .neuRaised(cornerRadius: 4, depth: 0.5)
                    .help(key == code ? key : "\(key) (\(code))")
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(deck.currentBPM.map { String(format: "%.2f", $0) } ?? "—")
                    .font(.system(size: 26, weight: .light).monospacedDigit())
                Text("BPM")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(.secondary)
                    // Optical alignment with the waveform well, set by eye in Affinity
                    // (tool/mockups/player_align_svg.py).
                    .padding(.trailing, 3.75)
            }
        }
        .frame(height: Self.playerHeaderHeight)
    }

    private var playerControls: some View {
        HStack(spacing: 12) {
            NeuTransport(items: [
                .init(id: "previous", systemImage: "backward.end.fill", help: "Previous track (or restart)") {
                    engine.previous()
                },
                .init(id: "play", systemImage: deck.isPlaying ? "pause.fill" : "play.fill", width: 72,
                      isLit: deck.isPlaying, help: "Play / Pause (X or ⇧⌘A)",
                      shortcut: KeyboardShortcut("a", modifiers: [.command, .shift])) {
                    engine.togglePlay(deck)
                },
                .init(id: "next", systemImage: "forward.end.fill", isEnabled: engine.hasNext, help: "Next track") {
                    engine.next()
                },
            ])
            Spacer(minLength: 0)
            TimeReadout(deck: deck, playhead: deck.playhead)
                .padding(.trailing, 4.75)   // optical alignment with the well, like the BPM above
        }
        .frame(height: 36)
    }

    // Title, artwork, BPM, key

    private var header: some View {
        HStack(spacing: 10) {
            if !isPlayerLayout {
                DeckLetterBadge(name: deck.name, color: deck.color, pulse: deck.pulse)
                coverButton(size: 40, cornerRadius: 4)
            }

            if isPlayerLayout {
                titleLine
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                // DJ mode: decks are narrower, so title and artist get a line each.
                VStack(alignment: .leading, spacing: 1) {
                    Text(deck.track?.title ?? "Drop a track here")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(deck.track == nil ? .secondary : .primary)
                    if let error = deck.loadError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    } else {
                        // " " keeps the line's height when the track has no artist.
                        Text(deck.track.map { $0.artist.isEmpty ? " " : $0.artist } ?? "or double-click one in the list")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
            }

            Spacer(minLength: 6)

            if let key = deck.analysis.key {
                KeyPill(key: key, font: .caption.weight(.bold))
            }
            Text(deck.currentBPM.map { String(format: "%.2f", $0) } ?? "—")
                .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(deck.currentBPM.map(bpmColor) ?? .primary)
        }
        // Fixed, so loading a track never moves the deck. DJ mode: as tall as the 40 pt cover.
        .frame(height: isPlayerLayout ? Self.playerHeaderHeight : Self.headerHeight)
    }

    /// Player mode: "Title — Artist" on one line (or the load error in place of the artist).
    private var titleLine: Text {
        let size: Font = .title3
        guard let track = deck.track else {
            return Text("Drop a track here, or double-click one in the list")
                .font(size)
                .foregroundStyle(.secondary)
        }
        var line = Text(track.title).font(size.weight(.semibold)).foregroundStyle(.primary)
        if let error = deck.loadError {
            line = line + Text("  —  ").font(size).foregroundStyle(.tertiary)
                + Text(error).font(size).foregroundStyle(.red)
        } else if !track.artist.isEmpty {
            line = line + Text("  —  ").font(size).foregroundStyle(.tertiary)
                + Text(track.artist).font(size).foregroundStyle(.secondary)
        }
        return line
    }

    static let headerHeight: CGFloat = 40
    /// Player mode: one text line; the 12 pt saved go to the waveform, so the deck stays 126 pt tall.
    static let playerHeaderHeight: CGFloat = 28

    /// The track's cover; click to show the track in the list.
    private func coverButton(size: CGFloat, cornerRadius: CGFloat) -> some View {
        Button {
            if let track = deck.track { library.reveal(track.url, in: deck.source) }
        } label: {
            ArtworkView(image: deck.artwork, cornerRadius: cornerRadius)
                .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .disabled(deck.track == nil)
        .help("Show in Track List")
    }

    // Cue, play, sync, nudge, key lock, tempo

    private var controls: some View {
        HStack(spacing: 8) {
            DeckButton(label: "CUE", color: .orange, isLit: false) { engine.cue(deck) }
                .help("Stopped: set cue point. Playing: jump back to cue. (\(deck.id == 0 ? "Z" : ","))")
            DeckButton(systemImage: deck.isPlaying ? "pause.fill" : "play.fill",
                       color: .green, isLit: deck.isPlaying) {
                engine.togglePlay(deck)
            }
            .keyboardShortcut(deck.id == 0 ? "a" : "b", modifiers: [.command, .shift])
            .help("Play / Pause (\(deck.id == 0 ? "X" : ".") or ⇧⌘\(deck.name))")
            if engine.djMode {
                DeckButton(label: "SYNC", color: deck.color, isLit: deck.isSynced) {
                    engine.toggleSync(deck)
                }
                .help((deck.hasBeatgrid
                      ? "Match tempo and beats to the other deck"
                      : "No Rekordbox beatgrid: matches tempo only") + " (\(deck.id == 0 ? "C" : "/"))")
            } else {
                DeckButton(systemImage: "backward.end.fill", color: .secondary, isLit: false) { engine.previous() }
                    .help("Previous track (or restart)")
                DeckButton(systemImage: "forward.end.fill", color: .secondary, isLit: false) { engine.next() }
                    .disabled(!engine.hasNext)
                    .help("Next track")
            }

            HStack(spacing: 2) {
                NudgeButton(systemImage: "chevron.left") { pressed in
                    pressed ? engine.nudge(deck, -1) : engine.endNudge(deck)
                }
                NudgeButton(systemImage: "chevron.right") { pressed in
                    pressed ? engine.nudge(deck, 1) : engine.endNudge(deck)
                }
            }
            .help("Hold to slow down / speed up briefly")

            Spacer(minLength: 0)
        }
    }
}

/// Right edge of a deck: tempo % (click for range / reset), vertical pitch fader, key lock.
struct PitchColumn: View {
    @ObservedObject var deck: Deck

    var body: some View {
        VStack(spacing: 5) {
            Menu {
                ForEach([0.08, 0.16, 0.5], id: \.self) { range in
                    Button("Range ±\(Int(range * 100))%") {
                        deck.tempoRange = range
                        if abs(deck.tempo) > range { deck.setTempo(deck.tempo < 0 ? -range : range) }
                    }
                }
                Divider()
                Button("Reset Tempo") { deck.setTempo(0) }
                    .disabled(deck.isSynced)
            } label: {
                Text(String(format: "%+.1f%%", deck.tempo * 100))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(deck.tempo == 0 ? Color.secondary : (deck.isSynced ? deck.color : .primary))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Tempo (range ±\(Int(deck.tempoRange * 100))%) — click for range / reset")

            PitchFader(deck: deck)
                .frame(minHeight: 50, maxHeight: .infinity)

            DeckButton(systemImage: deck.keyLock ? "lock.fill" : "lock.open", color: .secondary,
                       minWidth: 26, isLit: deck.keyLock) {
                deck.keyLock.toggle()
            }
            .help(deck.keyLock ? "Key lock on: tempo changes keep the pitch" : "Key lock off: pitch follows tempo")
        }
        .frame(width: 44)
    }
}

/// Vertical tempo fader: center = 0 %, up = faster. Fill grows from the center to the cap.
/// Drag or scroll to move, double-click to reset; dimmed (and following the master) while synced.
struct PitchFader: View {
    @ObservedObject var deck: Deck

    /// -1 (bottom, slowest) … +1 (top, fastest).
    private var position: Double {
        deck.tempoRange > 0 ? max(-1, min(1, deck.tempo / deck.tempoRange)) : 0
    }

    private var isEnabled: Bool { deck.isLoaded && !deck.isSynced }

    private func set(_ p: Double) {
        deck.setTempo(max(-1, min(1, p)) * deck.tempoRange)
    }

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let travel = max(1, h - 10)
            let mid = h / 2
            let y = 5 + travel * CGFloat((1 - position) / 2)
            ZStack(alignment: .top) {
                Capsule().fill(Color.secondary.opacity(0.2)).frame(width: 4)
                    .padding(.vertical, 5)
                // Center (0 %) tick
                Rectangle().fill(Color.secondary.opacity(0.6)).frame(width: 14, height: 1)
                    .offset(y: mid)
                // Fill from center to the cap
                Capsule().fill(deck.color.opacity(0.8))
                    .frame(width: 4, height: abs(y - mid))
                    .offset(y: min(y, mid))
                // + / − marks
                Text("+").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                    .offset(x: -12, y: 0)
                Text("−").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                    .offset(x: -12, y: h - 11)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color(nsColor: .controlColor))
                    .overlay(Rectangle().fill(deck.color).frame(height: 2))
                    .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                    .frame(width: 24, height: 10)
                    .offset(y: y - 5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                guard isEnabled else { return }
                set(1 - 2 * Double((g.location.y - 5) / travel))
            })
            .simultaneousGesture(TapGesture(count: 2).onEnded { if isEnabled { deck.setTempo(0) } })
        }
        .opacity(isEnabled ? 1 : 0.45)
        .onScrollWheel { _, dy in
            guard isEnabled else { return }
            set(position + Double(dy / 300))
        }
        .help(deck.isSynced ? "Tempo follows the other deck while SYNC is on"
              : "Tempo: drag or scroll (up = faster), double-click for 0 %")
    }
}

/// Small rounded deck button that lights up in its color when on.
struct DeckButton: View {
    var label: String? = nil
    var systemImage: String? = nil
    let color: Color
    var minWidth: CGFloat = 34
    /// How strong the fill is when lit (1 = solid color).
    var litOpacity: Double = 1
    let isLit: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 12, weight: .bold))
                } else if let label {
                    Text(label).font(.system(size: 10, weight: .bold, design: .rounded))
                }
            }
            .foregroundStyle(isLit ? Color.white : color)
            .frame(minWidth: minWidth, minHeight: 24)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isLit ? color.opacity(litOpacity) : color.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(color.opacity(isLit ? 0 : 0.5), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Acts while held down (pitch bend).
struct NudgeButton: View {
    let systemImage: String
    let onPress: (Bool) -> Void
    @State private var isPressed = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 11, weight: .bold))
            .frame(width: 22, height: 24)
            .foregroundStyle(isPressed ? Color.white : Color.secondary)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isPressed ? Color.accentColor : Color.secondary.opacity(0.12))
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isPressed { isPressed = true; onPress(true) }
                    }
                    .onEnded { _ in
                        isPressed = false
                        onPress(false)
                    }
            )
    }
}

// MARK: - Waveform

struct WaveformView: View {
    enum Style { case dj, player }

    @EnvironmentObject private var engine: DeckEngine
    @ObservedObject var deck: Deck
    @ObservedObject var playhead: Playhead
    /// Player: monochrome, no background (it sits in a recessed well) and no times (shown beside it).
    var style: Style = .dj

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let position = playhead.position
            let progress = deck.duration > 0 ? position / deck.duration : 0
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.black.opacity(style == .dj ? 0.25 : 0))
                // Drawn once per track; only the overlays below move.
                OverviewBands(data: deck.overview, id: deck.overviewID, monochrome: style == .player)
                    .equatable()
                    .padding(.horizontal, 2)
                // Dimmed: DJ mode the played part, Player mode the part still to come.
                if style == .dj {
                    Rectangle()
                        .fill(Color.black.opacity(0.45))
                        .frame(width: width * progress)
                } else {
                    // Dimmed towards the well's own dark colour: a deck-coloured dim made the well look
                    // like it ended where the waveform does.
                    Rectangle()
                        .fill(Color.black.opacity(0.4))
                        .frame(width: width * (1 - progress))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                // Cue marker
                if deck.isLoaded, deck.duration > 0 {
                    Rectangle()
                        .fill(style == .dj ? Color.orange : Color.secondary)
                        .frame(width: 2)
                        .offset(x: width * deck.cuePoint / deck.duration)
                        .opacity(0.8)
                }
                // Playhead (Player mode: glowing)
                Rectangle()
                    .fill(style == .dj ? Color.white : Color.primary)
                    .frame(width: 2)
                    .shadow(color: style == .dj ? .black.opacity(0.5) : .primary.opacity(0.8), radius: style == .dj ? 1 : 3)
                    .offset(x: max(0, width * progress - 1))

                // Times
                if style == .dj { HStack {
                    Text(formatTime(position))
                    Spacer()
                    Text("-" + formatTime(max(0, deck.duration - position)))
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.9))
                .shadow(color: .black.opacity(0.8), radius: 1)
                .padding(.horizontal, 5)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 2) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onEnded { value in
                    guard deck.duration > 0, width > 0 else { return }
                    engine.jump(deck, to: Double(max(0, min(1, value.location.x / width))) * deck.duration)
                }
            )
        }
    }
}

/// The colored overview bars. Equatable by id, so SwiftUI skips redrawing while only the
/// playhead moves.
struct OverviewBands: View, Equatable {
    let data: WaveformData?
    let id: UUID
    var monochrome = false

    static func == (lhs: OverviewBands, rhs: OverviewBands) -> Bool {
        lhs.id == rhs.id && lhs.monochrome == rhs.monochrome
    }

    var body: some View {
        Canvas { context, size in
            guard let data else {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: size.height / 2))
                line.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                context.stroke(line, with: .color(.secondary.opacity(0.4)), lineWidth: 1)
                return
            }
            drawBands(data, in: &context, size: size, from: 0, to: Double(data.count),
                      colors: monochrome ? WaveColors.monochrome : WaveColors.bands)
        }
    }
}

// MARK: - Colored waveform drawing

enum WaveColors {
    static let low = Color(red: 0.18, green: 0.45, blue: 1.0)
    static let mid = Color(red: 1.0, green: 0.62, blue: 0.18)
    static let high = Color.white

    /// Fill for bass, mids and highs.
    static let bands = (low, mid.opacity(0.9), high.opacity(0.85))
    /// Player mode: shades of the primary colour (bass strongest, highs as a bright core).
    static let monochrome = (Color.primary.opacity(0.55), Color.primary.opacity(0.75), Color.primary)
}

/// Draws bass (blue), mids (orange) and highs (white) as mirrored bars, one column per 2 px.
/// `from`/`to` are fractional point indexes into `data` mapped across the width.
func drawBands(_ data: WaveformData, in context: inout GraphicsContext, size: CGSize,
               from: Double, to: Double, colors: (Color, Color, Color) = WaveColors.bands) {
    let mid = size.height / 2
    let column: CGFloat = 2
    let columns = Int(size.width / column)
    guard columns > 0, to > from else { return }
    var low = Path(), middle = Path(), high = Path()
    let perColumn = (to - from) / Double(columns)
    for c in 0..<columns {
        let i0 = Int((from + Double(c) * perColumn).rounded(.down))
        let i1 = max(i0 + 1, Int((from + Double(c + 1) * perColumn).rounded(.down)))
        guard i1 > 0, i0 < data.count else { continue }
        var l: Float = 0, m: Float = 0, h: Float = 0
        for i in max(0, i0)..<min(data.count, i1) {
            l = max(l, data.low[i]); m = max(m, data.mid[i]); h = max(h, data.high[i])
        }
        let x = CGFloat(c) * column
        func bar(_ v: Float, _ scale: CGFloat) -> CGRect {
            let half = max(0.5, CGFloat(v) * (mid - 1) * scale)
            return CGRect(x: x, y: mid - half, width: column - 0.5, height: half * 2)
        }
        low.addRect(bar(l, 1.0))
        middle.addRect(bar(m, 0.7))
        high.addRect(bar(h, 0.4))
    }
    context.fill(low, with: .color(colors.0))
    context.fill(middle, with: .color(colors.1))
    context.fill(high, with: .color(colors.2))
}

// MARK: - Beat strip (zoomed, scrolling, both decks aligned)

/// Both decks' zoomed waveforms stacked under one center playhead, with beatgrid lines.
/// When the decks are in sync, kicks and grid lines line up vertically.
struct BeatStrip: View {
    @EnvironmentObject private var engine: DeckEngine

    var body: some View {
        VStack(spacing: 2) {
            // Player mode: Deck A uses the height of both rows, so the strip doesn't change size.
            ScrollingWaveform(deck: engine.decks[0], playhead: engine.decks[0].playhead,
                              height: engine.djMode ? 56 : 114)
            if engine.djMode {
                ScrollingWaveform(deck: engine.decks[1], playhead: engine.decks[1].playhead, height: 56)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }
}

struct ScrollingWaveform: View {
    @ObservedObject var deck: Deck
    /// Redraws on seeks and cues while stopped.
    @ObservedObject var playhead: Playhead
    var height: CGFloat = 56
    @AppStorage(SettingsKeys.waveformFPS) private var framesPerSecond = 60
    @Environment(\.deckEngine) private var engine
    @State private var width: CGFloat = 1
    /// Fraction of the on-screen finger movement applied to the track.
    static let jogSensitivity = 0.045

    var body: some View {
        ScrollingWaveformLayers(deck: deck, position: playhead.position, isPlaying: deck.isPlaying,
                                cuePoint: deck.cuePoint, hasWaveform: deck.waveform != nil,
                                framesPerSecond: framesPerSecond)
            .background(Color.black.opacity(0.55))
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear { width = geo.size.width }
                    .onChange(of: geo.size.width) { width = geo.size.width }
            })
            // Jog: vertical two-finger swipe (or mouse wheel). Up = forward / faster, down = back /
            // slower, like the knobs and faders. Scaled well below 1:1 so it's a fine nudge.
            .onScrollWheel { dx, dy in
                guard abs(dy) > abs(dx) else { return }
                let secondsAcross = WaveformScrollView.span * deck.rate
                engine?.jog(deck, by: Double(dy / max(1, width)) * secondsAcross * Self.jogSensitivity)
            }
            .help("Swipe up / down with two fingers to nudge the track faster / slower, like touching a CDJ platter")
            .overlay(alignment: .topLeading) {
                Text(deck.name)
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(deck.color, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(4)
            }
            .overlay {
                if deck.track == nil {
                    Text("Deck \(deck.name) empty")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.4))
                } else if deck.waveform == nil {
                    ProgressView().controlSize(.small)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .frame(height: height)
    }
}

/// Bridges the Core Animation waveform view into SwiftUI. The values passed in only exist so
/// SwiftUI calls `updateNSView` when they change (seek, cue, play/pause, waveform ready);
/// while playing, the view animates itself without involving SwiftUI.
struct ScrollingWaveformLayers: NSViewRepresentable {
    let deck: Deck
    let position: Double
    let isPlaying: Bool
    let cuePoint: Double
    let hasWaveform: Bool
    let framesPerSecond: Int

    func makeNSView(context: Context) -> WaveformScrollView {
        let view = WaveformScrollView()
        view.deck = deck
        return view
    }

    func updateNSView(_ view: WaveformScrollView, context: Context) {
        view.deck = deck
        view.setFrameRate(framesPerSecond)
        view.setAnimating(isPlaying)
        view.refresh()
    }
}

/// The scrolling waveform as Core Animation layers, driven by its own display link.
/// Each frame only repositions a few layers (waveform tiles, beat lines, cue, end marker),
/// so the rest of the window isn't re-rendered 60 times a second.
final class WaveformScrollView: NSView {
    /// Real-time seconds across the width (same for both decks, so tempos compare visually).
    static let span = 8.0

    weak var deck: Deck?

    private var link: CADisplayLink?
    private var wantsAnimation = false
    private var framesPerSecond = 60
    private var tileLayers: [Int: CALayer] = [:]
    /// The tile set the layers were made from; a new track means new images.
    private var shownTiles: ObjectIdentifier?
    private let tileContainer = CALayer()
    private let beatLines = CAShapeLayer()
    private let downbeatLines = CAShapeLayer()
    private let downbeatTicks = CAShapeLayer()
    private let playedShade = CALayer()
    private let endShade = CALayer()
    private let cueMarker = CAShapeLayer()
    private let playheadLine = CALayer()

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        guard let root = layer else { return }
        root.masksToBounds = true
        beatLines.strokeColor = NSColor.white.withAlphaComponent(0.22).cgColor
        beatLines.lineWidth = 1
        downbeatLines.strokeColor = NSColor.white.withAlphaComponent(0.75).cgColor
        downbeatLines.lineWidth = 1.5
        downbeatTicks.fillColor = NSColor.systemRed.cgColor
        playedShade.backgroundColor = NSColor.black.withAlphaComponent(0.3).cgColor
        endShade.backgroundColor = NSColor.black.withAlphaComponent(0.5).cgColor
        cueMarker.fillColor = NSColor.systemOrange.cgColor
        playheadLine.backgroundColor = NSColor.white.cgColor
        for sublayer in [tileContainer, playedShade, beatLines, downbeatLines, downbeatTicks,
                         cueMarker, endShade, playheadLine] {
            root.addSublayer(sublayer)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            link?.invalidate()
            link = nil
        } else if link == nil {
            let link = displayLink(target: self, selector: #selector(step))
            link.preferredFrameRateRange = frameRateRange
            link.add(to: .main, forMode: .common)
            link.isPaused = !wantsAnimation
            self.link = link
        }
    }

    private var frameRateRange: CAFrameRateRange {
        let fps = Float(framesPerSecond)
        return CAFrameRateRange(minimum: fps, maximum: fps, preferred: fps)
    }

    /// 60 fps (smoothest) or 30 fps (about half the drawing work), from Settings.
    func setFrameRate(_ fps: Int) {
        guard fps != framesPerSecond else { return }
        framesPerSecond = fps
        link?.preferredFrameRateRange = frameRateRange
    }

    func setAnimating(_ animating: Bool) {
        wantsAnimation = animating
        link?.isPaused = !animating
    }

    override func layout() {
        super.layout()
        refresh()
    }

    @objc private func step() { refresh() }

    func refresh() {
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        tileContainer.frame = bounds
        playedShade.frame = CGRect(x: 0, y: 0, width: w / 2, height: h)
        playheadLine.frame = CGRect(x: w / 2 - 1, y: 0, width: 2, height: h)

        guard let deck, deck.isLoaded else {
            clearTiles()
            for shape in [beatLines, downbeatLines, downbeatTicks, cueMarker] { shape.path = nil }
            endShade.frame = .zero
            return
        }
        let position = deck.currentPosition()
        // Zoom follows the tempo setting only, so jogs and nudges don't make the view breathe.
        let span = Self.span * deck.rate
        let start = position - span / 2
        func x(_ t: Double) -> CGFloat { CGFloat((t - start) / span) * w }

        // Waveform tiles
        let tilesID = deck.tiles.map(ObjectIdentifier.init)
        if tilesID != shownTiles {
            clearTiles()
            shownTiles = tilesID
        }
        if let tiles = deck.tiles {
            let duration = tiles.tileDuration
            let first = Int((max(0, start) / duration).rounded(.down))
            let last = Int(((start + span) / duration).rounded(.down))
            var visible = Set<Int>()
            if last >= first {
                for i in first...last {
                    guard let image = tiles.tile(i) else { continue }
                    visible.insert(i)
                    let tileLayer = tileLayers[i] ?? {
                        let l = CALayer()
                        l.contents = image
                        l.contentsGravity = .resize
                        tileContainer.addSublayer(l)
                        tileLayers[i] = l
                        return l
                    }()
                    let x0 = x(Double(i) * duration), x1 = x(Double(i + 1) * duration)
                    tileLayer.frame = CGRect(x: x0, y: 0, width: x1 - x0 + 0.5, height: h)
                }
            }
            for (i, l) in tileLayers where !visible.contains(i) {
                l.removeFromSuperlayer()
                tileLayers[i] = nil
            }
        } else {
            clearTiles()
        }

        // Beat grid
        let beats = deck.analysis.beatgrid?.beats(from: start, to: start + span) ?? []
        let normal = CGMutablePath(), down = CGMutablePath(), ticks = CGMutablePath()
        for beat in beats {
            let bx = x(beat.time)
            let path = beat.isDownbeat ? down : normal
            path.move(to: CGPoint(x: bx, y: 0))
            path.addLine(to: CGPoint(x: bx, y: h))
            if beat.isDownbeat { ticks.addRect(CGRect(x: bx - 3, y: 0, width: 6, height: 3)) }
        }
        beatLines.path = normal
        downbeatLines.path = down
        downbeatTicks.path = ticks

        // Cue point
        let cue = deck.cuePoint
        if cue >= start, cue <= start + span {
            let cx = x(cue)
            let triangle = CGMutablePath()
            triangle.move(to: CGPoint(x: cx - 5, y: h))
            triangle.addLine(to: CGPoint(x: cx + 5, y: h))
            triangle.addLine(to: CGPoint(x: cx, y: h - 7))
            triangle.closeSubpath()
            cueMarker.path = triangle
        } else {
            cueMarker.path = nil
        }

        // Past the end of the track
        if deck.duration < start + span {
            let ex = max(0, x(deck.duration))
            endShade.frame = CGRect(x: ex, y: 0, width: w - ex, height: h)
        } else {
            endShade.frame = .zero
        }
    }

    private func clearTiles() {
        for l in tileLayers.values { l.removeFromSuperlayer() }
        tileLayers.removeAll()
    }
}

/// Player mode: a simple master volume in place of the mixer.
struct PlayerVolume: View {
    @ObservedObject var mixer: MixerState
    @Binding var showVUMeter: Bool

    var body: some View {
        // Player mode: one big HiFi-style knob, as tall as the deck.
        // Monochrome like the Player deck: ticks, rim and pointer in the primary colour.
        HiFiKnob(value: $mixer.masterVolume, defaultValue: 0.9, color: .primary,
                 size: DeckView.playerArtSize - 12, help: "Volume")
            .padding(.horizontal, 4)
            // The full row height, so the button below lines up with the panels' top edge.
            .frame(maxHeight: .infinity)
            // VU meter on / off, in the area's top-left corner.
            .overlay(alignment: .topLeading) {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { showVUMeter.toggle() }
                } label: {
                    Image(systemName: "gauge.with.needle")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(showVUMeter ? Color.primary : Color.secondary)
                        .shadow(color: showVUMeter ? .primary.opacity(0.7) : .clear, radius: 3)
                        .frame(width: 22, height: 22)
                        .neuRaised(cornerRadius: 11, depth: 0.4)
                        .contentShape(Circle())
                }
                .buttonStyle(NeuPressStyle())
                .help(showVUMeter ? "Hide VU meter" : "Show VU meter")
                .offset(x: -6)
            }
    }
}

// MARK: - Mixer

struct MixerView: View {
    /// Height of the EQ columns and of the faders + crossfader stack, so they line up.
    static let contentHeight: CGFloat = 122
    let engine: DeckEngine
    @ObservedObject var mixer: MixerState
    let deckA: Deck
    let deckB: Deck
    @ObservedObject var stripA: ChannelStrip
    @ObservedObject var stripB: ChannelStrip
    @AppStorage("quantize") private var quantize = true

    var body: some View {
        // Kept shorter than a deck, so the deck row is the same height in DJ and Player mode.
        // EQ columns run the full height on the outer sides; the crossfader only spans the
        // channel faders, between them.
        HStack(alignment: .center, spacing: 0) {
            ChannelEQ(deck: deckA, strip: stripA, labelsOnLeading: true)
            Spacer(minLength: 10)
            VStack(spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    HStack(spacing: 3) {
                        VerticalFader(value: $stripA.volume, color: deckA.color, help: "Deck A volume", height: 90)
                        LevelMeterView(meter: deckA.meter)
                    }
                    VStack(spacing: 10) {
                        DeckButton(label: "Q", color: .orange, minWidth: 18, litOpacity: 0.75, isLit: quantize) {
                            engine.quantize.toggle()
                        }
                        .help(quantize
                              ? "Quantize on: cue, play and jumps snap to the beatgrid"
                              : "Quantize off")
                        RotaryKnob(value: $mixer.masterVolume, defaultValue: 0.9, label: "VOL", help: "Master volume")
                    }
                    HStack(spacing: 3) {
                        LevelMeterView(meter: deckB.meter)
                        VerticalFader(value: $stripB.volume, color: deckB.color, help: "Deck B volume", height: 90)
                    }
                }
                Crossfader(value: $mixer.crossfader, left: deckA.color, right: deckB.color)
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: Self.contentHeight)
            Spacer(minLength: 10)
            ChannelEQ(deck: deckB, strip: stripB, labelsOnLeading: false)
        }
        .padding(.horizontal, 12)
        .frame(width: 280)
        .frame(maxHeight: .infinity)  // centered, with equal space above and below
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

/// HI / MID / LOW knobs for one deck, with a small low-kill dot under LOW.
/// Labels sit on the outer side (left for Deck A, right for Deck B).
struct ChannelEQ: View {
    let deck: Deck
    @ObservedObject var strip: ChannelStrip
    let labelsOnLeading: Bool
    static let knobSize: CGFloat = 36

    var body: some View {
        // Spread over the mixer's content height: H level with the top of the faders,
        // L level with the crossfader.
        VStack(spacing: 0) {
            band("H", $strip.eqHigh, "high")
            Spacer(minLength: 4)
            band("M", $strip.eqMid, "mid")
            Spacer(minLength: 4)
            band("L", $strip.eqLow, "low")
        }
        .frame(height: MixerView.contentHeight)
    }

    private func band(_ name: String, _ value: Binding<Float>, _ word: String) -> some View {
        let label = Text(name)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(.secondary)
            .frame(width: 10)
        let help = "Deck \(deck.name) \(word) EQ" + (name == "L" ? " — \(deck.id == 0 ? "V" : "M") kills / restores" : "")
        return HStack(spacing: 4) {
            if labelsOnLeading { label }
            RotaryKnob(value: value, defaultValue: 0.5, color: deck.color, size: Self.knobSize, bipolar: true,
                       help: help)
            if !labelsOnLeading { label }
        }
    }
}

/// Vertical volume fader. Double-click to reset to full.
struct VerticalFader: View {
    @Binding var value: Float
    let color: Color
    let help: String
    var height: CGFloat = 60

    var body: some View {
            GeometryReader { geo in
                // The cap (10 pt tall) travels between 5 pt from the top and 5 pt from the bottom,
                // so it never sticks out of the fader's area.
                let h = geo.size.height
                let travel = max(1, h - 10)
                let y = 5 + travel * CGFloat(1 - value)
                ZStack(alignment: .top) {
                    Capsule().fill(Color.secondary.opacity(0.2)).frame(width: 4)
                        .padding(.vertical, 5)
                    Capsule().fill(color.opacity(0.8)).frame(width: 4, height: max(0, h - 5 - y))
                        .offset(y: y)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color(nsColor: .controlColor))
                        .overlay(Rectangle().fill(color).frame(height: 2))
                        .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                        .frame(width: 22, height: 10)
                        .offset(y: y - 5)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    value = Float(max(0, min(1, 1 - (g.location.y - 5) / travel)))
                })
                .simultaneousGesture(TapGesture(count: 2).onEnded { value = 1 })
            }
            .frame(width: 26, height: height)
            .onScrollWheel { _, dy in value = max(0, min(1, value + Float(dy / 200))) }
            .help(help + " (drag or scroll; double-click: full)")
    }
}

/// Rotary knob (0…1): drag up/down to turn, double-click for the default value.
/// A 270° arc fills with the value, like a mixer's gain knob.
struct RotaryKnob: View {
    @Binding var value: Float
    var defaultValue: Float = 1
    var color: Color = .accentColor
    var size: CGFloat = 34
    /// EQ-style: the arc fills from the center (12 o'clock) toward the value.
    var bipolar = false
    /// Small caption under the knob.
    var label: String? = nil
    let help: String
    @State private var dragStart: Float?

    private var arcStart: CGFloat { bipolar ? min(0.375, 0.75 * CGFloat(value)) : 0 }
    private var arcEnd: CGFloat { bipolar ? max(0.375, 0.75 * CGFloat(value)) : 0.75 * CGFloat(value) }

    /// Points of vertical drag for the full range.
    private let dragRange: CGFloat = 160

    var body: some View {
        VStack(spacing: 3) {
            knob
            if let label {
                Text(label)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var knob: some View {
        ZStack {
            // Arc track and fill: 270°, from 7:30 to 4:30.
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: size < 30 ? 2.5 : 3, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle()
                .trim(from: arcStart, to: arcEnd)
                .stroke(color, style: StrokeStyle(lineWidth: size < 30 ? 2.5 : 3, lineCap: .round))
                .rotationEffect(.degrees(135))
            // Knob body with pointer
            Circle()
                .fill(Color(nsColor: .controlColor))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                .padding(6)
            Capsule()
                .fill(Color.primary.opacity(0.85))
                .frame(width: 2.5, height: size * 0.22)
                .offset(y: -size * 0.17)
                .rotationEffect(.degrees(-135 + 270 * Double(value)))
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let start = dragStart ?? value
                    dragStart = start
                    value = max(0, min(1, start + Float(-drag.translation.height / dragRange)))
                }
                .onEnded { _ in dragStart = nil }
        )
        .simultaneousGesture(TapGesture(count: 2).onEnded { value = defaultValue })
        .onScrollWheel { _, dy in value = max(0, min(1, value + Float(dy / 200))) }
        .help("\(help): \(Int((value * 100).rounded()))% (drag or scroll up/down, double-click to reset)")
    }
}

/// Horizontal crossfader. Double-click to center.
struct Crossfader: View {
    @Binding var value: Double
    let left: Color
    let right: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let x = w * CGFloat((value + 1) / 2)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(colors: [left.opacity(0.6), Color.secondary.opacity(0.2), right.opacity(0.6)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(height: 4)
                Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: 1, height: 10)
                    .offset(x: w / 2)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color(nsColor: .controlColor))
                    .overlay(Rectangle().fill(Color.primary.opacity(0.6)).frame(width: 2))
                    .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                    .frame(width: 12, height: 22)
                    .offset(x: x - 6)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                value = Double(max(-1, min(1, g.location.x / w * 2 - 1)))
            })
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = 0 })
        }
        .frame(height: 24)
        .onScrollWheel { dx, dy in
            // Sideways scroll moves it left/right; plain vertical scroll works too (up = toward B).
            let delta = abs(dx) > abs(dy) ? dx : dy
            value = max(-1, min(1, value + Double(delta / 150)))
        }
        .help("Crossfader (drag or scroll; double-click to center)")
    }
}
