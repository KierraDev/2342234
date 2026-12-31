import AccountContext
import Foundation
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore

public struct CreatorBearCatalog {
    public static let referenceSlug = "PlushPepe-999"
    // Default issue counts used by local editions until reference data arrives.
    static let previewAvailability = StarGift.UniqueGift.Availability(issued: 2_825, total: 2_861)

    private struct Costume {
        let asset: String
        let model: String
        let pattern: String
        let backdrop: String
        let inner: Int32
        let outer: Int32
        let accent: Int32
        var modelRevision: Int64 = 1
        var telegramBackdropId: Int32? = nil
        var textColor: Int32 = 0xFFFFFF
        var patternPermille: Int32 = 167
        var backdropPermille: Int32 = 167
    }

    private static let costumes: [Costume] = [
        .init(asset: "astronaut", model: "Astronaut", pattern: "Star", backdrop: "Deep Space",
              inner: 0x426FB7, outer: 0x1B244C, accent: 0x9DE4FF),
        .init(asset: "pirate", model: "Pirate", pattern: "Anchor", backdrop: "Crimson Sea",
              inner: 0xAE4C5F, outer: 0x582741, accent: 0xFBD396),
        .init(asset: "royal", model: "Royal", pattern: "Crown", backdrop: "Golden Hour",
              inner: 0xC08229, outer: 0x68411C, accent: 0xFFE7A7),
        .init(asset: "alpine", model: "Alpine", pattern: "Snowflake", backdrop: "Pine Forest",
              inner: 0x3D8D74, outer: 0x1C4E48, accent: 0xC4F1DA),
        .init(asset: "arcade", model: "Arcade", pattern: "Lightning", backdrop: "Ultraviolet",
              inner: 0x7458AE, outer: 0x3D286F, accent: 0xD6C1FD),
        .init(asset: "berry", model: "Berry", pattern: "Heart", backdrop: "Rose Quartz",
              inner: 0xBA618F, outer: 0x662951, accent: 0xFFC6DC),
        .init(asset: "new_year", model: "New Year", pattern: "Bell", backdrop: "Evergreen",
              inner: 0x426F63, outer: 0x16383B, accent: 0xE3D0A0, modelRevision: 8),
        .init(asset: "123", model: "123", pattern: "Palm", backdrop: "Neon Sunset",
              inner: 0x9B5E92, outer: 0x462B65, accent: 0xFFD8B6),
        .init(asset: "grinch", model: "Grinch", pattern: "Snow Flurries", backdrop: "Winter Night",
              inner: 0x343A36, outer: 0x212623, accent: 0xDBE9E4),
        .init(asset: "santa", model: "Santa", pattern: "Snowflake", backdrop: "Fire Engine",
              inner: 0xF05F4F, outer: 0xC43949, accent: 0x690009, modelRevision: 15, telegramBackdropId: 73, textColor: 0xFFB7A6, patternPermille: 5, backdropPermille: 15),
        .init(asset: "valentine", model: "Hello Kitty", pattern: "Loving Heart", backdrop: "Raspberry",
              inner: 0xE07B85, outer: 0xB65980, accent: 0x890638, telegramBackdropId: 28, textColor: 0xFFD6E6)
    ]

    private struct Variant {
        let model: StarGift.UniqueGift.Attribute
        let pattern: StarGift.UniqueGift.Attribute
        let backdrop: StarGift.UniqueGift.Attribute
    }

    private let variants: [Variant]
    private static let legacyCostumeCount = 6
    private static let holidayCostumeCount = 8
    private static let grinchCostumeCount = 9
    public var previewAttributes: [StarGift.UniqueGift.Attribute] {
        return self.variants.flatMap { [$0.model, $0.pattern, $0.backdrop] }
    }

