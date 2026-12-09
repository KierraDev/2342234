import Foundation
import SwiftSignalKit

public struct CreatorGiftLedger: Codable, Equatable {
    public struct ProfileGift: Codable, Equatable {
        public let key: String
        public let chatId: Int64
        public let namespace: Int32
        public let messageId: Int32
        public let date: Int32
        public let senderName: String
        public let caption: String?
        public let captionEntities: Data?
        public let giftData: Data
        public let isBear: Bool

        public init(key: String, chatId: Int64, namespace: Int32, messageId: Int32, date: Int32, senderName: String, caption: String?, captionEntities: Data? = nil, giftData: Data, isBear: Bool) {
            self.key = key
            self.chatId = chatId
            self.namespace = namespace
            self.messageId = messageId
            self.date = date
            self.senderName = senderName
            self.caption = caption
            self.captionEntities = captionEntities
            self.giftData = giftData
            self.isBear = isBear
        }
    }

    public private(set) var upgradedBears: Set<String> = []
    private var upgradedBearVariants: [String: Int]?
    private var savedProfileGifts: [String: ProfileGift]?
    private var craftingMaterials: Set<String>?
    private var craftedBears: Set<String>?
    private var craftedGiftData: [String: Data]?
    private var upgradedGiftData: [String: Data]?
    private var spentStars: Int64?
    private var receivedStars: [String: Int64] = [:]
    private var manualStars: Int64 = 0

    public var balance: Int64 {
        let spent = self.spentStars ?? 0
        let limit = CreatorChatCommand.maximumStars + spent
        let credits = self.receivedStars.values.reduce(self.manualStars) { min(limit, $0 + $1) }
        return max(0, credits - spent)
    }

    public func receivedStars(for id: String) -> Int64? {
        return self.receivedStars[id]
    }

    private static let changed = Notification.Name("CreatorGiftLedgerChanged")

    public static func observe(accountId: Int64) -> Signal<CreatorGiftLedger, NoError> {
        return Signal { subscriber in
            let center = NotificationCenter.default
            let observer = center.addObserver(forName: Self.changed, object: nil, queue: .main) { notification in
                if notification.object as? Int64 == accountId {
                    subscriber.putNext(Self.load(accountId: accountId))
                }
            }
            subscriber.putNext(Self.load(accountId: accountId))
            return ActionDisposable { center.removeObserver(observer) }
        }
        |> runOn(.mainQueue())
        |> distinctUntilChanged
    }

    public static func receive(_ amounts: [String: Int64], accountId: Int64) {
        Self.update(accountId: accountId) { ledger in
            ledger.receivedStars.merge(amounts, uniquingKeysWith: { original, _ in original })
        }
    }

    public static func addStars(_ amount: Int64, accountId: Int64) {
        guard (1 ... CreatorChatCommand.maximumStars).contains(amount) else {
            return
        }
        Self.update(accountId: accountId) { ledger in
            ledger.manualStars = min(CreatorChatCommand.maximumStars, ledger.manualStars + amount)
        }
    }

    public func bearVariant(for id: String) -> Int? {
        return self.upgradedBearVariants?[id]
    }

    public var profileGifts: [ProfileGift] {
        return (self.savedProfileGifts ?? [:]).values.filter {
            !self.isCraftingMaterial($0.key)
        }.sorted { ($0.date, $0.key) > ($1.date, $1.key) }
    }

    public func isCraftingMaterial(_ id: String) -> Bool {
        return self.craftingMaterials?.contains(id) == true
    }

    public func isCraftedBear(_ id: String) -> Bool {
        return self.craftedBears?.contains(id) == true
    }

    public func craftedGift(for id: String) -> Data? {
        return self.craftedGiftData?[id]
    }

    public func upgradedGift(for id: String) -> Data? {
        return self.upgradedGiftData?[id]
    }

