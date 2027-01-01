import Foundation

/// Builds small in-memory WAV clips so the app has no bundled audio assets.
enum SoundFactory {
    private static let sampleRate = 44_100

    static func silentWAV(seconds: Double = 1.0) -> Data {
        let count = max(1, Int(Double(sampleRate) * seconds))
        // Digital silence can be treated as "not playing" by Bluetooth /
        // Now Playing handling, which would suspend the armed loop. A tiny
        // deterministic dither (about -50 dBFS, then played at volume 0.02)
        // keeps real audio flowing and is inaudible in practice.
        var samples = [Int16](repeating: 0, count: count)
        var state: UInt32 = 0x1234_5678
        for i in 0..<count {
            state = 1_664_525 &* state &+ 1_013_904_223
            samples[i] = Int16(Int32((state >> 24) & 0xFF) - 132) // roughly -132..123
        }
        return wav(from: samples)
    }

    /// Two-tone 1.6 s siren loop that stays loud through the speaker.
    static func alarmWAV() -> Data {
        let duration = 1.6
        let count = Int(Double(sampleRate) * duration)
        var samples = [Int16](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / Double(sampleRate)
            let cycle = t.truncatingRemainder(dividingBy: 0.8)
            let burst = cycle.truncatingRemainder(dividingBy: 0.4)
            let frequency: Double = cycle < 0.4 ? 880.0 : 1320.0
            let attack = min(1.0, burst / 0.008)
            let release = min(1.0, (0.4 - burst) / 0.02)
            let envelope = max(0.0, attack * release)
            let wave = sin(2 * Double.pi * frequency * t)
            let value = max(-1.0, min(1.0, wave * envelope * 0.92))
            samples[i] = Int16(value * Double(Int16.max))
        }
        return wav(from: samples)
    }

    /// Short sonar tick used by the hot/cold mode.
    static func tickWAV() -> Data {
        let duration = 0.09
        let count = Int(Double(sampleRate) * duration)
        var samples = [Int16](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / Double(sampleRate)
            let envelope = exp(-t * 42.0)
            let wave = sin(2 * Double.pi * 1500 * t) + 0.35 * sin(2 * Double.pi * 3000 * t)
            let value = max(-1.0, min(1.0, wave * envelope * 0.7))
            samples[i] = Int16(value * Double(Int16.max))
        }
        return wav(from: samples)
    }

    private static func wav(from samples: [Int16]) -> Data {
        let dataSize = UInt32(samples.count * 2)
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        data.appendLE(36 + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        data.appendLE(UInt32(16))
        data.appendLE(UInt16(1))            // PCM
        data.appendLE(UInt16(1))            // mono
        data.appendLE(UInt32(sampleRate))
        data.appendLE(UInt32(sampleRate * 2))
        data.appendLE(UInt16(2))
        data.appendLE(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        data.appendLE(dataSize)
        var pcm = Data(capacity: samples.count * 2)
        for sample in samples {
            var le = sample.littleEndian
            withUnsafeBytes(of: &le) { pcm.append(contentsOf: $0) }
        }
        data.append(pcm)
        return data
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