    public init?(context: AccountContext) {
        var variants: [Variant] = []
        for (index, costume) in Self.costumes.enumerated() {
            let resourceId = Int64(-8_472_100 - 2 * index)
            let modelResourceId = resourceId - 1_000 * costume.modelRevision
            let patternResourceId = costume.asset == "new_year" ? modelResourceId - 1 : resourceId - 1
            let modelName = costume.asset == "123" ? costume.asset : "creator_bear_\(costume.asset)_model"
            guard let model = Self.file(context: context, named: modelName, id: modelResourceId),
                  let pattern = Self.file(context: context, named: "creator_bear_\(costume.asset)_pattern", id: patternResourceId) else {
                return nil
            }
            variants.append(Variant(
                model: .model(name: costume.model, file: model, rarity: .permille(167), crafted: false),
                pattern: .pattern(name: costume.pattern, file: pattern, rarity: .permille(costume.patternPermille)),
                backdrop: .backdrop(name: costume.backdrop, id: costume.telegramBackdropId ?? -Int32(index + 1), innerColor: costume.inner,
                                    outerColor: costume.outer, patternColor: costume.accent, textColor: costume.textColor,
                                    rarity: .permille(costume.backdropPermille))
            ))
        }
        self.variants = variants
    }

    func restoringModel(in gift: StarGift.UniqueGift) -> StarGift.UniqueGift {
        var attributes = gift.attributes
        for (index, attribute) in attributes.enumerated() {
            guard case let .model(name, saved, rarity, crafted) = attribute,
                  let costumeIndex = Self.costumes.firstIndex(where: { $0.model == name }),
                  case let .model(_, bundled, _, _) = self.variants[costumeIndex].model,
                  saved.fileId != bundled.fileId else { continue }
            attributes[index] = .model(name: name, file: bundled, rarity: rarity, crafted: crafted)
            return gift.withAttributes(attributes)
        }
        return gift
    }

    private func selection(for variant: Int) -> (ordinal: Int, count: Int) {
        if CreatorGiftLedger.usesSeasonalCatalog(variant: variant) {
            return (variant - CreatorGiftLedger.seasonalCatalogVariantStart + Self.grinchCostumeCount, self.variants.count)
        }
        if CreatorGiftLedger.usesGrinchCatalog(variant: variant) {
            return (variant - CreatorGiftLedger.grinchCatalogVariantStart + Self.holidayCostumeCount, Self.grinchCostumeCount)
        } else if variant < 0 {
            return (-(variant + 1) + Self.legacyCostumeCount, Self.holidayCostumeCount)
        } else {
            return (variant, Self.legacyCostumeCount)
        }
    }

    static func randomVariant() -> Int {
        CreatorGiftLedger.seasonalCatalogVariantStart + Int.random(in: Self.costumes.indices)
    }

    func hasBundledAppearance(for variant: Int) -> Bool {
        let (ordinal, count) = self.selection(for: variant)
        return Self.costumes[ordinal % count].telegramBackdropId != nil
    }

    public func gift(_ bear: StarGift.Gift, id: EngineMessage.Id, variant: Int, crafted: Bool = false, officialAttributes: [StarGift.UniqueGift.Attribute]? = nil) -> StarGift.UniqueGift {
        let (ordinal, count) = self.selection(for: variant)
        let modelIndex = ordinal % count
        let cycle = ordinal / count
        let patternIndex = (modelIndex + cycle % count) % count
        let backdropIndex = (modelIndex + cycle / count % count) % count
        let appearance = Self.costumes[modelIndex].telegramBackdropId != nil
            ? [self.variants[modelIndex].pattern, self.variants[modelIndex].backdrop]
            : (officialAttributes ?? [self.variants[patternIndex].pattern, self.variants[backdropIndex].backdrop])
        let serial = Int32(clamping: id.id.magnitude)
        var model = self.variants[modelIndex].model
        if crafted, case let .model(name, file, rarity, _) = model {
            model = .model(name: name, file: file, rarity: rarity, crafted: true)
        }
        return StarGift.UniqueGift(
            id: -Int64(serial) - 1, giftId: bear.id, title: bear.title ?? "Teddy Bear", number: serial,
            slug: "creator-preview-bear-\(serial)", owner: nil,
            attributes: [model] + appearance,
            availability: Self.previewAvailability,
            giftAddress: nil, resellAmounts: nil, resellForTonOnly: false, releasedBy: nil,
            valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil, flags: [], themePeerId: nil,
            peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil
        )
    }

