import AccountContext
import Foundation
import TelegramCore

enum CreatorHeartCatalog {
    private static let availability = StarGift.UniqueGift.Availability(issued: 820, total: 500_000)

    private struct Finish {
        let pattern: String
        let backdrop: String
        let id: Int32
        let inner, outer, ink, text: Int32
    }

    // The numbers are Telegram backdrop IDs. Keep the same symbol file for models sharing a finish.
    private static let black = Finish(pattern: "Broken Heart", backdrop: "Black", id: 0, inner: 0x363738, outer: 0x0E0F0F, ink: 0x6C6868, text: 0x8C8F91)
    private static let marine = Finish(pattern: "Peaked Cap", backdrop: "Marine Blue", id: 60, inner: 0x4E689C, outer: 0x3B4B7A, ink: 0x010821, text: 0xBBCBF2)
    private static let pistachio = Finish(pattern: "Vinyl Record", backdrop: "Pistachio", id: 36, inner: 0x97B07C, outer: 0x5C814C, ink: 0x28471B, text: 0xD9F2C9)
    private static let indigo = Finish(pattern: "High Heels", backdrop: "Indigo Dye", id: 47, inner: 0x537991, outer: 0x416479, ink: 0x031B29, text: 0xC2DCEE)
    private static let hunter = Finish(pattern: "Cupcake", backdrop: "Hunter Green", id: 35, inner: 0x8FAE78, outer: 0x4B825B, ink: 0x1C491F, text: 0xD8F5DE)
    private static let cyberpunk = Finish(pattern: "Corn", backdrop: "Cyberpunk", id: 3, inner: 0x858FF3, outer: 0x865FD3, ink: 0x4318A6, text: 0xE0D9FF)
    private static let coral = Finish(pattern: "Fire", backdrop: "Coral Red", id: 25, inner: 0xDA896B, outer: 0xC4654F, ink: 0x891200, text: 0xFFD9D2)
    private static let pine = Finish(pattern: "Paisley", backdrop: "Tactical Pine", id: 61, inner: 0x44826B, outer: 0x2F6369, ink: 0x002624, text: 0xB7E6D3)
    private static let burgundy = Finish(pattern: "Trinity Knot", backdrop: "Burgundy", id: 46, inner: 0xA35E66, outer: 0x6D414A, ink: 0x340307, text: 0xE7BCC0)
    private static let moonstone = Finish(pattern: "Egg", backdrop: "Moonstone", id: 33, inner: 0x7EB1B4, outer: 0x588390, ink: 0x164552, text: 0xDAF5FD)
    private static let camo = Finish(pattern: "Coconut", backdrop: "Camo Green", id: 67, inner: 0x75944D, outer: 0x547341, ink: 0x163701, text: 0xCFE8B9)

    private struct Edition {
        let asset: String
        let title: String
        let mediaId: Int64
        let finish: Finish

        func model(context: AccountContext, crafted: Bool = false) -> StarGift.UniqueGift.Attribute? {
            guard let file = CreatorBearCatalog.file(context: context, named: "creator_heart_\(self.asset)_model", id: self.mediaId) else { return nil }
            let rarity = CreatorHeartCatalog.rarity(count: 1, crafted: crafted)
            return .model(name: self.title, file: file, rarity: rarity, crafted: crafted)
        }

        func appearance(context: AccountContext, crafted: Bool = false) -> [StarGift.UniqueGift.Attribute]? {
            let broken = self.asset == "broken"
            let symbolName = self.finish.pattern.lowercased().replacingOccurrences(of: " ", with: "_")
            let symbolFile = broken ? "creator_heart_broken_pattern" : "creator_heart_pattern_\(symbolName)"
            let symbolId: Int64 = broken ? -8_491_001 : -8_493_000 - Int64(self.finish.id)
            guard let model = self.model(context: context, crafted: crafted),
                  let symbol = CreatorBearCatalog.file(context: context, named: symbolFile, id: symbolId) else { return nil }
            let finishCount = CreatorHeartCatalog.editions.filter { $0.finish.id == self.finish.id }.count
            let rarity = CreatorHeartCatalog.rarity(count: finishCount, crafted: crafted)
            return [
                model,
                .pattern(name: self.finish.pattern, file: symbol, rarity: rarity),
                .backdrop(name: self.finish.backdrop, id: self.finish.id, innerColor: self.finish.inner,
                          outerColor: self.finish.outer, patternColor: self.finish.ink, textColor: self.finish.text,
                          rarity: rarity)
            ]
        }
    }

