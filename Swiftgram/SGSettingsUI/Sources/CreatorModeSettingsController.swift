import AccountContext
import Display
import ItemListUI
import LocalizedPeerData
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
    let updateSettings: ((inout CreatorSceneSettings) -> Void) -> Bool = { update in
        var updated = manager.loadSettings(accountId: accountId)
        update(&updated)
        do {
            try manager.saveSettings(updated)
            settings.set(updated)
            return true
        } catch {
            settings.set(manager.loadSettings(accountId: accountId))
            return false
        }
    }
    var pushController: ((ViewController) -> Void)?
    let arguments = CreatorModeArguments(context: context, setBoolValue: { setting, value in
        _ = updateSettings { updated in
            switch setting {
            case .enabled:
                updated.enabled = value
            case .focus:
                updated.focusModeEnabled = value
            }
        }
    }, openDisclosureLink: { link in
        let isTargetChat = link == .targetChat
        var filter: ChatListNodePeersFilter = [.onlyPrivateChats, .excludeSecretChats, .excludeBots, .doNotSearchMessages]
        if isTargetChat {
            filter.insert(.excludeSavedMessages)
        }
        let selector = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(
            context: context,
            filter: filter,
            hasContactSelector: !isTargetChat,
            hasGlobalSearch: !isTargetChat,
            title: isTargetChat ? "Select Target Chat" : "Select Appearance Profile"
        ))
        selector.peerSelected = { [weak selector] peer, _ in
            guard case let .user(user) = peer, user.botInfo == nil,
                  !isTargetChat || peer.id != context.account.peerId else {
                return
            }
            let peerId = peer.id.id._internalGetInt64Value()
            if updateSettings({ updated in
                if isTargetChat {
                    updated.targetChatPeerId = peerId
                } else {
                    updated.appearanceProfilePeerId = peerId
                }
            }) {
                selector?.dismiss()
            }
        }
        pushController?(selector)
    })

    func observePeer(_ id: Int64?) -> Signal<EnginePeer?, NoError> {
        guard let id else {
            return .single(nil)
        }
        let peerId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(id))
        return context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
    }
    let configuration = settings.get()
    |> mapToSignal { settings in
        combineLatest(observePeer(settings.targetChatPeerId), observePeer(settings.appearanceProfilePeerId))
        |> map { chat, profile in (settings, chat, profile) }
    }
    let signal = combineLatest(configuration, context.sharedContext.presentationData)
    |> map { configuration, presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let (settings, chat, profile) = configuration
        let listPresentationData = ItemListPresentationData(presentationData)
        var entries: [CreatorModeEntry] = [
            .header(id: 0, section: .mode, text: "Creator Mode", badge: nil),
            .toggle(id: 1, section: .mode, settingName: .enabled, value: settings.enabled, text: "Enable Creator Mode", enabled: true),
            .toggle(id: 2, section: .mode, settingName: .focus, value: settings.focusModeEnabled, text: "Focus Mode", enabled: settings.enabled)
        ]
        if settings.enabled {
            let chatName = chat?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
            let profileName = profile?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
            entries.append(.header(id: 3, section: .configuration, text: "Configuration", badge: nil))
            entries.append(.disclosure(id: 4, section: .configuration, link: .targetChat, text: chatName.map { "Target Chat · \($0)" } ?? "Select Target Chat"))
            entries.append(.disclosure(id: 5, section: .configuration, link: .appearanceProfile, text: profileName.map { "Appearance Profile · \($0)" } ?? "Select Appearance Profile"))
        }
        entries.append(.header(id: 6, section: .commands, text: "Gift Commands", badge: nil))
        entries.append(.notice(id: 7, section: .commands, text: "gift low-rider 777 or gift low-rider-777"))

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
    let controller = ItemListController(context: context, state: signal)
    pushController = { [weak controller] selection in
        controller?.push(selection)
    }
    return controller
}
