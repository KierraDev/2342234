import UIKit
import AccountContext
import Display
import ItemListUI
import LocalizedPeerData
import SGItemListUI
import SGSimpleSettings
import SGStrings
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData

private enum CreatorModeSection: Int32, SGItemListSection {
    case mode
    case focus
    case configuration
    case commands
    case stars
    case audio
}

private enum CreatorModeToggle: Hashable {
    case enabled
    case focus
}

private enum CreatorModeLink: Hashable {
    case targetChat
    case groupSender
    case appearanceProfile
    case addStars
    case starsBalance
    case audioScene
    case stopAudioScene
    case customGifts
    case giftRules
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
    var presentAmount: (() -> Void)?
    var presentAudio: (() -> Void)?
    var presentCustomGifts: (() -> Void)?
    var presentGiftRules: (() -> Void)?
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
        if link == .giftRules {
            presentGiftRules?()
            return
        }
        if link == .customGifts {
            presentCustomGifts?()
            return
        }
        if link == .audioScene {
            presentAudio?()
            return
        }
        if link == .stopAudioScene {
            CreatorAudioPlayback.stop(accountId: accountId)
            return
        }
        if link == .starsBalance {
            if let starsContext = context.starsContext {
                pushController?(context.sharedContext.makeStarsTransactionsScreen(context: context, starsContext: starsContext))
            }
            return
        }
        if link == .addStars {
            presentAmount?()
            return
        }
        let isTargetChat = link == .targetChat
        let isGroupSender = link == .groupSender
        let language = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode }
        var filter: ChatListNodePeersFilter = [.excludeSecretChats, .excludeBots, .doNotSearchMessages]
        if isTargetChat {
            filter.formUnion([.excludeSavedMessages, .excludeChannels])
        } else {
            filter.insert(.onlyPrivateChats)
        }
        let selectorTitle = isGroupSender
            ? (language.hasPrefix("ru") ? "Выбрать отправителя в группе" : "Choose the group sender")
            : i18n(isTargetChat ? "CreatorMode.SelectGiftChat" : "CreatorMode.SelectProfile", language)
        let selector = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(
            context: context,
            filter: filter,
            hasContactSelector: !isTargetChat,
            hasGlobalSearch: !isTargetChat,
            title: selectorTitle
        ))
        selector.peerSelected = { [weak selector] peer, _ in
            switch peer {
            case let .user(user):
                guard user.botInfo == nil, (!isTargetChat && !isGroupSender) || peer.id != context.account.peerId else { return }
            case .legacyGroup:
                guard isTargetChat else { return }
            case let .channel(channel):
                guard isTargetChat, case .group = channel.info else { return }
            default:
                return
            }
            let peerId = peer.id.id._internalGetInt64Value()
            if updateSettings({ updated in
                if isTargetChat {
                    let namespace = peer.id.namespace._internalGetInt32Value()
                    if !updated.matchesTarget(id: peerId, namespace: namespace) {
                        updated.groupSenderPeerId = nil
                    }
                    updated.targetChatPeerId = peerId
                    updated.targetChatPeerNamespace = namespace
                } else if isGroupSender {
                    guard updated.usesGroupTarget else { return }
                    updated.groupSenderPeerId = peerId
                } else {
                    updated.appearanceProfilePeerId = peerId
                }
            }) {
                selector?.dismiss()
            }
        }
        pushController?(selector)
    })

    func observePeer(_ id: Int64?, namespace: Int32 = 0) -> Signal<EnginePeer?, NoError> {
        guard let id, (0 ... 2).contains(namespace) else {
            return .single(nil)
        }
        let peerId = EnginePeer.Id(namespace: ._internalFromInt32Value(namespace), id: ._internalFromInt64Value(id))
        return context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
    }
    let configuration = settings.get()
    |> mapToSignal { settings in
        combineLatest(observePeer(settings.targetChatPeerId, namespace: settings.targetChatPeerNamespace ?? 0),
                      observePeer(settings.appearanceProfilePeerId), observePeer(settings.groupSenderPeerId))
        |> map { chat, profile, groupSender in (settings, chat, profile, groupSender) }
    }
    let catalog = Signal<[StarGift]?, NoError> { subscriber in
        let disposables = DisposableSet()
        disposables.add(context.engine.payments.cachedStarGifts().start(next: subscriber.putNext))
        disposables.add(context.engine.payments.keepStarGiftsUpdated().start())
        return disposables
    }
    let signal = combineLatest(configuration, context.sharedContext.presentationData, CreatorGiftLedger.observe(accountId: accountId), catalog)
    |> map { configuration, presentationData, ledger, catalog -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let (settings, chat, profile, groupSender) = configuration
        let listPresentationData = ItemListPresentationData(presentationData)
        let language = presentationData.strings.baseLanguageCode
        let title = i18n("CreatorMode.Title", language)
        var entries: [CreatorModeEntry] = [
            .toggle(id: 1, section: .mode, settingName: .enabled, value: settings.enabled, text: i18n("CreatorMode.Enable", language), enabled: true),
            .header(id: 2, section: .focus, text: i18n("CreatorMode.Focus", language), badge: nil),
            .toggle(id: 3, section: .focus, settingName: .focus, value: settings.focusModeEnabled, text: i18n("CreatorMode.EnableFocus", language), enabled: settings.enabled)
        ]
        if settings.enabled {
            let chatName = chat?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
            let profileName = profile?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
            let senderLabel = language.hasPrefix("ru") ? "Чат для съёмки" : "Filming chat"
            let profileLabel = i18n("CreatorMode.Profile", language)
            entries.append(.disclosure(id: 4, section: .focus, link: .targetChat, text: chatName.map { "\(senderLabel) · \($0)" } ?? senderLabel))
            entries.append(.notice(id: 5, section: .focus, text: i18n("CreatorMode.SenderHelp", language)))
            if settings.usesGroupTarget {
                let name = groupSender?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
                let label = language.hasPrefix("ru") ? "Отправитель в группе" : "Group sender"
                entries.append(.disclosure(id: 6, section: .configuration, link: .groupSender, text: name.map { "\(label) · \($0)" } ?? label))
            }
            entries.append(.disclosure(id: 7, section: .configuration, link: .appearanceProfile, text: profileName.map { "\(profileLabel) · \($0)" } ?? profileLabel))
            let profileHelp = settings.usesGroupTarget
                ? (language.hasPrefix("ru") ? "Подмена применяется к сообщениям выбранного участника в этой группе." : "The appearance applies to the selected member’s messages in this group.")
                : i18n("CreatorMode.ProfileHelp", language)
            entries.append(.notice(id: 8, section: .configuration, text: profileHelp))
        }
        entries.append(.header(id: 9, section: .commands, text: i18n("CreatorMode.Commands", language), badge: nil))
        entries.append(.notice(id: 10, section: .commands, text: i18n("CreatorMode.CommandExamples", language)))
        if settings.enabled {
            var bearCommands = ["gift bear", "gift angelbear", "gift santabear"]
            for item in catalog ?? [] {
                guard case let .generic(gift) = item,
                      CreatorChatCommand.archivedGifts[gift.id] == nil,
                      CreatorChatCommand.isCatalogBear(title: gift.title, stickerText: TelegramMediaFile.Accessor(gift.file).stickerDisplayText) else { continue }
                let command = "gift bear\(gift.id)"
                if let title = gift.title, !title.isEmpty {
                    bearCommands.append("\(title) \u{00B7} \(command)")
                } else {
                    bearCommands.append(command)
                }
            }
            entries.append(.notice(id: 11, section: .commands, text: bearCommands.joined(separator: "\n")))
        }
        entries.append(.disclosure(id: 12, section: .commands, link: .customGifts, text: language.hasPrefix("ru") ? "Свои подарки" : "Custom gifts"))
        entries.append(.disclosure(id: 13, section: .commands, link: .giftRules, text: language.hasPrefix("ru") ? "Крафт и улучшения" : "Crafting and upgrades"))
        if settings.enabled {
            let balanceTitle = "\(i18n("CreatorMode.StarsBalance", language)) · \(ledger.balance) ⭐"
            if context.starsContext != nil {
                entries.append(.disclosure(id: 15, section: .stars, link: .starsBalance, text: balanceTitle))
            } else {
                entries.append(.header(id: 15, section: .stars, text: balanceTitle, badge: nil))
            }
            entries.append(.disclosure(id: 16, section: .stars, link: .addStars, text: i18n("CreatorMode.AddStars", language)))
            let russian = language.hasPrefix("ru")
            if !settings.usesGroupTarget {
                entries.append(.disclosure(id: 18, section: .audio, link: .audioScene, text: russian ? "Подарки под трек" : "Gifts to music"))
            }
            entries.append(.disclosure(id: 19, section: .audio, link: .stopAudioScene, text: russian ? "Остановить сценарий" : "Stop audio scene"))
        }

        let controllerState = ItemListControllerState(
            presentationData: listPresentationData,
            title: .text(title),
            leftNavigationButton: nil,
            rightNavigationButton: nil,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back)
        )
        let listState = ItemListNodeState(presentationData: listPresentationData, entries: entries.sorted(), style: .blocks)
        return (controllerState, (listState, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    presentCustomGifts = { [weak controller] in
        let russian = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
        let screen = CreatorCustomGiftController(accountId: accountId, russian: russian)
        controller?.present(UINavigationController(rootViewController: screen), animated: true)
    }
    presentGiftRules = { [weak controller] in
        let russian = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
        let screen = CreatorGiftRulesController(context: context, russian: russian)
        controller?.present(UINavigationController(rootViewController: screen), animated: true)
    }
    presentAudio = { [weak controller] in
        guard let controller else { return }
        let screen = CreatorAudioSceneController(context: context, openChat: { [weak controller] peer in
            guard let navigation = controller?.navigationController as? NavigationController else { return }
            context.sharedContext.navigateToChatController(NavigateToChatControllerParams(
                navigationController: navigation, context: context, chatLocation: .peer(peer), keepStack: .always
            ))
        })
        controller.present(UINavigationController(rootViewController: screen), animated: true)
    }
    presentAmount = { [weak controller] in
        let strings = context.sharedContext.currentPresentationData.with { $0.strings }
        let title = i18n("CreatorMode.AddStars", strings.baseLanguageCode)
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.keyboardType = .numberPad
            field.placeholder = "100"
        }
        alert.addAction(UIAlertAction(title: strings.Common_Cancel, style: .cancel))
        let add = UIAlertAction(title: strings.Common_OK, style: .default) { [weak alert] _ in
            guard let text = alert?.textFields?.first?.text, let amount = Int64(text) else {
                return
            }
            CreatorGiftLedger.addStars(amount, accountId: accountId)
        }
        add.isEnabled = false
        alert.textFields?.first?.addAction(UIAction { [weak alert, weak add] _ in
            let amount = Int64(alert?.textFields?.first?.text ?? "") ?? 0
            add?.isEnabled = (1 ... CreatorChatCommand.maximumStars).contains(amount)
        }, for: .editingChanged)
        alert.addAction(add)
        controller?.present(alert, animated: true)
    }
    pushController = { [weak controller] selection in
        controller?.push(selection)
    }
    return controller
}