    private static let broken = Edition(asset: "broken", title: "Broken", mediaId: -8_494_003, finish: black)
    private static let editions: [Edition] = [
        Edition(asset: "ribbon", title: "Сердце с бантом", mediaId: -8_492_001, finish: marine),
        Edition(asset: "apricot", title: "Apricot", mediaId: -8_492_002, finish: pistachio),
        Edition(asset: "glacier", title: "Glacier", mediaId: -8_492_003, finish: indigo),
        Edition(asset: "rose", title: "Rose", mediaId: -8_492_004, finish: hunter),
        Edition(asset: "jade", title: "Jade", mediaId: -8_492_005, finish: cyberpunk),
        Edition(asset: "lilac", title: "Lilac", mediaId: -8_492_006, finish: coral),
        Edition(asset: "honey", title: "Honey", mediaId: -8_492_007, finish: pine),
        Edition(asset: "sapphire", title: "Sapphire", mediaId: -8_492_008, finish: burgundy),
        broken,
        Edition(asset: "cherry", title: "Cherry", mediaId: -8_492_009, finish: moonstone),
        Edition(asset: "lagoon", title: "Lagoon", mediaId: -8_492_010, finish: camo),
        Edition(asset: "orchid", title: "Orchid", mediaId: -8_492_011, finish: burgundy),
        Edition(asset: "pistachio", title: "Pistachio", mediaId: -8_492_012, finish: moonstone),
        Edition(asset: "iris", title: "Iris", mediaId: -8_492_013, finish: camo)
    ]

    private static func rarity(count: Int, crafted: Bool) -> StarGift.UniqueGift.Attribute.Rarity {
        if crafted { return .uncommon }
        return .permille(Int32((Double(count) * 1000.0 / Double(Self.editions.count)).rounded()))
    }

    static func preview(context: AccountContext, crafted: Bool = false) -> [StarGift.UniqueGift.Attribute] {
        return Self.editions.flatMap { $0.appearance(context: context, crafted: crafted) ?? [] }
    }

    static var modelNames: [String] { Self.editions.map(\.title) }

    static func gift(context: AccountContext, giftId: Int64, number: Int32, crafted: Bool, model: String? = nil) -> StarGift.UniqueGift? {
        let selected = model.flatMap { name in Self.editions.first { $0.title == name } }
        guard let edition = model == nil ? Self.editions.randomElement() : selected,
              let appearance = edition.appearance(context: context, crafted: crafted) else { return nil }
        return StarGift.UniqueGift(
            id: -Int64(number) - 1, giftId: giftId, title: "Heart", number: number, slug: "creator-preview-heart-\(number)",
            owner: nil, attributes: appearance, availability: Self.availability,
            giftAddress: nil, resellAmounts: nil, resellForTonOnly: false, releasedBy: nil, valueAmount: nil,
            valueCurrency: nil, valueUsdAmount: nil, flags: [], themePeerId: nil, peerColor: nil, hostPeerId: nil,
            minOfferStars: nil, craftChancePermille: nil
        )
    }

    static func restore(context: AccountContext, gift: StarGift.UniqueGift) -> StarGift.UniqueGift {
        for attribute in gift.attributes {
            guard case let .model(_, file, _, crafted) = attribute else { continue }
            // Older profiles stored the red-only Broken animation under this media ID.
            if file.fileId.id == -8_491_000, let appearance = Self.broken.appearance(context: context, crafted: crafted) {
                return StarGift.UniqueGift(
                    id: gift.id, giftId: gift.giftId, title: gift.title, number: gift.number, slug: gift.slug, owner: gift.owner,
                    attributes: appearance, availability: Self.availability, giftAddress: gift.giftAddress,
                    resellAmounts: gift.resellAmounts, resellForTonOnly: gift.resellForTonOnly, releasedBy: gift.releasedBy,
                    valueAmount: gift.valueAmount, valueCurrency: gift.valueCurrency, valueUsdAmount: gift.valueUsdAmount,
                    flags: gift.flags, themePeerId: gift.themePeerId, peerColor: gift.peerColor, hostPeerId: gift.hostPeerId,
                    minOfferStars: gift.minOfferStars, craftChancePermille: gift.craftChancePermille
                )
            }
            let legacyBrokenIds: [Int64] = [-8_492_000, -8_494_000, -8_494_001, -8_494_002]
            let edition = legacyBrokenIds.contains(file.fileId.id) ? Self.broken : Self.editions.first(where: { $0.mediaId == file.fileId.id })
            if let edition,
               let appearance = edition.appearance(context: context, crafted: crafted) {
                let info = gift.attributes.filter {
                    if case .originalInfo = $0 { return true }
                    return false
                }
                return gift.withAttributes(appearance + info)
            }
        }
        return gift
    }
}
