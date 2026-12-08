import AccountContext
import Foundation
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore

public enum CreatorCollectibleGift {
    public static func lookup(context: AccountContext, command: CreatorGiftCommand, crafted: Bool = false) -> Signal<StarGift.UniqueGift?, NoError> {
        let payments = context.engine.payments
        let slug = command.telegramSlug
        return payments.getUniqueStarGift(slug: slug)
        |> map { gift -> StarGift.UniqueGift? in
            guard gift.number == Int32(exactly: command.giftNumber), gift.slug.lowercased() == slug else { return nil }
            return gift
        }
        |> `catch` { _ -> Signal<StarGift.UniqueGift?, NoError> in .single(nil) }
        |> mapToSignal { gift -> Signal<StarGift.UniqueGift?, NoError> in
            guard let gift else { return .single(nil) }
            if let backdrop = gift.attributes.first(where: Self.isBlackBackdrop) {
                return .single(Self.displayGift(gift, backdrop: backdrop, crafted: crafted))
            }
            return payments.getStarGiftUpgradeAttributes(giftId: gift.giftId)
            |> map { $0?.first(where: Self.isBlackBackdrop) }
            |> filter { $0 != nil }
            |> then(.single(nil))
            |> timeout(5.0, queue: .mainQueue(), alternate: .single(nil))
            |> take(1)
            |> map { backdrop in
                return Self.displayGift(gift, backdrop: backdrop, crafted: crafted)
            }
        }
    }

    public static func craftTarget(context: AccountContext, input: String) -> Signal<StarGift.UniqueGift?, NoError> {
        guard let command = CreatorGiftCommand.parseCraftTarget(input) else { return .single(nil) }
        return Self.lookup(context: context, command: command, crafted: true)
        |> timeout(15.0, queue: .mainQueue(), alternate: .single(nil))
    }

    public static func savedCraftResult(ledger: CreatorGiftLedger, key: String) -> StarGift.UniqueGift? {
        guard let data = ledger.craftedGift(for: key) else { return nil }
        return try? JSONDecoder().decode(StarGift.UniqueGift.self, from: data)
    }

    private static func isBlackBackdrop(_ attribute: StarGift.UniqueGift.Attribute) -> Bool {
        if case let .backdrop(name, _, _, _, _, _, _) = attribute {
            return name.caseInsensitiveCompare("Black") == .orderedSame
        }
        return false
    }

    private static func displayGift(_ gift: StarGift.UniqueGift, backdrop: StarGift.UniqueGift.Attribute?, crafted: Bool) -> StarGift.UniqueGift {
        var attributes = gift.attributes.compactMap { attribute -> StarGift.UniqueGift.Attribute? in
            switch attribute {
            case let .model(name, file, rarity, wasCrafted):
                return .model(name: name, file: file, rarity: rarity, crafted: crafted || wasCrafted)
            case .pattern:
                return attribute
            default:
                return nil
            }
        }
        attributes.append(backdrop ?? .backdrop(
            name: "Black", id: -10_001, innerColor: 0x222222, outerColor: 0x050505,
            patternColor: 0x525252, textColor: 0xFFFFFF, rarity: .permille(0)
        ))
        return StarGift.UniqueGift(
            id: gift.id, giftId: gift.giftId, title: gift.title, number: gift.number, slug: gift.slug, owner: nil,
            attributes: attributes, availability: gift.availability, giftAddress: nil, resellAmounts: nil,
            resellForTonOnly: false, releasedBy: nil, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil,
            flags: [], themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil
        )
    }
}