    public static func archivedGift(context: AccountContext, id: Int64) -> StarGift.Gift? {
        guard let entry = CreatorChatCommand.archivedGifts[id],
              let file = Self.file(context: context, named: "creator_archived_gift_\(id)", id: -id) else { return nil }
        return StarGift.Gift(
            id: id, title: entry.title, file: file, price: id == CreatorChatCommand.classicBearId ? 15 : 50, convertStars: 0,
            availability: nil, soldOut: nil, flags: [], upgradeStars: nil, releasedBy: nil,
            perUserLimit: nil, lockedUntilDate: nil, auctionSlug: nil, auctionGiftsPerRound: nil,
            auctionStartDate: nil, upgradeVariantsCount: nil, background: nil
        )
    }

    static func file(context: AccountContext, named name: String, id: Int64) -> TelegramMediaFile? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "tgs"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return Self.file(context: context, named: name, id: id, data: data)
    }

    public static func customGift(context: AccountContext, entry: CreatorCustomGiftLibrary.Gift) -> StarGift? {
        let accountId = context.account.peerId.id._internalGetInt64Value()
        guard let data = CreatorCustomGiftLibrary.asset(accountId: accountId, id: entry.id) else { return nil }
        let file = Self.file(context: context, named: entry.assetName, id: entry.id, data: data)
        if let appearance = entry.appearance {
            let colors = appearance.colors
            let backdropName = appearance.customColor == nil ? appearance.palette.displayName : "Custom"
            let backdropId = appearance.customColor == nil ? appearance.palette.backdropId : -100
            var attributes: [StarGift.UniqueGift.Attribute] = [
                .model(name: appearance.modelName, file: file, rarity: .permille(1000), crafted: false),
                .backdrop(name: backdropName, id: backdropId, innerColor: colors.inner, outerColor: colors.outer,
                          patternColor: colors.pattern, textColor: colors.text, rarity: .permille(1000))
            ]
            if let pattern = appearance.pattern {
                guard let symbol = Self.file(context: context, named: pattern.assetName, id: pattern.mediaId) else { return nil }
                attributes.append(.pattern(name: pattern.displayName, file: symbol, rarity: .permille(1000)))
            }
            return .unique(StarGift.UniqueGift(
                id: entry.id, giftId: entry.id, title: entry.title, number: appearance.number,
                slug: "creator-preview-custom-\(entry.id.magnitude)", owner: nil, attributes: attributes,
                availability: .init(issued: 0, total: 0), giftAddress: nil, resellAmounts: nil, resellForTonOnly: false,
                releasedBy: nil, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil, flags: [],
                themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil
            ))
        }
        return .generic(Self.customRegularGift(id: entry.id, title: entry.title, file: file))
    }

    public static func customRegularGift(id: Int64, title: String?, file: TelegramMediaFile) -> StarGift.Gift {
        return StarGift.Gift(
            id: id, title: title, file: file, price: 15, convertStars: 0,
            availability: nil, soldOut: nil, flags: [], upgradeStars: nil, releasedBy: nil,
            perUserLimit: nil, lockedUntilDate: nil, auctionSlug: nil, auctionGiftsPerRound: nil,
            auctionStartDate: nil, upgradeVariantsCount: nil, background: nil
        )
    }

    public static func restoreCustomAnimation(context: AccountContext, gift: StarGift) {
        guard let file = Self.customModelFile(gift) else { return }
        if case let .unique(gift) = gift {
            for case let .pattern(_, symbol, _) in gift.attributes {
                if let pattern = CreatorCustomGiftLibrary.Pattern.allCases.first(where: { $0.mediaId == symbol.fileId.id }) {
                    _ = Self.file(context: context, named: pattern.assetName, id: pattern.mediaId)
                }
            }
        }
        let resourceId = EngineMediaResource.Id(file.resource.id)
        let resources = context.engine.resources
        guard resources.completedResourcePath(id: resourceId) == nil,
              let data = CreatorCustomGiftLibrary.asset(accountId: context.account.peerId.id._internalGetInt64Value(), id: file.fileId.id) else { return }
        resources.storeResourceData(id: resourceId, data: data, synchronous: true)
    }

    public static func customGift(_ gift: StarGift, matches alias: String) -> Bool {
        guard let file = Self.customModelFile(gift) else { return false }
        return file.fileName == "creator_custom_\(file.fileId.id)_\(alias).tgs"
    }

    private static func customModelFile(_ gift: StarGift) -> TelegramMediaFile? {
        switch gift {
        case let .generic(gift):
            return CreatorCustomGiftLibrary.isCustomId(gift.id) ? gift.file : nil
        case let .unique(gift):
            guard CreatorCustomGiftLibrary.isCustomId(gift.giftId) else { return nil }
            for case let .model(_, file, _, _) in gift.attributes { return file }
            return nil
        }
    }

    private static func file(context: AccountContext, named name: String, id: Int64, data: Data) -> TelegramMediaFile {
        let resource = LocalFileMediaResource(fileId: id, size: Int64(data.count))
        let resourceId = EngineMediaResource.Id(resource.id)
        let resources = context.engine.resources
        if resources.completedResourcePath(id: resourceId) == nil {
            resources.storeResourceData(id: resourceId, data: data, synchronous: true)
        }
        return TelegramMediaFile(
            fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: id), partialReference: nil,
            resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil,
            mimeType: "application/x-tgsticker", size: Int64(data.count),
            attributes: [.FileName(fileName: name + ".tgs"), .Animated,
                         .Sticker(displayText: "", packReference: nil, maskData: nil),
                         .ImageSize(size: PixelDimensions(width: 512, height: 512))],
            alternativeRepresentations: []
        )
    }
}

