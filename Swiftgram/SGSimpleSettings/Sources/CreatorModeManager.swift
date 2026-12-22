import Foundation
import SwiftSignalKit

/// Manages Creator Mode state and operations
public final class CreatorModeManager {
    public static let shared = CreatorModeManager()

    private var currentSettings: CreatorSceneSettings?
    private let defaults: UserDefaults

    private init() {
        self.defaults = UserDefaults.standard
    }

    /// Load settings for the current account
    public func loadSettings(accountId: Int64) -> CreatorSceneSettings {
        if let cached = currentSettings, cached.accountId == accountId {
            return cached
        }

        let settings = CreatorSceneStorage.load(accountId: accountId, defaults: defaults)
            ?? CreatorSceneSettings(accountId: accountId)
        currentSettings = settings
        return settings
    }

    public func observeSettings(accountId: Int64) -> Signal<CreatorSceneSettings, NoError> {
        return Signal { subscriber in
            let center = NotificationCenter.default
            let observer = center.addObserver(forName: .creatorModeSettingsChanged, object: nil, queue: .main) { notification in
                if let settings = notification.userInfo?["settings"] as? CreatorSceneSettings, settings.accountId == accountId {
                    subscriber.putNext(settings)
                }
            }
            subscriber.putNext(self.loadSettings(accountId: accountId))
            return ActionDisposable {
                center.removeObserver(observer)
            }
        }
        |> runOn(.mainQueue())
        |> distinctUntilChanged
    }

    /// Save current settings
    public func saveSettings(_ settings: CreatorSceneSettings) throws {
        try CreatorSceneStorage.save(settings, defaults: defaults)
        currentSettings = settings

        // Post notification for UI updates
        NotificationCenter.default.post(
            name: .creatorModeSettingsChanged,
            object: nil,
            userInfo: ["settings": settings]
        )
    }

    /// Enable Creator Mode for a specific chat and appearance profile
    public func enable(
        accountId: Int64,
        targetChatPeerId: Int64,
        appearanceProfilePeerId: Int64,
        focusModeEnabled: Bool = false
    ) throws {
        var settings = loadSettings(accountId: accountId)
        settings.enabled = true
        settings.targetChatPeerId = targetChatPeerId
        settings.targetChatPeerNamespace = nil
        settings.groupSenderPeerId = nil
        settings.appearanceProfilePeerId = appearanceProfilePeerId
        settings.focusModeEnabled = focusModeEnabled
        try saveSettings(settings)
    }

    /// Disable Creator Mode
    public func disable(accountId: Int64) throws {
        var settings = loadSettings(accountId: accountId)
        settings.enabled = false
        try saveSettings(settings)
    }

    /// Toggle focus mode
    public func setFocusMode(accountId: Int64, enabled: Bool) throws {
        var settings = loadSettings(accountId: accountId)
        settings.focusModeEnabled = enabled
        try saveSettings(settings)
    }

    /// Check if Creator Mode is active for a specific account
    public func isActive(accountId: Int64) -> Bool {
        return loadSettings(accountId: accountId).isActive
    }

    /// Get the appearance profile peer ID for a given chat, if Creator Mode is active
    public func getAppearanceProfile(accountId: Int64, chatPeerId: Int64) -> Int64? {
        let settings = loadSettings(accountId: accountId)
        guard settings.isActive, settings.matchesTarget(id: chatPeerId, namespace: 0) else {
            return nil
        }
        return settings.appearanceProfilePeerId
    }

    /// Check if a chat should be hidden due to focus mode
    public func shouldHideChat(accountId: Int64, chatPeerId: Int64) -> Bool {
        let settings = loadSettings(accountId: accountId)
        guard settings.isActive, settings.focusModeEnabled else {
            return false
        }
        return chatPeerId != settings.targetChatPeerId
    }

    /// Clear all settings for an account
    public func clearSettings(accountId: Int64) {
        CreatorSceneStorage.clear(accountId: accountId, defaults: defaults)
        if currentSettings?.accountId == accountId {
            currentSettings = nil
        }
    }
}

// MARK: - Notifications

extension Notification.Name {
    public static let creatorModeSettingsChanged = Notification.Name("CreatorModeSettingsChanged")
}
