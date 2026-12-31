import Foundation
import SwiftSignalKit

public enum CreatorCustomGiftLibrary {
    public struct Gift: Codable, Equatable {
        public let id: Int64
        public let alias: String
        public let title: String
        public let appearance: Appearance?

        public var assetName: String { "creator_custom_\(self.id)_\(self.alias)" }
    }

    public enum Palette: String, CaseIterable, Codable {
        case graphite, ruby, amber, emerald, ocean, violet, blush, silver
        case black, marineBlue, pistachio, indigoDye, hunterGreen, coralRed, tacticalPine, burgundy, moonstone

        private var telegramBackdrop: (name: String, id: Int32, inner: Int32, outer: Int32, pattern: Int32, text: Int32)? {
            switch self {
            case .black: return ("Black", 0, 0x363738, 0x0E0F0F, 0x6C6868, 0x8C8F91)
            case .marineBlue: return ("Marine Blue", 60, 0x4E689C, 0x3B4B7A, 0x010821, 0xBBCBF2)
            case .pistachio: return ("Pistachio", 36, 0x97B07C, 0x5C814C, 0x28471B, 0xD9F2C9)
            case .indigoDye: return ("Indigo Dye", 47, 0x537991, 0x416479, 0x031B29, 0xC2DCEE)
            case .hunterGreen: return ("Hunter Green", 35, 0x8FAE78, 0x4B825B, 0x1C491F, 0xD8F5DE)
            case .coralRed: return ("Coral Red", 25, 0xDA896B, 0xC4654F, 0x891200, 0xFFD9D2)
            case .tacticalPine: return ("Tactical Pine", 61, 0x44826B, 0x2F6369, 0x002624, 0xB7E6D3)
            case .burgundy: return ("Burgundy", 46, 0xA35E66, 0x6D414A, 0x340307, 0xE7BCC0)
            case .moonstone: return ("Moonstone", 33, 0x7EB1B4, 0x588390, 0x164552, 0xDAF5FD)
            default: return nil
            }
        }

        public var displayName: String { self.telegramBackdrop?.name ?? self.rawValue.capitalized }
        public var backdropId: Int32 { self.telegramBackdrop?.id ?? -100 }

        public var colors: (inner: Int32, outer: Int32, pattern: Int32, text: Int32) {
            switch self {
            case .graphite: return (0x41444B, 0x111217, 0x767B87, 0xD6DAE2)
            case .ruby: return (0xAD485D, 0x4D1427, 0xE28799, 0xFFE0E7)
            case .amber: return (0xBA7D34, 0x5C3011, 0xE8B16A, 0xFFE6BE)
            case .emerald: return (0x358469, 0x103B32, 0x75C2A5, 0xD9F9EB)
            case .ocean: return (0x3B74AE, 0x152D58, 0x8AB6E5, 0xE2F2FF)
            case .violet: return (0x775CAC, 0x33244F, 0xAD98DC, 0xF1E8FF)
            case .blush: return (0xA6597D, 0x51263F, 0xE5A0C2, 0xFFE9F4)
            case .silver: return (0x727D8A, 0x303743, 0xAAB4C3, 0xF0F5FF)
            default:
                guard let backdrop = self.telegramBackdrop else { preconditionFailure("Missing backdrop colors") }
                return (backdrop.inner, backdrop.outer, backdrop.pattern, backdrop.text)
            }
        }
    }

    public enum Pattern: String, CaseIterable, Codable {
        case star, snowflake, heart, crown, anchor, lightning, fire, cupcake
        case brokenHeart, vinylRecord, egg, paisley, trinityKnot, coconut, corn, peakedCap, highHeels

        public var displayName: String {
            switch self {
            case .brokenHeart: return "Broken Heart"
            case .vinylRecord: return "Vinyl Record"
            case .trinityKnot: return "Trinity Knot"
            case .peakedCap: return "Peaked Cap"
            case .highHeels: return "High Heels"
            default: return self.rawValue.capitalized
            }
        }

        public var assetName: String {
            switch self {
            case .star: return "creator_bear_astronaut_pattern"
            case .snowflake: return "creator_bear_alpine_pattern"
            case .heart: return "creator_bear_berry_pattern"
            case .crown: return "creator_bear_royal_pattern"
            case .anchor: return "creator_bear_pirate_pattern"
            case .lightning: return "creator_bear_arcade_pattern"
            case .fire: return "creator_heart_pattern_fire"
            case .cupcake: return "creator_heart_pattern_cupcake"
            case .brokenHeart: return "creator_heart_broken_pattern"
            case .vinylRecord: return "creator_heart_pattern_vinyl_record"
            case .egg: return "creator_heart_pattern_egg"
            case .paisley: return "creator_heart_pattern_paisley"
            case .trinityKnot: return "creator_heart_pattern_trinity_knot"
            case .coconut: return "creator_heart_pattern_coconut"
            case .corn: return "creator_heart_pattern_corn"
            case .peakedCap: return "creator_heart_pattern_peaked_cap"
            case .highHeels: return "creator_heart_pattern_high_heels"
            }
        }

        public var mediaId: Int64 {
            return -9_150_000 - Int64(Self.allCases.firstIndex(of: self) ?? 0)
        }
    }

    public struct Appearance: Codable, Equatable {
        public let modelName: String
        public let number: Int32
        public let palette: Palette
        public let pattern: Pattern?
        public let customColor: Int32?

        public init(modelName: String, number: Int32, palette: Palette, pattern: Pattern?, customColor: Int32? = nil) {
            self.modelName = modelName
            self.number = number
            self.palette = palette
            self.pattern = pattern
            self.customColor = customColor
        }

        public var isValid: Bool {
            return !self.modelName.isEmpty && self.modelName.count <= 64 && self.number > 0
        }

        public var colors: (inner: Int32, outer: Int32, pattern: Int32, text: Int32) {
            guard let customColor else { return self.palette.colors }
            func mix(with other: Int32, amount: Double) -> Int32 {
                return [16, 8, 0].reduce(Int32(0)) { result, shift in
                    let channel = Double((customColor >> shift) & 255)
                    let target = Double((other >> shift) & 255)
                    return result | (Int32((channel + (target - channel) * amount).rounded()) << shift)
                }
            }
            return (mix(with: 0, amount: 0.3), mix(with: 0, amount: 0.65),
                    mix(with: 0xFFFFFF, amount: 0.3), mix(with: 0xFFFFFF, amount: 0.78))
        }
    }

    public enum SaveError: Error, Equatable {
        case invalidName
        case duplicateCommand
        case missingGift
        case invalidAppearance
    }

    public static let maxFileSize = 256 * 1024
    public static let maxAnimationJSONSize: UInt32 = 8 * 1024 * 1024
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
    public static func save(accountId: Int64, id: Int64?, alias: String, title: String, animation: Data?, appearance: Appearance?) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let alias = CreatorChatCommand.customAliasFromInput(alias),
              !title.isEmpty, title.count <= 64 else { throw SaveError.invalidName }
        if let appearance {
            guard appearance.isValid else { throw SaveError.invalidAppearance }
        }
        var gifts = try self.load(accountId: accountId)
        guard !gifts.contains(where: { $0.alias == alias && $0.id != id }) else { throw SaveError.duplicateCommand }

        if let id {
            guard let index = gifts.firstIndex(where: { $0.id == id }) else { throw SaveError.missingGift }
            gifts[index] = Gift(id: id, alias: alias, title: title, appearance: appearance)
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
            gifts.append(Gift(id: newId, alias: alias, title: title, appearance: appearance))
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
