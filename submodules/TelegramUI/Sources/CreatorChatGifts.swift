import AccountContext
import ChatHistoryEntry
import Foundation
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore

func creatorModeSceneSettings(context: AccountContext) -> Signal<CreatorSceneSettings, NoError> {
    let accountId = context.account.peerId.id._internalGetInt64Value()
    return Signal { subscriber in
        let center = NotificationCenter.default
        let observer = center.addObserver(forName: .creatorModeSettingsChanged, object: nil, queue: .main) { notification in
            if let settings = notification.userInfo?["settings"] as? CreatorSceneSettings, settings.accountId == accountId {
                subscriber.putNext(settings)
            }
        }
        subscriber.putNext(CreatorModeManager.shared.loadSettings(accountId: accountId))
        return ActionDisposable {
            center.removeObserver(observer)
        }
    }
    |> distinctUntilChanged
}

struct CreatorChatGiftState {
    let gifts: [EngineMessage.Id: StarGift.UniqueGift]
    let sender: EnginePeer?

    static var empty: CreatorChatGiftState {
        return CreatorChatGiftState(gifts: [:], sender: nil)
    }

    func render(_ entry: ChatHistoryEntry) -> ChatHistoryEntry {
        guard case let .MessageEntry(message, presentationData, isRead, location, selection, attributes) = entry,
              let gift = self.gifts[message.id], let sender = self.sender else {
            return entry
        }
        let action = TelegramMediaAction(action: .starGiftUnique(
            gift: .unique(gift), isUpgrade: false, isTransferred: false, savedToProfile: false,
            canExportDate: nil, transferStars: nil, isRefunded: false, isPrepaidUpgrade: false,
            peerId: nil, senderId: sender.id, savedId: nil, resaleAmount: nil, canTransferDate: nil,
            canResaleDate: nil, dropOriginalDetailsStars: nil, assigned: false, fromOffer: false,
            canCraftAt: nil, isCrafted: false, text: nil, entities: nil, nameHidden: false
        ))
        var peers = message.peers
        peers[sender.id] = sender._asPeer()
        let displayMessage = message.withUpdatedPeers(peers).withUpdatedMedia([action])
        return .MessageEntry(displayMessage, presentationData, isRead, location, selection, attributes)
    }
}

final class CreatorChatGiftResolver {
    private struct CachedGift {
        let gift: StarGift.UniqueGift?
        let expiry: Date
    }

    private let context: AccountContext
    private var cache: [String: CachedGift] = [:]

    init(context: AccountContext) {
        self.context = context
    }

    func resolve(view: EngineRawMessageHistoryView, chatId: EnginePeer.Id, settings: CreatorSceneSettings) -> Signal<CreatorChatGiftState, NoError> {
        guard settings.isActive, settings.targetChatPeerId == chatId.id._internalGetInt64Value(),
              let appearanceId = settings.appearanceProfilePeerId else {
            return .single(.empty)
        }

        var commandsBySlug: [String: (command: CreatorGiftCommand, ids: [EngineMessage.Id])] = [:]
        for entry in view.entries {
            let message = entry.message
            if message.flags.contains(.Incoming), message.author?.id == chatId,
               message.forwardInfo == nil, message.media.isEmpty, let command = CreatorGiftCommand.parse(message.text) {
                let slug = command.telegramSlug
                commandsBySlug[slug, default: (command, [])].ids.append(message.id)
            }
        }
        guard !commandsBySlug.isEmpty else {
            return .single(.empty)
        }

        let senderId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(appearanceId))
        let sender = self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: senderId))
        let gifts = commandsBySlug.values.map { item in
            self.lookup(item.command)
            |> map { (item.ids, $0) }
        }
        return combineLatest(sender, combineLatest(gifts))
        |> map { sender, resolved in
            var gifts: [EngineMessage.Id: StarGift.UniqueGift] = [:]
            for (ids, gift) in resolved {
                if let gift {
                    for id in ids {
                        gifts[id] = gift
                    }
                }
            }
            return CreatorChatGiftState(gifts: gifts, sender: sender)
        }
    }

    private func lookup(_ command: CreatorGiftCommand) -> Signal<StarGift.UniqueGift?, NoError> {
        let slug = command.telegramSlug
        if let cached = self.cache[slug], cached.expiry > Date() {
            return .single(cached.gift)
        }
        let payments = self.context.engine.payments
        let resolved = payments.getUniqueStarGift(slug: slug)
        |> map { gift -> StarGift.UniqueGift? in
            guard gift.number == Int32(exactly: command.giftNumber), gift.slug.lowercased() == slug else {
                return nil
            }
            return gift
        }
        |> `catch` { _ -> Signal<StarGift.UniqueGift?, NoError> in .single(nil) }
        |> mapToSignal { gift -> Signal<StarGift.UniqueGift?, NoError> in
            guard let gift else {
                return .single(nil)
            }
            if let black = gift.attributes.first(where: isBlackGiftBackdrop) {
                return .single(creatorDisplayGift(gift, backdrop: black))
            }
            return payments.getStarGiftUpgradeAttributes(giftId: gift.giftId)
            |> take(1)
            |> map { attributes in
                creatorDisplayGift(gift, backdrop: attributes?.first(where: isBlackGiftBackdrop))
            }
        }
        return .single(nil)
        |> then(resolved
        |> deliverOnMainQueue
        |> map { [weak self] gift in
            if let self {
                if self.cache.count >= 128 {
                    self.cache.removeAll(keepingCapacity: true)
                }
                self.cache[slug] = CachedGift(gift: gift, expiry: Date().addingTimeInterval(gift == nil ? 30 : 3600))
            }
            return gift
        })
    }
}

private func isBlackGiftBackdrop(_ attribute: StarGift.UniqueGift.Attribute) -> Bool {
    if case let .backdrop(name, _, _, _, _, _, _) = attribute {
        return name.caseInsensitiveCompare("Black") == .orderedSame
    }
    return false
}

private func creatorDisplayGift(_ gift: StarGift.UniqueGift, backdrop: StarGift.UniqueGift.Attribute?) -> StarGift.UniqueGift {
    let attributes = gift.attributes.compactMap { attribute -> StarGift.UniqueGift.Attribute? in
        switch attribute {
        case .backdrop:
            return backdrop ?? attribute
        case .model, .pattern:
            return attribute
        default:
            return nil
        }
    }
    return StarGift.UniqueGift(
        id: gift.id, giftId: gift.giftId, title: gift.title, number: gift.number, slug: gift.slug, owner: nil,
        attributes: attributes, availability: gift.availability, giftAddress: nil, resellAmounts: nil,
        resellForTonOnly: false, releasedBy: nil, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil,
        flags: [], themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil
    )
}
