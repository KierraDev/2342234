import Foundation

public struct CreatorGiftOutcomeRule: Codable, Equatable {
    public enum Operation: String, Codable {
        case upgrade, craft
    }

    public enum Model: Codable, Hashable {
        case original
        case bundled(String)
        case official(Int64)
        case custom(Int64)
    }

    public struct Option: Codable, Equatable {
        public let model: Model
        public let weight: Int

        public init(model: Model, weight: Int) {
            self.model = model
            self.weight = weight
        }
    }

    public static let weightLimit = 10_000
    public var price: Int64 = 0
    public var options: [Option] = []
    public var palette: CreatorCustomGiftLibrary.Palette?
    public var pattern: CreatorCustomGiftLibrary.Pattern?

    public init() {}

    public var isValid: Bool {
        return (0 ... CreatorChatCommand.maximumStars).contains(self.price)
            && !self.options.isEmpty
            && Set(self.options.map(\.model)).count == self.options.count
            && self.options.allSatisfy { (1 ... Self.weightLimit).contains($0.weight) }
    }

    public var totalWeight: Int { self.options.reduce(0) { $0 + $1.weight } }

    public func model(at ticket: Int) -> Model? {
        guard ticket >= 0 else { return nil }
        var remaining = ticket
        for option in self.options {
            if remaining < option.weight { return option.model }
            remaining -= option.weight
        }
        return nil
    }
}
