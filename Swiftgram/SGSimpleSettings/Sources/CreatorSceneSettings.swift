import Foundation

/// Local configuration for Creator Mode staging.
/// Settings are scoped to the currently signed-in Telegram account.
public struct CreatorSceneSettings: Codable, Equatable {
    /// Whether Creator Mode is enabled
    public var enabled: Bool

    /// Current account ID (peerId)
    public var accountId: Int64

    /// The chat with the real sender (A) that will be visually replaced
    public var targetChatPeerId: Int64?
    public var targetChatPeerNamespace: Int32?
    public var groupSenderPeerId: Int64?

    public var usesGroupTarget: Bool {
        return (self.targetChatPeerNamespace ?? 0) != 0
    }

    public func matchesTarget(id: Int64, namespace: Int32) -> Bool {
        return self.targetChatPeerId == id && (self.targetChatPeerNamespace ?? 0) == namespace
    }

    /// The profile (C) whose appearance will be shown instead of A
    public var appearanceProfilePeerId: Int64?

    /// Whether focus mode is enabled (shows only the target chat)
    public var focusModeEnabled: Bool

    public init(
        enabled: Bool = false,
        accountId: Int64,
        targetChatPeerId: Int64? = nil,
        appearanceProfilePeerId: Int64? = nil,
        focusModeEnabled: Bool = false
    ) {
        self.enabled = enabled
        self.accountId = accountId
        self.targetChatPeerId = targetChatPeerId
        self.appearanceProfilePeerId = appearanceProfilePeerId
        self.focusModeEnabled = focusModeEnabled
    }

    /// Whether Creator Mode is active and properly configured
    public var isActive: Bool {
        return enabled && targetChatPeerId != nil && appearanceProfilePeerId != nil && (!usesGroupTarget || groupSenderPeerId != nil)
    }
}

/// Storage manager for Creator Mode settings
public enum CreatorSceneStorage {
    private static let key = "creatorModeSettings.v1"

    /// Load settings for the given account ID
    public static func load(accountId: Int64, defaults: UserDefaults = .standard) -> CreatorSceneSettings? {
        let accountKey = "\(key).\(accountId)"
        guard let data = defaults.data(forKey: accountKey) else { return nil }
        return try? JSONDecoder().decode(CreatorSceneSettings.self, from: data)
    }

    /// Save settings for the current account
    public static func save(_ settings: CreatorSceneSettings, defaults: UserDefaults = .standard) throws {
        let accountKey = "\(key).\(settings.accountId)"
        let data = try JSONEncoder().encode(settings)
        defaults.set(data, forKey: accountKey)
        defaults.synchronize()
    }

    /// Clear settings for the given account
    public static func clear(accountId: Int64, defaults: UserDefaults = .standard) {
        let accountKey = "\(key).\(accountId)"
        defaults.removeObject(forKey: accountKey)
        defaults.synchronize()
    }

    /// Clear all Creator Mode settings
    public static func clearAll(defaults: UserDefaults = .standard) {
        let allKeys = defaults.dictionaryRepresentation().keys
        for accountKey in allKeys where accountKey.hasPrefix("\(key).") {
            defaults.removeObject(forKey: accountKey)
        }
        defaults.synchronize()
    }
}
