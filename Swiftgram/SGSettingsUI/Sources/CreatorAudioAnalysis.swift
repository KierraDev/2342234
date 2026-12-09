import AVFoundation
import Foundation
import Speech

struct CreatorAudioWord {
    let text: String
    let start: Double
    let end: Double
}

struct CreatorAudioLine {
    var time: Double
    var text: String
    var gift: String = ""
}

enum CreatorAudioAnalysis {
    static func lines(words: [CreatorAudioWord], beats: [Double], pause: Double, snap: Bool) -> [CreatorAudioLine] {
        var result: [CreatorAudioLine] = []
        var phrase: [CreatorAudioWord] = []
        func appendPhrase() {
            guard let first = phrase.first else { return }
            let beat = snap ? beats.min(by: { abs($0 - first.start) < abs($1 - first.start) }) : nil
            let time = beat.flatMap { abs($0 - first.start) <= 0.22 ? $0 : nil } ?? first.start
            result.append(.init(time: time, text: phrase.map(\.text).joined(separator: " ")))
            phrase.removeAll(keepingCapacity: true)
        }
        for word in words {
            if let last = phrase.last, word.start - last.end >= pause || phrase.count >= 8 ||
                last.text.last.map({ ".!?…".contains($0) }) == true {
                appendPhrase()
            }
            phrase.append(word)
        }
        appendPhrase()
        return result
    }

    static func beats(audio url: URL) throws -> [Double] {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let sampleRate = file.processingFormat.sampleRate
        let step = AVAudioFrameCount(max(1, sampleRate * 0.015))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: step) else { return [] }
        let channels = Int(file.processingFormat.channelCount)
        var transient: [Double] = []
        var previousEnergy = 0.0
        var low = Array(repeating: 0.0, count: channels)
        let alpha = 1.0 - exp(-2.0 * Double.pi * 150.0 / sampleRate)
        while file.framePosition < file.length {
            try file.read(into: buffer, frameCount: step)
            let count = Int(buffer.frameLength)
            guard count > 0, let samples = buffer.floatChannelData, channels > 0 else { break }
            var energy = 0.0
            for channel in 0 ..< channels {
                for frame in 0 ..< count {
                    let value = Double(samples[channel][frame])
                    low[channel] += (value - low[channel]) * alpha
                    energy += low[channel] * low[channel] + 0.15 * value * value
                }
            }
            let volume = sqrt(energy / Double(count * channels))
            transient.append(max(0, volume - previousEnergy))
            previousEnergy = volume
        }
        guard transient.count > 16 else { return [] }
        var result: [Double] = []
        let interval = Double(step) / sampleRate
        for index in 6 ..< (transient.count - 2) {
            let history = transient[max(0, index - 20) ..< index]
            let baseline = history.reduce(0, +) / Double(history.count)
            let time = Double(index) * interval
            if transient[index] > max(0.0015, baseline * 1.7),
               transient[index] >= transient[index - 1], transient[index] > transient[index + 1],
               result.last.map({ time - $0 >= 0.20 }) ?? true {
                result.append(time)
            }
        }
        return result
    }
}
