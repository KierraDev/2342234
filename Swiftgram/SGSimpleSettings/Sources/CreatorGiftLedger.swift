import Foundation
import SwiftSignalKit

public struct CreatorGiftLedger: Codable, Equatable {
    public private(set) var upgradedBears: Set<String> = []
    private var upgradedBearVariants: [String: Int]?
    private var receivedStars: [String: Int64] = [:]
    private var manualStars: Int64 = 0

    public var balance: Int64 {
        return self.receivedStars.values.reduce(self.manualStars) {
            min(CreatorChatCommand.maximumStars, $0 + $1)
        }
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

    public static func upgradeBear(_ id: String, variant: Int, accountId: Int64) {
        Self.update(accountId: accountId) { ledger in
            var variants = ledger.upgradedBearVariants ?? [:]
            if variants[id] == nil {
                variants[id] = variant
                ledger.upgradedBearVariants = variants
            }
            ledger.upgradedBears.insert(id)
        }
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
