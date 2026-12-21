import Foundation
import SwiftSignalKit

public enum CreatorCustomGiftLibrary {
    public struct Gift: Codable, Equatable {
        public let id: Int64
        public let alias: String
        public let title: String

        public var assetName: String { "creator_custom_\(self.id)_\(self.alias)" }
    }

    public enum SaveError: Error {
        case invalidName
        case duplicateCommand
        case missingGift
    }

    public static let maxFileSize = 256 * 1024
    private static let ids: ClosedRange<Int64> = (-9_100_000_000_000_000_000) ... (-9_000_000_000_000_000_000)
    private static let changed = Notification.Name("CreatorCustomGiftLibraryChanged")

    public static func isCustomId(_ id: Int64) -> Bool { self.ids.contains(id) }

    public static func observe(accountId: Int64) -> Signal<[Gift], NoError> {
        return Signal { subscriber in
            let observer = NotificationCenter.default.addObserver(forName: Self.changed, object: nil, queue: .main) { notification in
                if notification.object as? Int64 == accountId {
                    subscriber.putNext((try? Self.load(accountId: accountId)) ?? [])
                }
            }
            subscriber.putNext((try? Self.load(accountId: accountId)) ?? [])
            return ActionDisposable { NotificationCenter.default.removeObserver(observer) }
        }
        |> runOn(.mainQueue())
        |> distinctUntilChanged
    }

    public static func load(accountId: Int64) throws -> [Gift] {
        let url = try self.folder(accountId: accountId).appendingPathComponent("library.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([Gift].self, from: Data(contentsOf: url))
    }

    public static func asset(accountId: Int64, id: Int64) -> Data? {
        guard self.isCustomId(id), let url = try? self.assetURL(accountId: accountId, id: id) else { return nil }
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }

    // Mutations are called on the main queue by the library screen.
    public static func save(accountId: Int64, id: Int64?, alias: String, title: String, animation: Data?) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let alias = CreatorChatCommand.customAlias(alias.trimmingCharacters(in: .whitespacesAndNewlines)),
              !title.isEmpty, title.count <= 64 else { throw SaveError.invalidName }
        var gifts = try self.load(accountId: accountId)
        guard !gifts.contains(where: { $0.alias == alias && $0.id != id }) else { throw SaveError.duplicateCommand }

        if let id {
            guard let index = gifts.firstIndex(where: { $0.id == id }) else { throw SaveError.missingGift }
            gifts[index] = Gift(id: id, alias: alias, title: title)
            try self.write(gifts, accountId: accountId)
        } else {
            guard let animation, !animation.isEmpty, animation.count <= self.maxFileSize else { throw SaveError.missingGift }
            var newId = Int64.random(in: self.ids)
            var url = try self.assetURL(accountId: accountId, id: newId)
            while FileManager.default.fileExists(atPath: url.path) {
                newId = Int64.random(in: self.ids)
                url = try self.assetURL(accountId: accountId, id: newId)
            }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try animation.write(to: url, options: .atomic)
            gifts.append(Gift(id: newId, alias: alias, title: title))
            do {
                try self.write(gifts, accountId: accountId)
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw error
            }
        }
    }

    public static func remove(accountId: Int64, id: Int64) throws {
        let gifts = try self.load(accountId: accountId)
        // Keep the animation for messages and profile gifts already created.
        try self.write(gifts.filter { $0.id != id }, accountId: accountId)
    }

    private static func write(_ gifts: [Gift], accountId: Int64) throws {
        let url = try self.folder(accountId: accountId).appendingPathComponent("library.json")
        try JSONEncoder().encode(gifts).write(to: url, options: .atomic)
        NotificationCenter.default.post(name: self.changed, object: accountId)
    }

    private static func folder(accountId: Int64) throws -> URL {
        return try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("CreatorCustomGifts", isDirectory: true)
            .appendingPathComponent(String(accountId), isDirectory: true)
    }

    private static func assetURL(accountId: Int64, id: Int64) throws -> URL {
        return try self.folder(accountId: accountId).appendingPathComponent("\(id).tgs")
    }
}
