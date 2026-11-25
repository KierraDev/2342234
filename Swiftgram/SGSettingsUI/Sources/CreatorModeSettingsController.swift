import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import SGSimpleSettings

public func creatorModeSettingsController(context: AccountContext) -> ViewController {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }

    // Get current account ID
    let accountId = context.account.peerId.id._internalGetInt64Value()

    // Load current settings
    let settings = CreatorModeManager.shared.loadSettings(accountId: accountId)

    let statePromise = ValuePromise(settings, ignoreRepeated: true)
    let stateValue = Atomic(value: settings)
    let updateState: ((CreatorSceneSettings) -> CreatorSceneSettings) -> Void = { f in
        statePromise.set(stateValue.modify { f($0) })
    }

    var presentControllerImpl: ((ViewController, ViewControllerPresentationArguments?) -> Void)?
    var pushControllerImpl: ((ViewController) -> Void)?

    let signal = combineLatest(
        statePromise.get(),
        context.sharedContext.presentationData
    )
    |> map { settings, presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        var entries: [ItemListEntry] = []

        // Header
        entries.append(ItemListSectionHeaderItem(
            presentationData: ItemListPresentationData(presentationData),
            text: "Creator Mode",
            sectionId: 0
        ))

        // Enable toggle
        entries.append(ItemListSwitchItem(
            presentationData: ItemListPresentationData(presentationData),
            title: "Enable Creator Mode",
            value: settings.enabled,
            sectionId: 0,
            style: .blocks,
            updated: { value in
                updateState { current in
                    var updated = current
                    updated.enabled = value
                    try? CreatorModeManager.shared.saveSettings(updated)
                    return updated
                }
            }
        ))

        // Focus mode toggle
        entries.append(ItemListSwitchItem(
            presentationData: ItemListPresentationData(presentationData),
            title: "Focus Mode",
            value: settings.focusModeEnabled,
            enabled: settings.enabled,
            sectionId: 0,
            style: .blocks,
            updated: { value in
                updateState { current in
                    var updated = current
                    updated.focusModeEnabled = value
                    try? CreatorModeManager.shared.saveSettings(updated)
                    return updated
                }
            }
        ))

        // Info text
        entries.append(ItemListTextItem(
            presentationData: ItemListPresentationData(presentationData),
            text: .plain("Creator Mode allows you to stage video recording scenarios with profile overrides and gift commands. Focus Mode hides all chats except the target chat."),
            sectionId: 0
        ))

        // Target chat section
        if settings.enabled {
            entries.append(ItemListSectionHeaderItem(
                presentationData: ItemListPresentationData(presentationData),
                text: "Configuration",
                sectionId: 1
            ))

            // Target chat selection (placeholder)
            let targetChatTitle = settings.targetChatPeerId != nil ? "Chat Selected" : "Select Target Chat"
            entries.append(ItemListDisclosureItem(
                presentationData: ItemListPresentationData(presentationData),
                title: "Target Chat",
                label: targetChatTitle,
                sectionId: 1,
                style: .blocks,
                action: {
                    // TODO: Present chat selection screen
                }
            ))

            // Appearance profile selection (placeholder)
            let profileTitle = settings.appearanceProfilePeerId != nil ? "Profile Selected" : "Select Appearance Profile"
            entries.append(ItemListDisclosureItem(
                presentationData: ItemListPresentationData(presentationData),
                title: "Appearance Profile",
                label: profileTitle,
                sectionId: 1,
                style: .blocks,
                action: {
                    // TODO: Present profile selection screen
                }
            ))

            entries.append(ItemListTextItem(
                presentationData: ItemListPresentationData(presentationData),
                text: .plain("Select the chat where messages will appear to come from the appearance profile instead of the real sender."),
                sectionId: 1
            ))
        }

        // Gift commands section
        entries.append(ItemListSectionHeaderItem(
            presentationData: ItemListPresentationData(presentationData),
            text: "Gift Commands",
            sectionId: 2
        ))

        entries.append(ItemListTextItem(
            presentationData: ItemListPresentationData(presentationData),
            text: .plain("Send messages like 'gift plushpepe 1337' or 'gift plushpepe-1337' to display collectible gift events locally."),
            sectionId: 2
        ))

        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text("Creator Mode"),
            leftNavigationButton: nil,
            rightNavigationButton: nil,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back)
        )

        let listState = ItemListNodeState(
            presentationData: ItemListPresentationData(presentationData),
            entries: entries,
            style: .blocks
        )

        return (controllerState, (listState, ()))
    }

    let controller = ItemListController(context: context, state: signal)

    presentControllerImpl = { [weak controller] c, a in
        controller?.present(c, in: .window(.root), with: a)
    }

    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }

    return controller
}
