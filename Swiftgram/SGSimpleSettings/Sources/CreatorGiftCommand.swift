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
        guard parts.count >= 2, ["gift", "/gift"].contains(parts[0].lowercased()) else {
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

    fileprivate static func parseBareCollectible(_ text: String) -> CreatorGiftCommand? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let token = value.split(maxSplits: 1, whereSeparator: \.isWhitespace).first,
              let separator = token.lastIndex(of: "-"),
              token[..<separator].utf8.contains(where: { (65 ... 90).contains($0) || (97 ... 122).contains($0) }),
              CreatorChatCommand.amount(token[token.index(after: separator)...], maximum: Int64(Int32.max)) != nil else {
            return nil
        }
        return Self.parse("gift \(value)")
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
    case regular(query: String, caption: String?)
    case custom(alias: String, caption: String?)

    public static let maximumStars: Int64 = 1_000_000_000

    public static let classicBearId: Int64 = 5170233102089322756

    public static let archivedGifts: [Int64: (alias: String, title: String)] = [
        classicBearId: ("classicbear", "Teddy Bear"),
        5868290979907241513: ("angelbear", "Angel Teddy Bear"),
        5884084605446784134: ("santabear", "Santa Teddy Bear"),
        5992502615223568003: ("halloweenbear", "Halloween Teddy Bear"),
        5974210632977745012: ("footballbear", "Football Teddy Bear"),
        6026193266406327981: ("hammerbear", "Hammer Teddy Bear"),
        5969796561943660080: ("easterbear", "Easter Teddy Bear"),
        5935895822435615975: ("aprilfoolsbear", "April Fools' Teddy Bear"),
        5893356958802511476: ("potbear", "Pot of Gold Teddy Bear"),
        5866352046986232958: ("march8bear", "March 8 Teddy Bear"),
        5800655655995968830: ("valentinebear", "Valentine Teddy Bear"),
        5801108895304779062: ("valentineheart", "Valentine Heart"),
        5922558454332916696: ("tree", "Christmas Tree")
    ]

    public static let regularGiftAliases: [String: Int64] = [
        "heart": 5170145012310081615, "loveheart": 5170145012310081615,
        "bear": classicBearId, "teddybear": classicBearId,
        "holidaybear": 5868290979907241513,
        "box": 5170250947678437525, "giftbox": 5170250947678437525,
        "rose": 5168103777563050263, "redrose": 5168103777563050263,
        "cake": 5170144170496491616, "birthdaycake": 5170144170496491616,
        "bouquet": 5170314324215857265, "bouquetofflowers": 5170314324215857265,
        "rocket": 5170564780938756245,
        "champagne": 6028601630662853006, "champagnebottle": 6028601630662853006,
        "trophy": 5168043875654172773,
        "ring": 5170690322832818290, "diamondring": 5170690322832818290,
        "diamond": 5170521118301225164, "gem": 5170521118301225164
    ].merging(Dictionary(uniqueKeysWithValues: CreatorChatCommand.archivedGifts.map { ($0.value.alias, $0.key) })) { current, _ in current }

    public static func regularGiftName(_ value: String) -> String {
        return String(value.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    public static func regularGiftId(_ query: String) -> Int64? {
        let name = Self.regularGiftName(query)
        if let id = Int64(query) ?? Self.regularGiftAliases[name] {
            return id
        }
        for prefix in ["bear", "gift"] where name.hasPrefix(prefix) {
            if let id = Self.amount(name.dropFirst(prefix.count), maximum: Int64.max), id > Int64(Int32.max) {
                return id
            }
        }
        return nil
    }

    public static func catalogGiftMatches(_ query: String, id: Int64, title: String?, auctionSlug: String?) -> Bool {
        if let requestedId = Self.regularGiftId(query) {
            return requestedId == id
        }
        let name = Self.regularGiftName(query)
        return !name.isEmpty && [title, auctionSlug].compactMap { $0 }.contains { Self.regularGiftName($0) == name }
    }

    public static func isCatalogBear(title: String?, stickerText: String?) -> Bool {
        if stickerText?.contains("\u{1F9F8}") == true { return true }
        return title?.lowercased().split(whereSeparator: { !$0.isLetter }).contains("bear") == true
    }

    public static func customAlias(_ value: String) -> String? {
        let alias = value.lowercased()
        guard alias.utf8.count <= 32, let first = alias.utf8.first, (97 ... 122).contains(first),
              alias.utf8.allSatisfy({ (97 ... 122).contains($0) || (48 ... 57).contains($0) || $0 == 45 || $0 == 95 }) else {
            return nil
        }
        return alias
    }

    public static func customAliasFromInput(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let alias = Self.customAlias(value) { return alias }
        if case let .custom(alias, nil)? = Self.parse(value, allowBareCollectible: false) { return alias }
        if case let .regular(query, nil)? = Self.parse(value, allowBareCollectible: false) {
            return Self.customAlias(query)
        }
        return nil
    }

    public var isRecognizedPreview: Bool {
        switch self {
        case let .regular(query, _):
            return Self.regularGiftId(query).flatMap { Self.archivedGifts[$0] } != nil || Self.regularGiftAliases[Self.regularGiftName(query)] != nil
        case .collectible, .stars, .bear:
            return true
        case .custom:
            return false
        }
    }

    fileprivate static func amount(_ text: Substring, maximum: Int64) -> Int64? {
        guard text.utf8.allSatisfy({ (48 ... 57).contains($0) }),
              let value = Int64(text), (1 ... maximum).contains(value) else {
            return nil
        }
        return value
    }

    public static func parse(_ text: String, allowBareCollectible: Bool = true) -> CreatorChatCommand? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(maxSplits: 2, whereSeparator: { $0.isWhitespace })
        guard parts.count >= 2, ["gift", "/gift"].contains(parts[0].lowercased()) else {
            return allowBareCollectible ? CreatorGiftCommand.parseBareCollectible(text).map(Self.collectible) : nil
        }
        switch parts[1].lowercased() {
        case "stars":
            return parts.count == 3 ? amount(Substring(parts[2].trimmingCharacters(in: .whitespacesAndNewlines)), maximum: maximumStars).map(CreatorChatCommand.stars) : nil
        case "bear":
            let caption = parts.count == 3 ? parts[2].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            return .bear(caption: caption.isEmpty ? nil : caption)
        case "regular":
            guard parts.count == 3 else { return nil }
            let tail = parts[2].split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            guard let query = tail.first else { return nil }
            return .regular(query: String(query), caption: tail.count == 2 ? String(tail[1]) : nil)
        case "custom":
            guard parts.count == 3 else { return nil }
            let tail = parts[2].split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard let token = tail.first, let alias = Self.customAlias(String(token)) else { return nil }
            return .custom(alias: alias, caption: tail.count == 2 ? String(tail[1]) : nil)
        default:
            let query = String(parts[1])
            if Self.regularGiftId(query) == nil,
               let command = CreatorGiftCommand.parse(text) {
                return .collectible(command)
            }
            let caption = parts.count == 3 ? String(parts[2]) : nil
            return .regular(query: query, caption: caption)
        }
    }
}

#if DEBUG
extension CreatorGiftCommand {
    public static func runTests() {
        assert(parse("gift plushpepe 1337")?.telegramSlug == "plushpepe-1337")
        assert(CreatorChatCommand.parse("/gift PlushPepe-1337 hello") == .collectible(CreatorGiftCommand(collectionSlug: "plushpepe", giftNumber: 1337, caption: "hello")))
        let moneyPot = CreatorGiftCommand(collectionSlug: "moneypot", giftNumber: 12045, caption: "привет 🎁\nкак дела?")
        assert(CreatorChatCommand.parse("MoneyPot-12045 привет 🎁\nкак дела?") == .collectible(moneyPot))
        assert(CreatorChatCommand.parse("gift moneypot 12045 привет 🎁\nкак дела?") == .collectible(moneyPot))
        assert(CreatorChatCommand.parse("moneypot-12045") == .collectible(CreatorGiftCommand(collectionSlug: "moneypot", giftNumber: 12045)))
        assert(CreatorChatCommand.parse("moneypot-12045 привет", allowBareCollectible: false) == nil)
        assert(CreatorChatCommand.parse("2026-12-20 привет") == nil)
        assert(CreatorChatCommand.parse("moneypot 12045 привет") == nil)
        assert(CreatorChatCommand.parse("/gift easterbear hello") == .regular(query: "easterbear", caption: "hello"))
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
        assert(CreatorChatCommand.parse("gift ring hello 💍") == .regular(query: "ring", caption: "hello 💍"))
        assert(CreatorChatCommand.parse("gift heart 100") == .regular(query: "heart", caption: "100"))
        assert(CreatorChatCommand.parse("gift regular 5170521118301225164 123") == .regular(query: "5170521118301225164", caption: "123"))
        assert(CreatorChatCommand.parse("gift regular") == nil)
        assert(CreatorChatCommand.parse("/gift custom Winter-Bear Для тебя 🎁") == .custom(alias: "winter-bear", caption: "Для тебя 🎁"))
        assert(CreatorChatCommand.parse("gift custom winter_bear") == .custom(alias: "winter_bear", caption: nil))
        assert(CreatorChatCommand.parse("gift custom ../bear") == nil)
        assert(CreatorChatCommand.parse("gift custom") == nil)
        assert(CreatorChatCommand.customAliasFromInput(" /gift custom Winter-Bear ") == "winter-bear")
        assert(CreatorChatCommand.customAliasFromInput("gift winter-bear") == "winter-bear")
        assert(CreatorChatCommand.customAliasFromInput("gift sneakers") == "sneakers")
        assert(CreatorChatCommand.parse("gift sneakers") == .regular(query: "sneakers", caption: nil))
        assert(CreatorChatCommand.customAliasFromInput("gift custom winter-bear caption") == nil)
        assert(CreatorChatCommand.parse("gift bear5868290979907241513 2026") == .regular(query: "bear5868290979907241513", caption: "2026"))
        assert(CreatorChatCommand.catalogGiftMatches("bear-5868290979907241513", id: 5868290979907241513, title: nil, auctionSlug: nil))
        assert(CreatorChatCommand.catalogGiftMatches("snow-day-bear", id: 123, title: "Snow Day Bear", auctionSlug: nil))
        assert(!CreatorChatCommand.catalogGiftMatches("bear", id: 5868290979907241513, title: "Teddy Bear", auctionSlug: nil))
        assert(CreatorChatCommand.isCatalogBear(title: nil, stickerText: "\u{1F9F8}"))
        assert(CreatorChatCommand.regularGiftId("angel-bear") == 5868290979907241513)
        assert(CreatorChatCommand.regularGiftId("holidaybear") == 5868290979907241513)
        assert(CreatorChatCommand.regularGiftId("santa-bear") == 5884084605446784134)
        for (id, gift) in CreatorChatCommand.archivedGifts {
            assert(CreatorChatCommand.parse("gift \(gift.alias) caption") == .regular(query: gift.alias, caption: "caption"))
            assert(CreatorChatCommand.parse("gift regular \(id)")?.isRecognizedPreview == true)
        }
        assert(parseCraftTarget("https://t.me/nft/LowRider-777")?.telegramSlug == "lowrider-777")
        assert(parseCraftTarget(" gift plush-pepe 1337 ")?.telegramSlug == "plushpepe-1337")
        assert(parseCraftTarget("t.me/nft/PlushPepe-1337")?.giftNumber == 1337)
        assert(parseCraftTarget("AstralShard-999")?.giftNumber == 999)
        assert(parseCraftTarget("https://example.com/nft/LowRider-777") == nil)
    }
}
#endif
