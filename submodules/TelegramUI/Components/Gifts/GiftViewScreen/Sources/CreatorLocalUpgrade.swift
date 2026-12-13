import AccountContext
import Foundation
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore

public enum CreatorLocalUpgrade {
    public enum Kind: Equatable {
        case bear, diamond, ring, heart

        var price: Int64 { self == .ring ? 100 : 0 }

        fileprivate var reference: String {
            self == .bear ? CreatorBearCatalog.referenceSlug : "DiamondRing-8540"
        }
    }

    private static let diamondNames = ["Ice", "Ruby", "Emerald", "Amethyst"]

    public static func kind(for giftId: Int64) -> Kind? {
        if giftId == CreatorChatCommand.regularGiftAliases["bear"] { return .bear }
        if giftId == CreatorChatCommand.regularGiftAliases["diamond"] { return .diamond }
        if giftId == CreatorChatCommand.regularGiftAliases["ring"] { return .ring }
        if giftId == CreatorChatCommand.regularGiftAliases["heart"] { return .heart }
        return nil
    }

    struct Result {
        let gift: StarGift.UniqueGift
        let preview: [StarGift.UniqueGift.Attribute]
    }

    static func resolve(context: AccountContext, base: StarGift.Gift, kind: Kind, id: EngineMessage.Id, bearVariant: Int?, crafted: Bool = false) -> Signal<Result?, NoError> {
        if kind == .heart {
            let serial = Int32(clamping: id.id.magnitude)
            guard let gift = CreatorHeartCatalog.gift(context: context, giftId: base.id, number: serial, crafted: crafted) else { return .single(nil) }
            return .single(Result(gift: gift, preview: CreatorHeartCatalog.preview(context: context, crafted: crafted)))
        }
        if let variant = bearVariant, let catalog = CreatorBearCatalog(context: context), catalog.hasBundledAppearance(for: variant) {
            return .single(Result(gift: catalog.gift(base, id: id, variant: variant, crafted: crafted), preview: catalog.previewAttributes))
        }
        return CreatorCollectibleGift.referenceGift(context: context, slug: kind.reference)
        |> mapToSignal { reference -> Signal<Result?, NoError> in
            guard let reference else { return .single(nil) }
            if kind == .ring {
                return CreatorCollectibleGift.ringUpgrade(context: context, reference: reference, id: id, crafted: crafted)
            }
            return CreatorCollectibleGift.officialAttributes(context: context, reference: reference)
            |> deliverOnMainQueue
            |> map { attributes -> Result? in
                let patterns = attributes.filter { if case .pattern = $0 { return true }; return false }
                let backdrops = attributes.filter { if case .backdrop = $0 { return true }; return false }
                guard !patterns.isEmpty, !backdrops.isEmpty else { return nil }
                let serial = Int(id.id.magnitude)
                let official = [patterns[serial % patterns.count], backdrops[(serial / patterns.count + serial) % backdrops.count]]
                if let variant = bearVariant {
                    guard let catalog = CreatorBearCatalog(context: context) else { return nil }
                    return Result(gift: catalog.gift(base, id: id, variant: variant, crafted: crafted, officialAttributes: official), preview: catalog.previewAttributes)
                }
                let index = serial % Self.diamondNames.count
                let name = Self.diamondNames[index]
                guard let file = Self.diamondFile(context: context, index: index) else { return nil }
                let gift = StarGift.UniqueGift(
                    id: -Int64(serial) - 1, giftId: base.id, title: base.title ?? "Diamond", number: Int32(clamping: serial),
                    slug: "creator-preview-diamond-\(serial)", owner: nil,
                    attributes: [.model(name: name, file: file, rarity: .permille(250), crafted: crafted)] + official,
                    availability: reference.availability, giftAddress: nil, resellAmounts: nil, resellForTonOnly: false,
                    releasedBy: nil, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil, flags: [],
                    themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil
                )
                return Result(gift: gift, preview: gift.attributes)
            }
        }
    }

    static func restoredGift(context: AccountContext, gift: StarGift.UniqueGift) -> StarGift.UniqueGift {
        if gift.slug.hasPrefix("creator-preview-bear-") {
            return CreatorBearCatalog(context: context)?.restoringModel(in: gift) ?? gift
        } else if gift.slug.hasPrefix("creator-preview-diamond-") {
            _ = Self.diamondFile(context: context, index: Int(gift.number.magnitude) % Self.diamondNames.count)
        } else if gift.slug.hasPrefix("creator-preview-heart-") {
            return CreatorHeartCatalog.restore(context: context, gift: gift)
        }
        return gift
    }

    static func availableStars(context: AccountContext) -> Int64 {
        return CreatorGiftLedger.availableStars(accountId: context.account.peerId.id._internalGetInt64Value())
    }

    static func shatterFile(context: AccountContext) -> TelegramMediaFile? {
        return CreatorBearCatalog.file(context: context, named: "creator_diamond_shatter", id: -8_490_010)
    }

    private static func diamondFile(context: AccountContext, index: Int) -> TelegramMediaFile? {
        return CreatorBearCatalog.file(context: context, named: "creator_diamond_\(Self.diamondNames[index].lowercased())", id: -8_490_000 - Int64(index))
    }
}
