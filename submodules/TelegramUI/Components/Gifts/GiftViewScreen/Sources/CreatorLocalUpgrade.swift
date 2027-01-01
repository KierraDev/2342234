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

    public static func bundledModels(for giftId: Int64) -> [String] {
        switch Self.kind(for: giftId) {
        case .bear: return CreatorBearCatalog.modelNames
        case .heart: return CreatorHeartCatalog.modelNames
        case .diamond: return Self.diamondNames
        default: return []
        }
    }

    public static func officialModels(context: AccountContext, giftId: Int64) -> Signal<[StarGift.UniqueGift.Attribute], NoError> {
        let payments = context.engine.payments
        return payments.getStarGiftUpgradeAttributes(giftId: giftId)
        |> filter { $0?.isEmpty == false }
        |> then(payments.starGiftUpgradePreview(giftId: giftId) |> map { $0?.attributes })
        |> map { $0 ?? [] }
        |> timeout(10.0, queue: .mainQueue(), alternate: .single([]))
        |> take(1)
    }

    private static let defaultPalette = CreatorCustomGiftLibrary.Palette.black

    private static func configuredAttributes(context: AccountContext, base: StarGift.Gift, id: EngineMessage.Id, option: CreatorGiftOutcomeRule.Option, official: [StarGift.UniqueGift.Attribute], crafted: Bool) -> [StarGift.UniqueGift.Attribute]? {
        switch option.model {
        case .original:
            return [.model(name: base.title ?? "Original", file: base.file, rarity: .permille(1000), crafted: crafted)]
        case let .custom(id):
            let accountId = context.account.peerId.id._internalGetInt64Value()
            guard let entries = try? CreatorCustomGiftLibrary.load(accountId: accountId),
                  let entry = entries.first(where: { $0.id == id }),
                  let imported = CreatorBearCatalog.customGift(context: context, entry: entry) else { return nil }
            switch imported {
            case let .unique(gift): return gift.attributes
            case let .generic(gift):
                return [.model(name: entry.title, file: gift.file, rarity: .permille(1000), crafted: crafted)]
            }
        case let .official(fileId):
            guard let model = official.first(where: {
                if case let .model(_, file, _, _) = $0 { return file.fileId.id == fileId }
                return false
            }) else { return nil }
            let patterns = official.filter { if case .pattern = $0 { return true }; return false }
            let backdrops = official.filter { if case .backdrop = $0 { return true }; return false }
            return [model] + [patterns.randomElement(), backdrops.randomElement()].compactMap { $0 }
        case let .bundled(name):
            switch Self.kind(for: base.id) {
            case .bear:
                guard let index = CreatorBearCatalog.modelNames.firstIndex(of: name),
                      let catalog = CreatorBearCatalog(context: context) else { return nil }
                let variant = CreatorGiftLedger.seasonalCatalogVariantStart + index
                return catalog.gift(base, id: id, variant: variant, crafted: crafted).attributes
            case .heart:
                return CreatorHeartCatalog.gift(context: context, giftId: base.id, number: Int32(clamping: id.id.magnitude), crafted: crafted, model: name)?.attributes
            case .diamond:
                guard let index = Self.diamondNames.firstIndex(of: name),
                      let file = Self.diamondFile(context: context, index: index) else { return nil }
                return [.model(name: name, file: file, rarity: .permille(1000), crafted: crafted)]
            default:
                return nil
            }
        }
    }

    static func resolveConfigured(context: AccountContext, base: StarGift.Gift, id: EngineMessage.Id, rule: CreatorGiftOutcomeRule, crafted: Bool) -> Signal<Result?, NoError> {
        guard rule.isValid, let selected = rule.model(at: Int.random(in: 0 ..< rule.totalWeight)) else { return .single(nil) }
        let needsOfficial = rule.options.contains {
            if case .official = $0.model { return true }
            return false
        }
        let official: Signal<[StarGift.UniqueGift.Attribute], NoError> = needsOfficial ? Self.officialModels(context: context, giftId: base.id) : .single([])
        return official
        |> deliverOnMainQueue
        |> map { official -> Result? in
            var preview: [StarGift.UniqueGift.Attribute] = []
            var selectedAttributes: [StarGift.UniqueGift.Attribute]?
            for option in rule.options {
                guard var attributes = Self.configuredAttributes(context: context, base: base, id: id, option: option, official: official, crafted: crafted) else { return nil }
                let rarity = Int32(clamping: max(1, Int((1000.0 * Double(option.weight) / Double(rule.totalWeight)).rounded())))
                attributes = attributes.map { attribute in
                    if case let .model(name, file, _, _) = attribute {
                        return .model(name: name, file: file, rarity: .permille(rarity), crafted: crafted)
                    }
                    return attribute
                }
                if let palette = rule.palette ?? (attributes.contains { if case .backdrop = $0 { return true }; return false } ? nil : Self.defaultPalette) {
                    let colors = palette.colors
                    attributes.removeAll { if case .backdrop = $0 { return true }; return false }
                    attributes.append(.backdrop(name: palette.displayName, id: palette.backdropId, innerColor: colors.inner, outerColor: colors.outer, patternColor: colors.pattern, textColor: colors.text, rarity: .permille(1000)))
                }
                if let pattern = rule.pattern {
                    guard let file = CreatorBearCatalog.file(context: context, named: pattern.assetName, id: pattern.mediaId) else { return nil }
                    attributes.removeAll { if case .pattern = $0 { return true }; return false }
                    attributes.append(.pattern(name: pattern.displayName, file: file, rarity: .permille(1000)))
                }
                preview.append(contentsOf: attributes)
                if option.model == selected { selectedAttributes = attributes }
            }
            guard let selectedAttributes else { return nil }
            let number = Int32(clamping: id.id.magnitude)
            let gift = StarGift.UniqueGift(
                id: -Int64(number) - 1, giftId: base.id, title: base.title ?? "Gift", number: number,
                slug: "creator-preview-configured-\(number)", owner: nil, attributes: selectedAttributes,
                availability: .init(issued: 0, total: 0), giftAddress: nil, resellAmounts: nil, resellForTonOnly: false,
                releasedBy: nil, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil, flags: [],
                themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil
            )
            return Result(gift: gift, preview: preview)
        }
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
        if gift.slug.hasPrefix("creator-preview-configured-") {
            _ = CreatorBearCatalog.archivedGift(context: context, id: gift.giftId)
            if let kind = Self.kind(for: gift.giftId) {
                switch kind {
                case .bear: _ = CreatorBearCatalog(context: context)
                case .heart: _ = CreatorHeartCatalog.preview(context: context)
                case .diamond:
                    for case let .model(name, _, _, _) in gift.attributes {
                        if let index = Self.diamondNames.firstIndex(of: name) { _ = Self.diamondFile(context: context, index: index) }
                    }
                case .ring: break
                }
            }
            CreatorBearCatalog.restoreCustomAnimation(context: context, gift: .unique(gift))
            return gift
        }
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
