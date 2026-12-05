import AccountContext
import Foundation
import SGSimpleSettings
import TelegramCore

struct CreatorBearCatalog {
    static let referenceSlug = "PlushPepe-999"

    private struct Costume {
        let asset: String
        let model: String
        let pattern: String
        let backdrop: String
        let inner: Int32
        let outer: Int32
        let accent: Int32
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
              inner: 0x426F63, outer: 0x16383B, accent: 0xE3D0A0),
        .init(asset: "123", model: "123", pattern: "Palm", backdrop: "Neon Sunset",
              inner: 0x9B5E92, outer: 0x462B65, accent: 0xFFD8B6),
        .init(asset: "grinch", model: "Grinch", pattern: "Snow Flurries", backdrop: "Winter Night",
              inner: 0x343A36, outer: 0x212623, accent: 0xDBE9E4)
    ]

    private struct Variant {
        let model: StarGift.UniqueGift.Attribute
        let pattern: StarGift.UniqueGift.Attribute
        let backdrop: StarGift.UniqueGift.Attribute
    }

    private let variants: [Variant]
    private static let legacyCostumeCount = 6
    private static let holidayCostumeCount = 8
    // Keep an older cached model separate from this set of bundled animations.
    private static let modelRevision: Int64 = 1

    var previewAttributes: [StarGift.UniqueGift.Attribute] {
        return self.variants.flatMap { [$0.model, $0.pattern, $0.backdrop] }
    }

    init?(context: AccountContext) {
        var variants: [Variant] = []
        for (index, costume) in Self.costumes.enumerated() {
            let resourceId = Int64(-8_472_100 - 2 * index)
            let revision = costume.asset == "new_year" ? Self.modelRevision + 7 : Self.modelRevision
            let modelResourceId = resourceId - 1_000 * revision
            let patternResourceId = costume.asset == "new_year" ? modelResourceId - 1 : resourceId - 1
            let modelName = costume.asset == "123" ? costume.asset : "creator_bear_\(costume.asset)_model"
            guard let model = Self.file(context: context, named: modelName, id: modelResourceId),
                  let pattern = Self.file(context: context, named: "creator_bear_\(costume.asset)_pattern", id: patternResourceId) else {
                return nil
            }
            variants.append(Variant(
                model: .model(name: costume.model, file: model, rarity: .permille(167), crafted: false),
                pattern: .pattern(name: costume.pattern, file: pattern, rarity: .permille(167)),
                backdrop: .backdrop(name: costume.backdrop, id: -Int32(index + 1), innerColor: costume.inner,
                                    outerColor: costume.outer, patternColor: costume.accent, textColor: 0xFFFFFF,
                                    rarity: .permille(167))
            ))
        }
        self.variants = variants
    }

    func gift(_ bear: StarGift.Gift, id: EngineMessage.Id, variant: Int) -> StarGift.UniqueGift {
        let count: Int
        let ordinal: Int
        if CreatorGiftLedger.usesGrinchCatalog(variant: variant) {
            count = self.variants.count
            ordinal = (variant - CreatorGiftLedger.grinchCatalogVariantStart) + Self.holidayCostumeCount
        } else if variant < 0 {
            count = Self.holidayCostumeCount
            ordinal = -(variant + 1) + Self.legacyCostumeCount
        } else {
            count = Self.legacyCostumeCount
            ordinal = variant
        }
        let modelIndex = ordinal % count
        let cycle = ordinal / count
        let patternIndex = (modelIndex + cycle % count) % count
        let backdropIndex = (modelIndex + cycle / count % count) % count
        let serial = Int32(clamping: id.id.magnitude)
        return StarGift.UniqueGift(
            id: -Int64(serial) - 1, giftId: bear.id, title: bear.title ?? "Teddy Bear", number: serial,
            slug: "creator-preview-bear-\(serial)", owner: nil,
            attributes: [self.variants[modelIndex].model, self.variants[patternIndex].pattern, self.variants[backdropIndex].backdrop],
            // Snapshot from t.me/nft/PlushPepe-999, used until the live data arrives.
            availability: .init(issued: 2_825, total: 2_861),
            giftAddress: nil, resellAmounts: nil, resellForTonOnly: false, releasedBy: nil,
            valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil, flags: [], themePeerId: nil,
            peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil
        )
    }

    private static func file(context: AccountContext, named name: String, id: Int64) -> TelegramMediaFile? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "tgs"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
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
