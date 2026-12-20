import AccountContext
import Foundation
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore

public enum CreatorCollectibleGift {
    public struct ChatGift {
        fileprivate let gift: StarGift.UniqueGift
        fileprivate let matchedBackdrop: StarGift.UniqueGift.Attribute?

        public func makeGift(previous: StarGift.UniqueGift?) -> StarGift.UniqueGift {
            if let matchedBackdrop = self.matchedBackdrop {
                return CreatorCollectibleGift.displayGift(self.gift, backdrop: matchedBackdrop, crafted: false)
            }
            if let previous { return previous }
            let original = self.gift.attributes.first {
                if case .backdrop = $0 { return true }
                return false
            }
            return CreatorCollectibleGift.displayGift(self.gift, backdrop: original, crafted: false)
        }
    }

    public static func chatGift(context: AccountContext, command: CreatorGiftCommand) -> Signal<ChatGift?, NoError> {
        return Self.referenceGift(context: context, slug: command.telegramSlug)
        |> mapToSignal { gift -> Signal<ChatGift?, NoError> in
            guard let gift, gift.number == Int32(exactly: command.giftNumber),
                  gift.slug.lowercased() == command.telegramSlug else { return .single(nil) }
            let backdrops = context.engine.payments.getStarGiftUpgradeAttributes(giftId: gift.giftId)
            |> map { attributes in
                return (attributes ?? []).filter {
                    if case .backdrop = $0 { return true }
                    return false
                }
            }
            |> filter { !$0.isEmpty }
            |> then(.single([]))
            |> timeout(5.0, queue: .mainQueue(), alternate: .single([]))
            |> take(1)
            return combineLatest(backdrops, CreatorGiftBackdrop.modelColor(context: context, gift: gift))
            |> map { backdrops, color -> ChatGift? in
                let match = color.flatMap { CreatorGiftBackdrop.closest(to: $0, in: backdrops) }
                return ChatGift(gift: gift, matchedBackdrop: match)
            }
        }
    }

    static func referenceGift(context: AccountContext, slug: String) -> Signal<StarGift.UniqueGift?, NoError> {
        return context.engine.payments.getUniqueStarGift(slug: slug)
        |> map(Optional.init)
        |> `catch` { _ -> Signal<StarGift.UniqueGift?, NoError> in .single(nil) }
        |> timeout(7.0, queue: .mainQueue(), alternate: .single(nil))
    }

    static func officialAttributes(context: AccountContext, reference: StarGift.UniqueGift) -> Signal<[StarGift.UniqueGift.Attribute], NoError> {
        return context.engine.payments.getStarGiftUpgradeAttributes(giftId: reference.giftId)
        |> map { $0?.filter { attribute in
            switch attribute {
            case .pattern, .backdrop: return true
            default: return false
            }
        } }
        |> filter { $0?.isEmpty == false }
        |> map { $0 ?? reference.attributes }
        |> then(.single(reference.attributes))
        |> timeout(4.0, queue: .mainQueue(), alternate: .single(reference.attributes))
        |> take(1)
    }

    static func ringUpgrade(context: AccountContext, reference: StarGift.UniqueGift, id: EngineMessage.Id, crafted: Bool) -> Signal<CreatorLocalUpgrade.Result?, NoError> {
        let payments = context.engine.payments
        let sample = payments.starGiftUpgradePreview(giftId: reference.giftId)
        |> map { $0?.attributes }
        return payments.getStarGiftUpgradeAttributes(giftId: reference.giftId)
        |> then(sample)
        |> map { attributes -> CreatorLocalUpgrade.Result? in
            guard let attributes else { return nil }
            var models: [StarGift.UniqueGift.Attribute] = []
            var patterns: [StarGift.UniqueGift.Attribute] = []
            var backdrops: [StarGift.UniqueGift.Attribute] = []
            for attribute in attributes {
                switch attribute {
                case .model: models.append(attribute)
                case .pattern: patterns.append(attribute)
                case .backdrop: backdrops.append(attribute)
                case .originalInfo: continue
                }
            }
            guard models.count > 1, patterns.count > 1, backdrops.count > 1,
                  case let .model(name, file, rarity, _)? = models.randomElement(),
                  let pattern = patterns.randomElement(), let backdrop = backdrops.randomElement() else { return nil }
            let serial = Int32(clamping: id.id.magnitude)
            let gift = StarGift.UniqueGift(
                id: -Int64(serial) - 1, giftId: reference.giftId, title: reference.title, number: serial,
                slug: "creator-preview-ring-\(serial)", owner: nil,
                attributes: [.model(name: name, file: file, rarity: rarity, crafted: crafted), pattern, backdrop],
                availability: reference.availability, giftAddress: nil, resellAmounts: nil, resellForTonOnly: false,
                releasedBy: reference.releasedBy, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil,
                flags: [], themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil
            )
            return CreatorLocalUpgrade.Result(gift: gift, preview: models.shuffled() + patterns.shuffled() + backdrops.shuffled())
        }
        |> filter { $0 != nil }
        |> then(.single(nil))
        |> timeout(10.0, queue: .mainQueue(), alternate: .single(nil))
        |> take(1)
    }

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
            |> mapToSignal { backdrop -> Signal<StarGift.UniqueGift?, NoError> in
                if let backdrop {
                    return .single(Self.displayGift(gift, backdrop: backdrop, crafted: crafted))
                }
                return Self.referenceGift(context: context, slug: "PlushPepe-1802")
                |> map { reference in
                    guard let officialBlack = reference?.attributes.first(where: Self.isBlackBackdrop) else { return nil }
                    return Self.displayGift(gift, backdrop: officialBlack, crafted: crafted)
                }
            }
        }
    }

    public static func craftTarget(context: AccountContext, input: String) -> Signal<StarGift.UniqueGift?, NoError> {
        guard let command = CreatorGiftCommand.parseCraftTarget(input) else { return .single(nil) }
        return Self.lookup(context: context, command: command, crafted: true)
        |> timeout(20.0, queue: .mainQueue(), alternate: .single(nil))
    }

    public static func savedCraftResult(context: AccountContext, ledger: CreatorGiftLedger, key: String) -> StarGift.UniqueGift? {
        guard let data = ledger.craftedGift(for: key),
              let gift = try? JSONDecoder().decode(StarGift.UniqueGift.self, from: data) else { return nil }
        return CreatorLocalUpgrade.restoredGift(context: context, gift: gift)
    }

    public static func savedUpgradeResult(context: AccountContext, ledger: CreatorGiftLedger, key: String) -> StarGift.UniqueGift? {
        guard let data = ledger.upgradedGift(for: key),
              let gift = try? JSONDecoder().decode(StarGift.UniqueGift.self, from: data) else { return nil }
        return CreatorLocalUpgrade.restoredGift(context: context, gift: gift)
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
        if let backdrop {
            attributes.append(backdrop)
        }
        return StarGift.UniqueGift(
            id: gift.id, giftId: gift.giftId, title: gift.title, number: gift.number, slug: gift.slug, owner: nil,
            attributes: attributes, availability: gift.availability, giftAddress: nil, resellAmounts: nil,
            resellForTonOnly: false, releasedBy: nil, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil,
            flags: [], themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil
        )
    }
}