public struct CreatorProfileGift {
    public let key: String
    public let product: ProfileGiftsContext.State.StarGift
    private let record: CreatorGiftLedger.ProfileGift

    public var craftKind: CreatorLocalUpgrade.Kind? {
        guard self.product.canUpgrade, case let .generic(base) = self.product.gift,
              let kind = CreatorLocalUpgrade.kind(for: base.id) else { return nil }
        return kind
    }

    public func removeFromProfile(context: AccountContext) {
        CreatorGiftLedger.removeProfileGift(self.key, accountId: context.account.peerId.id._internalGetInt64Value())
    }

    public func canCraft(with material: CreatorProfileGift) -> Bool {
        guard let kind = self.craftKind else { return false }
        return self.key != material.key && material.craftKind == kind
    }

    public func commitCraft(context: AccountContext, consuming materials: [CreatorProfileGift], result: StarGift.UniqueGift) -> Bool {
        guard materials.allSatisfy({ self.canCraft(with: $0) }), case let .generic(base) = self.product.gift,
              let data = try? JSONEncoder().encode(result) else { return false }
        let accountId = context.account.peerId.id._internalGetInt64Value()
        return CreatorGiftLedger.craftGift(self.key, consuming: materials.map(\.key), result: data, accountId: accountId) { record in
            guard let gift = try? JSONDecoder().decode(StarGift.self, from: record.giftData),
                  case let .generic(saved) = gift else { return false }
            return saved.id == base.id
        }
    }

    private static func messageId(_ record: CreatorGiftLedger.ProfileGift) -> EngineMessage.Id {
        return EngineMessage.Id(
            peerId: EnginePeer.Id(namespace: ._internalFromInt32Value(record.chatPeerNamespace ?? 0), id: ._internalFromInt64Value(record.chatId)),
            namespace: record.namespace,
            id: record.messageId
        )
    }

