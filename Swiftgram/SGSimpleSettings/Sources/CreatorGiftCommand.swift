import Foundation

public struct CreatorGiftCommand: Equatable {
    public let collectionSlug: String
    public let giftNumber: Int64
    public let caption: String?

    public var telegramSlug: String {
        return "\(self.collectionSlug.replacingOccurrences(of: "-", with: ""))-\(self.giftNumber)"
    }

    public init(collectionSlug: String, giftNumber: Int64, caption: String? = nil) {
        self.collectionSlug = collectionSlug
        self.giftNumber = giftNumber
        self.caption = caption
    }

    public static func parse(_ text: String) -> CreatorGiftCommand? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(maxSplits: 2, whereSeparator: { $0.isWhitespace })
        guard parts.count >= 2, parts[0].lowercased() == "gift" else {
            return nil
        }

        let collection: Substring
        let number: Int64
        let caption: String?
        let slugToken = parts[1]
        if let separator = slugToken.lastIndex(of: "-"),
           let serial = CreatorChatCommand.amount(slugToken[slugToken.index(after: separator)...], maximum: Int64(Int32.max)) {
            collection = slugToken[..<separator]
            number = serial
            caption = parts.count == 3 ? parts[2].trimmingCharacters(in: .whitespacesAndNewlines) : nil
        } else {
            guard parts.count == 3 else {
                return nil
            }
            let tail = parts[2].split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            guard let serial = tail.first.flatMap({ CreatorChatCommand.amount($0, maximum: Int64(Int32.max)) }) else {
                return nil
            }
            collection = slugToken
            number = serial
            caption = tail.count == 2 ? tail[1].trimmingCharacters(in: .whitespacesAndNewlines) : nil
        }

        let slug = collection.lowercased()
        let words = slug.split(separator: "-", omittingEmptySubsequences: false)
        guard !words.isEmpty, words.allSatisfy({ word in
            !word.isEmpty && word.utf8.allSatisfy { (97 ... 122).contains($0) || (48 ... 57).contains($0) }
        }) else {
            return nil
        }
        return CreatorGiftCommand(collectionSlug: slug, giftNumber: number, caption: caption)
    }

    public static func isGiftCommand(_ text: String) -> Bool {
        return parse(text) != nil
    }

    public static func parseCraftTarget(_ text: String) -> CreatorGiftCommand? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let command = self.parse(value) {
            return command
        }
        let link = value.lowercased().hasPrefix("t.me/") ? "https://\(value)" : value
        if let components = URLComponents(string: link), let host = components.host?.lowercased() {
            let path = components.path.split(separator: "/")
            guard ["https", "http"].contains(components.scheme?.lowercased() ?? ""),
                  ["t.me", "telegram.me"].contains(host),
                  path.count == 2, path[0].lowercased() == "nft" else { return nil }
            return self.parse("gift \(path[1])")
        }
        return self.parse("gift \(value)")
    }
}

public enum CreatorChatCommand: Equatable {
    case collectible(CreatorGiftCommand)
    case stars(Int64)
    case bear(caption: String?)

    public static let maximumStars: Int64 = 1_000_000_000

    fileprivate static func amount(_ text: Substring, maximum: Int64) -> Int64? {
        guard text.utf8.allSatisfy({ (48 ... 57).contains($0) }),
              let value = Int64(text), (1 ... maximum).contains(value) else {
            return nil
        }
        return value
    }

    public static func parse(_ text: String) -> CreatorChatCommand? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(maxSplits: 2, whereSeparator: { $0.isWhitespace })
        guard parts.count >= 2, parts[0].lowercased() == "gift" else {
            return nil
        }
        switch parts[1].lowercased() {
        case "stars":
            return parts.count == 3 ? amount(Substring(parts[2].trimmingCharacters(in: .whitespacesAndNewlines)), maximum: maximumStars).map(CreatorChatCommand.stars) : nil
        case "bear":
            let caption = parts.count == 3 ? parts[2].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            return .bear(caption: caption.isEmpty ? nil : caption)
        default:
            return CreatorGiftCommand.parse(text).map(CreatorChatCommand.collectible)
        }
    }
}

#if DEBUG
extension CreatorGiftCommand {
    public static func runTests() {
        assert(parse("gift plushpepe 1337")?.telegramSlug == "plushpepe-1337")
        assert(parse("gift low-rider-777")?.telegramSlug == "lowrider-777")
        assert(parse("  GIFT   Plush-Pepe  999  \u{43F}\u{440}\u{438}\u{432}\u{435}\u{442}  🌟   ")?.caption == "\u{43F}\u{440}\u{438}\u{432}\u{435}\u{442}  🌟")
        assert(parse("gift low-rider-777  hello\nworld")?.caption == "hello\nworld")
        assert(parse("gift") == nil)
        assert(parse("gift plush--pepe 1337") == nil)
        assert(parse("gift plushpepe 0") == nil)
        assert(parse("gift plushpepe -1") == nil)
        assert(parse("gift plushpepe 2147483648") == nil)
        assert(CreatorChatCommand.parse("gift stars   100") == .stars(100))
        assert(CreatorChatCommand.parse("gift stars 0") == nil)
        assert(CreatorChatCommand.parse("gift stars 100 extra") == nil)
        assert(CreatorChatCommand.parse(" gift BEAR ") == .bear(caption: nil))
        assert(CreatorChatCommand.parse("gift bear   Для тебя 🎁\nС праздником!") == .bear(caption: "Для тебя 🎁\nС праздником!"))
        assert(CreatorChatCommand.parse("gift bear 777") == .bear(caption: "777"))
        assert(parseCraftTarget("https://t.me/nft/LowRider-777")?.telegramSlug == "lowrider-777")
        assert(parseCraftTarget(" gift plush-pepe 1337 ")?.telegramSlug == "plushpepe-1337")
        assert(parseCraftTarget("t.me/nft/PlushPepe-1337")?.giftNumber == 1337)
        assert(parseCraftTarget("AstralShard-999")?.giftNumber == 999)
        assert(parseCraftTarget("https://example.com/nft/LowRider-777") == nil)
    }
}
#endif
