import AccountContext
import Display
import ItemListUI
import SGItemListUI
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData

private enum CreatorModeSection: Int32, SGItemListSection {
    case mode
    case configuration
    case commands
}

private enum CreatorModeToggle: Hashable {
    case enabled
    case focus
}

private enum CreatorModeLink: Hashable {
    case targetChat
    case appearanceProfile
}

private typealias CreatorModeEntry = SGItemListUIEntry<CreatorModeSection, CreatorModeToggle, AnyHashable, AnyHashable, CreatorModeLink, AnyHashable>
private typealias CreatorModeArguments = SGItemListArguments<CreatorModeToggle, AnyHashable, AnyHashable, CreatorModeLink, AnyHashable>

public func creatorModeSettingsController(context: AccountContext) -> ViewController {
    let accountId = context.account.peerId.id._internalGetInt64Value()
    let manager = CreatorModeManager.shared
    let settings = ValuePromise(manager.loadSettings(accountId: accountId), ignoreRepeated: true)
    let arguments = CreatorModeArguments(context: context, setBoolValue: { setting, value in
        var updated = manager.loadSettings(accountId: accountId)
        switch setting {
        case .enabled:
            updated.enabled = value
        case .focus:
            updated.focusModeEnabled = value
        }
        do {
            try manager.saveSettings(updated)
            settings.set(updated)
        } catch {
            settings.set(manager.loadSettings(accountId: accountId))
        }
    })

    let signal = combineLatest(settings.get(), context.sharedContext.presentationData)
    |> map { settings, presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let listPresentationData = ItemListPresentationData(presentationData)
        var entries: [CreatorModeEntry] = [
            .header(id: 0, section: .mode, text: "Creator Mode", badge: nil),
            .toggle(id: 1, section: .mode, settingName: .enabled, value: settings.enabled, text: "Enable Creator Mode", enabled: true),
            .toggle(id: 2, section: .mode, settingName: .focus, value: settings.focusModeEnabled, text: "Focus Mode", enabled: settings.enabled)
        ]
        if settings.enabled {
            entries.append(.header(id: 3, section: .configuration, text: "Configuration", badge: nil))
            entries.append(.disclosure(id: 4, section: .configuration, link: .targetChat, text: settings.targetChatPeerId == nil ? "Select Target Chat" : "Target Chat"))
            entries.append(.disclosure(id: 5, section: .configuration, link: .appearanceProfile, text: settings.appearanceProfilePeerId == nil ? "Select Appearance Profile" : "Appearance Profile"))
        }
        entries.append(.header(id: 6, section: .commands, text: "Gift Commands", badge: nil))
        entries.append(.notice(id: 7, section: .commands, text: "gift plushpepe 1337 or gift plushpepe-1337"))

        let controllerState = ItemListControllerState(
            presentationData: listPresentationData,
            title: .text("Creator Mode"),
            leftNavigationButton: nil,
            rightNavigationButton: nil,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back)
        )
        let listState = ItemListNodeState(presentationData: listPresentationData, entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }
    return ItemListController(context: context, state: signal)
}
