import Foundation

/// A locally interpreted command for staging collectible gift display.
/// Supports formats: "gift plushpepe 1337" or "gift plushpepe-1337"
public struct CreatorGiftCommand: Equatable {
    /// Collection identifier (e.g., "plushpepe")
    public let collectionSlug: String

    /// Gift number within the collection
    public let giftNumber: Int64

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

        let fields: [Substring]
        if parts.count == 2 {
            // Format: "gift plushpepe-1337"
            fields = parts[1].split(separator: "-", omittingEmptySubsequences: false)
        } else {
            // Format: "gift plushpepe 1337"
            fields = [parts[1], parts[2]]
        }

        guard fields.count == 2 else {
            return nil
        }

        let slug = String(fields[0]).lowercased()

        // Validate slug: non-empty, alphanumeric only
        guard !slug.isEmpty,
              slug.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) else {
            return nil
        }

        // Validate number: must be positive integer
        guard let number = Int64(fields[1]), number > 0 else {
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

        // Invalid formats
        assert(parse("gift") == nil)
        assert(parse("gift plushpepe") == nil)
        assert(parse("send gift plushpepe 1337") == nil)
        assert(parse("gift plush-pepe 1337") == nil)  // hyphen in slug not allowed in space-separated format
        assert(parse("gift plushpepe 0") == nil)  // zero not allowed
        assert(parse("gift plushpepe -1") == nil)  // negative not allowed
        assert(parse("gift plushpepe abc") == nil)  // non-numeric
        assert(parse("gift 1337 plushpepe") == nil)  // reversed order

        print("✅ CreatorGiftCommand tests passed")
    }
}
#endif
