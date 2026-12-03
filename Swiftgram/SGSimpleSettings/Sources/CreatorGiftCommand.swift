import Foundation

/// A locally interpreted command for staging collectible gift display.
/// Supports formats: "gift plushpepe 1337" or "gift plushpepe-1337"
public struct CreatorGiftCommand: Equatable {
    /// Collection identifier (e.g., "plushpepe")
    public let collectionSlug: String

    /// Gift number within the collection
    public let giftNumber: Int64

    public var telegramSlug: String {
        return "\(self.collectionSlug.replacingOccurrences(of: "-", with: ""))-\(self.giftNumber)"
    }

    public init(collectionSlug: String, giftNumber: Int64) {
        self.collectionSlug = collectionSlug
        self.giftNumber = giftNumber
    }

    /// Parse a text message for a gift command
    /// - Parameter text: The message text to parse
    /// - Returns: Parsed command if valid, nil otherwise
    public static func parse(_ text: String) -> CreatorGiftCommand? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(whereSeparator: { $0.isWhitespace })

        // Must start with "gift" keyword
        guard (parts.count == 2 || parts.count == 3), parts[0].lowercased() == "gift" else {
            return nil
        }

        let collection: Substring
        let serial: Substring
        if parts.count == 2 {
            guard let separator = parts[1].lastIndex(of: "-") else {
                return nil
            }
            collection = parts[1][..<separator]
            serial = parts[1][parts[1].index(after: separator)...]
        } else {
            collection = parts[1]
            serial = parts[2]
        }

        let slug = collection.lowercased()
        let words = slug.split(separator: "-", omittingEmptySubsequences: false)
        guard !words.isEmpty, words.allSatisfy({ word in
            !word.isEmpty && word.utf8.allSatisfy { (97 ... 122).contains($0) || (48 ... 57).contains($0) }
        }) else {
            return nil
        }

        guard serial.utf8.allSatisfy({ (48 ... 57).contains($0) }),
              let number = Int64(serial), (1 ... Int64(Int32.max)).contains(number) else {
            return nil
        }

        return CreatorGiftCommand(collectionSlug: slug, giftNumber: number)
    }

    /// Check if a message text contains a gift command
    public static func isGiftCommand(_ text: String) -> Bool {
        return parse(text) != nil
    }
}

#if DEBUG
// Unit tests
extension CreatorGiftCommand {
    public static func runTests() {
        // Valid formats
        assert(parse("gift plushpepe 1337") == CreatorGiftCommand(collectionSlug: "plushpepe", giftNumber: 1337))
        assert(parse("gift plushpepe-1337") == CreatorGiftCommand(collectionSlug: "plushpepe", giftNumber: 1337))
        assert(parse("GIFT PLUSHPEPE 1337") == CreatorGiftCommand(collectionSlug: "plushpepe", giftNumber: 1337))
        assert(parse("  gift   plushpepe   1337  ") == CreatorGiftCommand(collectionSlug: "plushpepe", giftNumber: 1337))
        assert(parse("gift low-rider 777")?.telegramSlug == "lowrider-777")
        assert(parse("gift low-rider-777")?.telegramSlug == "lowrider-777")

        // Invalid formats
        assert(parse("gift") == nil)
        assert(parse("gift plushpepe") == nil)
        assert(parse("send gift plushpepe 1337") == nil)
        assert(parse("gift plush--pepe 1337") == nil)
        assert(parse("gift low-rider 777 extra") == nil)
        assert(parse("gift plushpepe 0") == nil)  // zero not allowed
        assert(parse("gift plushpepe -1") == nil)  // negative not allowed
        assert(parse("gift plushpepe abc") == nil)  // non-numeric
        assert(parse("gift 1337 plushpepe") == nil)  // reversed order

        print("✅ CreatorGiftCommand tests passed")
    }
}
#endif
