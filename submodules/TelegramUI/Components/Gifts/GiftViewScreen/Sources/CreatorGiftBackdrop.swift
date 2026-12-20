import Foundation
import AccountContext
import GZip
import LottieBinding
import SwiftSignalKit
import TelegramCore

enum CreatorGiftBackdrop {
    typealias Color = SIMD3<Double>

    static func modelColor(context: AccountContext, gift: StarGift.UniqueGift) -> Signal<Color?, NoError> {
        let file = gift.attributes.compactMap { attribute -> TelegramMediaFile? in
            if case let .model(_, file, _, _) = attribute { return file }
            return nil
        }.first
        guard let file, file.isAnimatedSticker else { return .single(nil) }

        let resource = Signal<String, NoError> { subscriber in
            let disposables = DisposableSet()
            disposables.add(freeMediaFileResourceInteractiveFetched(
                account: context.account, userLocation: .other, fileReference: .standalone(media: file), resource: file.resource
            ).start())
            disposables.add((context.account.postbox.mediaBox.resourceData(file.resource)
            |> filter { $0.complete }
            |> take(1)).start(next: { data in
                subscriber.putNext(data.path)
                subscriber.putCompletion()
            }))
            return disposables
        }
        let queue = Queue.concurrentDefaultQueue()
        return resource
        |> deliverOn(queue)
        |> map { path -> Color? in
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe),
                  let json = TGGUnzipData(data, 5 * 1024 * 1024),
                  let animation = makeLottieInstance(data: json, fitzModifier: .none, colorReplacements: nil),
                  animation.frameCount > 0 else { return nil }

            let side: Int32 = 48
            let last = animation.frameCount - 1
            var buckets = [Double](repeating: 0, count: 4096)
            var pixels = [UInt8](repeating: 0, count: Int(side * side * 4))
            for frame in Set([last / 4, last / 2, last - last / 4]).sorted() {
                for index in pixels.indices { pixels[index] = 0 }
                pixels.withUnsafeMutableBufferPointer { buffer in
                    guard let bytes = buffer.baseAddress else { return }
                    animation.renderFrame(with: frame, into: bytes, width: side, height: side, bytesPerRow: side * 4)
                }
                for index in stride(from: 0, to: pixels.count, by: 4) {
                    let alpha = Int(pixels[index + 3])
                    guard alpha >= 224 else { continue }
                    let red = min(255, Int(pixels[index + 2]) * 255 / alpha)
                    let green = min(255, Int(pixels[index + 1]) * 255 / alpha)
                    let blue = min(255, Int(pixels[index]) * 255 / alpha)
                    let chroma = max(red, green, blue) - min(red, green, blue)
                    let bucket = (red / 16) * 256 + (green / 16) * 16 + blue / 16
                    buckets[bucket] += 1 + Double(chroma) / 96.0
                }
            }

            guard let index = buckets.indices.max(by: { buckets[$0] < buckets[$1] }), buckets[index] > 0 else { return nil }
            return Color(Double(index / 256 * 16 + 8), Double((index / 16 % 16) * 16 + 8), Double((index % 16) * 16 + 8)) / 255.0
        }
        |> timeout(6.0, queue: queue, alternate: .single(nil))
    }

    static func closest(to color: Color, in attributes: [StarGift.UniqueGift.Attribute]) -> StarGift.UniqueGift.Attribute? {
        return attributes.compactMap { attribute -> (StarGift.UniqueGift.Attribute, Double)? in
            guard case let .backdrop(_, _, inner, outer, _, _, _) = attribute else { return nil }
            let distance = 0.8 * self.distance(color, self.rgb(inner)) + 0.2 * self.distance(color, self.rgb(outer))
            return (attribute, distance)
        }.min(by: { $0.1 < $1.1 })?.0
    }

    private static func rgb(_ value: Int32) -> Color {
        return Color(Double((value >> 16) & 255), Double((value >> 8) & 255), Double(value & 255)) / 255.0
    }

    private static func distance(_ lhs: Color, _ rhs: Color) -> Double {
        func tone(_ color: Color) -> (hue: Color, chroma: Double, brightness: Double) {
            let low = min(color.x, color.y, color.z)
            let high = max(color.x, color.y, color.z)
            let chroma = high - low
            return ((color - Color(repeating: low)) / max(chroma, 0.16), chroma, high)
        }
        let a = tone(lhs)
        let b = tone(rhs)
        let difference = a.hue - b.hue
        let hue = difference.x * difference.x + difference.y * difference.y + difference.z * difference.z
        return hue * min(1.0, a.chroma * 3.0) + abs(a.chroma - b.chroma) + 0.55 * abs(a.brightness - b.brightness)
    }
}