    public static func upgradeGift(_ id: String, result: Data, price: Int64, bearVariant: Int?, accountId: Int64) -> Bool {
        var committed = false
        Self.update(accountId: accountId) { ledger in
            guard ledger.savedProfileGifts?[id] != nil, !ledger.isCraftingMaterial(id),
                  ledger.craftedGift(for: id) == nil, ledger.upgradedGift(for: id) == nil,
                  !ledger.upgradedBears.contains(id), price >= 0, ledger.balance >= price else { return }
            var upgrades = ledger.upgradedGiftData ?? [:]
            upgrades[id] = result
            ledger.upgradedGiftData = upgrades
            if let bearVariant {
                var variants = ledger.upgradedBearVariants ?? [:]
                variants[id] = bearVariant
                ledger.upgradedBearVariants = variants
            }
            ledger.spentStars = (ledger.spentStars ?? 0) + price
            committed = true
        }
        return committed
    }

    public static func saveProfileGifts(_ gifts: [ProfileGift], accountId: Int64) {
        guard !gifts.isEmpty else { return }
        Self.update(accountId: accountId) { ledger in
            var stored = ledger.savedProfileGifts ?? [:]
            for gift in gifts {
                stored[gift.key] = gift
            }
            ledger.savedProfileGifts = stored
        }
    }

    public static let grinchCatalogVariantStart = Int.min

    public static func usesGrinchCatalog(variant: Int) -> Bool {
        return variant <= Int.min / 2
    }

    public static func nextBearVariant(for id: String, accountId: Int64) -> Int {
        let ledger = Self.load(accountId: accountId)
        if let variant = ledger.bearVariant(for: id) {
            return variant
        }
        let grinchCatalogSelections = ledger.upgradedBearVariants?.values.filter {
            Self.usesGrinchCatalog(variant: $0)
        }.count ?? 0
        return Self.grinchCatalogVariantStart + grinchCatalogSelections
    }

    @discardableResult
    public static func upgradeBear(_ id: String, variant: Int, accountId: Int64) -> Bool {
        var committed = false
        Self.update(accountId: accountId) { ledger in
            guard !ledger.isCraftingMaterial(id) else { return }
            var variants = ledger.upgradedBearVariants ?? [:]
            guard !ledger.upgradedBears.contains(id), variants[id] == nil else { return }
            variants[id] = variant
            ledger.upgradedBearVariants = variants
            ledger.upgradedBears.insert(id)
            committed = true
        }
        return committed
    }

    public static func craftBear(_ id: String, consuming materialId: String, variant: Int, result: Data, accountId: Int64) -> Bool {
        var committed = false
        Self.update(accountId: accountId) { ledger in
            guard id != materialId,
                  ledger.savedProfileGifts?[id]?.isBear == true, ledger.savedProfileGifts?[materialId]?.isBear == true,
                  !ledger.upgradedBears.contains(id), !ledger.upgradedBears.contains(materialId),
                  ledger.upgradedGift(for: id) == nil, ledger.upgradedGift(for: materialId) == nil,
                  !ledger.isCraftingMaterial(id), !ledger.isCraftingMaterial(materialId) else {
                return
            }
            var variants = ledger.upgradedBearVariants ?? [:]
            variants[id] = variant
            ledger.upgradedBearVariants = variants
            ledger.upgradedBears.insert(id)
            var materials = ledger.craftingMaterials ?? []
            materials.insert(materialId)
            ledger.craftingMaterials = materials
            var crafted = ledger.craftedBears ?? []
            crafted.insert(id)
            ledger.craftedBears = crafted
            var results = ledger.craftedGiftData ?? [:]
            results[id] = result
            ledger.craftedGiftData = results
            committed = true
        }
        return committed
    }

    private static func key(_ accountId: Int64) -> String {
        return "CreatorGiftLedger.\(accountId)"
    }

    private static func load(accountId: Int64) -> CreatorGiftLedger {
        guard let data = UserDefaults.standard.data(forKey: Self.key(accountId)),
              let ledger = try? JSONDecoder().decode(Self.self, from: data) else {
            return CreatorGiftLedger()
        }
        return ledger
    }

    // All callers update the account ledger from the main queue.
    private static func update(accountId: Int64, _ edit: (inout CreatorGiftLedger) -> Void) {
        let previous = Self.load(accountId: accountId)
        var ledger = previous
        edit(&ledger)
        guard previous != ledger, let data = try? JSONEncoder().encode(ledger) else {
            return
        }
        UserDefaults.standard.set(data, forKey: Self.key(accountId))
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.changed, object: accountId)
        }
    }
}