    public static func observe(context: AccountContext) -> Signal<[CreatorProfileGift], NoError> {
        let accountId = context.account.peerId.id._internalGetInt64Value()
        var catalog: CreatorBearCatalog?
        return CreatorGiftLedger.observe(accountId: accountId)
        |> map { ledger in
            let decoder = JSONDecoder()
            return ledger.profileGifts.compactMap { record in
                guard var gift = try? decoder.decode(StarGift.self, from: record.giftData) else { return nil }
                if let upgraded = CreatorCollectibleGift.savedUpgradeResult(context: context, ledger: ledger, key: record.key) {
                    gift = .unique(upgraded)
                } else if let craftedGift = CreatorCollectibleGift.savedCraftResult(context: context, ledger: ledger, key: record.key) {
                    gift = .unique(craftedGift)
                } else if ledger.upgradedBears.contains(record.key), case let .generic(bear) = gift {
                    if catalog == nil {
                        catalog = CreatorBearCatalog(context: context)
                    }
                    guard let catalog else { return nil }
                    let id = Self.messageId(record)
                    let variant = ledger.bearVariant(for: record.key) ?? Int(id.id.magnitude)
                    gift = .unique(catalog.gift(bear, id: id, variant: variant, crafted: ledger.isCraftedBear(record.key)))
                }
                CreatorBearCatalog.restoreCustomAnimation(context: context, gift: gift)
                let canUpgrade: Bool
                if case let .generic(base) = gift {
                    canUpgrade = CreatorLocalUpgrade.kind(for: base.id) != nil
                } else {
                    canUpgrade = false
                }
                return CreatorProfileGift(key: record.key, product: .init(
                    gift: gift, reference: nil, fromPeer: nil, date: record.date, text: record.caption,
                    entities: record.captionEntities.flatMap { try? JSONDecoder().decode([MessageTextEntity].self, from: $0) },
                    nameHidden: false, savedToProfile: true, pinnedToTop: false, convertStars: nil, canUpgrade: canUpgrade,
                    canExportDate: nil, upgradeStars: nil, transferStars: nil, canTransferDate: nil, canResaleDate: nil,
                    collectionIds: nil, prepaidUpgradeHash: nil, upgradeSeparate: false, dropOriginalDetailsStars: nil,
                    number: nil, isRefunded: false, canCraftAt: nil
                ), record: record)
            }
        }
    }

    public static func hasGifts(context: AccountContext) -> Signal<Bool, NoError> {
        return CreatorGiftLedger.observe(accountId: context.account.peerId.id._internalGetInt64Value())
        |> map { !$0.profileGifts.isEmpty }
        |> distinctUntilChanged
    }

    public func makeScreen(context: AccountContext) -> GiftViewScreen? {
        switch self.product.gift {
        case let .unique(gift):
            if CreatorCustomGiftLibrary.isCustomId(gift.giftId) {
                return GiftViewScreen(context: context, subject: .profileGift(context.account.peerId, self.product))
            }
            let reference = gift.slug.hasPrefix("creator-preview-bear-") ? CreatorBearCatalog.referenceSlug : nil
            return GiftViewScreen(context: context, subject: .uniqueGift(gift, nil), creatorReferenceSlug: reference)
        case .generic:
            return GiftViewScreen(context: context, subject: .profileGift(context.account.peerId, self.product))
        }
    }

    public func craftResult(context: AccountContext, target: String?) -> Signal<StarGift.UniqueGift?, NoError> {
        guard case let .generic(base) = self.product.gift, let kind = self.craftKind else { return .single(nil) }
        if let target {
            return CreatorCollectibleGift.craftTarget(context: context, input: target)
        }
        let variant = kind == .bear ? CreatorBearCatalog.randomVariant() : nil
        return CreatorLocalUpgrade.resolve(context: context, base: base, kind: kind, id: Self.messageId(self.record), bearVariant: variant, crafted: true)
        |> map { $0?.gift }
    }

    public func upgradeScreen(context: AccountContext) -> Signal<GiftViewScreen?, NoError> {
        guard case let .generic(base) = self.product.gift, self.product.canUpgrade,
              let kind = CreatorLocalUpgrade.kind(for: base.id) else {
            return .single(self.makeScreen(context: context))
        }
        let accountId = context.account.peerId.id._internalGetInt64Value()
        let variant = kind == .bear ? CreatorBearCatalog.randomVariant() : nil
        return CreatorLocalUpgrade.resolve(context: context, base: base, kind: kind, id: Self.messageId(self.record), bearVariant: variant)
        |> deliverOnMainQueue
        |> map { resolved in
            guard let resolved, let data = try? JSONEncoder().encode(resolved.gift) else { return nil }
            let result = resolved.gift
            let preview = resolved.preview
            return GiftViewScreen(
                context: context, subject: .upgradePreview(base, preview, self.record.senderName),
                creatorUpgrade: .init(gift: result, previewAttributes: preview, price: kind.price,
                                      transitionFile: kind == .diamond ? CreatorLocalUpgrade.shatterFile(context: context) : nil, commit: {
                    return CreatorGiftLedger.upgradeGift(self.key, result: data, price: kind.price, bearVariant: variant, accountId: accountId)
                }),
                creatorReferenceSlug: kind == .bear ? CreatorBearCatalog.referenceSlug : nil
            )
        }
    }
}
