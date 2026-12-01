import Foundation
import Testing
@testable import InnerPlayer

@Suite("VU meter")
@MainActor
struct VUMeterTests {
    @Test func scaleFollowsVoltageLikeARealVUMeter() {
        #expect(VUMeter.deflection(vu: -.infinity) == 0)                  // rests at 0 %
        #expect(abs(VUMeter.deflection(vu: -20) - 0.0708) < 0.001)        // −20 just right of the start
        #expect(abs(VUMeter.deflection(vu: 0) - 0.708) < 0.001)           // 0 VU = 100 %
        #expect(abs(VUMeter.deflection(vu: 3) - 1) < 1e-6)
        #expect(VUMeter.deflection(vu: 12) <= 1.04)                       // pins just past +3
        #expect(abs(VUMeter.deflection(percent: 100) - VUMeter.deflection(vu: 0)) < 1e-6)
        #expect(VUMeter.deflection(percent: 0) == 0)
        let marks: [Float] = [-20, -10, -7, -5, -3, -2, -1, 0, 1, 2, 3]
        #expect(zip(marks, marks.dropFirst()).allSatisfy { VUMeter.deflection(vu: $0) < VUMeter.deflection(vu: $1) })
    }

    @Test func referenceLevelReadsZeroVU() {
        let rms = powf(10, VUMeter.referenceDBFS / 20)
        #expect(abs(VUMeter.vu(rms: rms)) < 1e-4)
        #expect(VUMeter.vu(rms: 0) == -.infinity)
    }

    /// Feeds `seconds` of steady RMS the way the tap does (100 ms deliveries of ~11.6 ms slices) while
    /// the UI ticks at 30 Hz.
    private func run(_ meter: VUMeter, rms: Float?, seconds: Double) {
        let dt = 1.0 / 30, slice = 512.0 / 44100
        var t = 0.0, delivered = 0.0
        while t < seconds {
            if let rms, t >= delivered {
                meter.queue.push([Float](repeating: rms, count: Int(0.1 / slice)), sliceSeconds: slice)
                delivered += 0.1
            }
            meter.update(dt: dt)
            t += dt
        }
    }

    @Test func needleRisesLikeAVUMeterAndFallsBackWhenAudioStops() {
        let meter = VUMeter()
        meter.isShown = true
        let rms = powf(10, VUMeter.referenceDBFS / 20)   // steady 0 VU
        let target = VUMeter.deflection(vu: 0)
        // ~300 ms after the first slices play (one delivery of buffering first): nearly there.
        run(meter, rms: rms, seconds: 0.1 + 0.3)
        #expect(meter.needle > 0.95 * target)
        // Settles on the reading.
        run(meter, rms: rms, seconds: 1)
        #expect(abs(meter.needle - target) < 0.01)
        // Audio stops: back to rest within a second.
        run(meter, rms: nil, seconds: 1)
        #expect(meter.needle == 0)
    }

    @Test func needleFollowsBeatsWithinADelivery() {
        // One 100 ms delivery: loud first half, quiet second half. Played back in real time, the needle
        // first rises, then falls, instead of showing one average.
        let meter = VUMeter()
        meter.isShown = true
        let slice = 512.0 / 44100
        let half = Int(0.05 / slice)
        let loud = powf(10, VUMeter.referenceDBFS / 20), quiet = loud / 20
        meter.queue.push([Float](repeating: loud, count: half) + [Float](repeating: quiet, count: half),
                         sliceSeconds: slice)
        var readings: [Float] = []
        for _ in 0..<6 {
            meter.update(dt: 1.0 / 60)
            readings.append(meter.needle)
        }
        let peak = readings.max()!
        #expect(peak > 0)
        #expect(readings.last! < peak)
    }

    @Test func queueStaysWithinHalfASecondOfLiveAudio() {
        let queue = RMSQueue()
        queue.push([Float](repeating: 0.1, count: 200), sliceSeconds: 0.01)   // 2 s backlog
        #expect(queue.bufferedSeconds <= 0.4 + 1e-9)
    }

    @Test func hiddenMeterDoesNotMove() {
        let meter = VUMeter()   // not on screen
        meter.queue.push([Float](repeating: 0.3, count: 20), sliceSeconds: 512.0 / 44100)
        for _ in 0..<30 { meter.update(dt: 1.0 / 30) }
        #expect(meter.needle == 0)
    }
}
