import AccountContext
import ChatHistoryEntry
import Foundation
import GiftViewScreen
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore

func creatorGiftKey(_ id: EngineMessage.Id) -> String {
    return "\(id.peerId.id._internalGetInt64Value()):\(id.namespace):\(id.id)"
}

struct CreatorChatGiftState {
    let gifts: [EngineMessage.Id: TelegramMediaActionType]
    let sender: EnginePeer?

    static var empty: CreatorChatGiftState {
        return CreatorChatGiftState(gifts: [:], sender: nil)
    }

    func render(_ entry: ChatHistoryEntry) -> ChatHistoryEntry {
        guard case let .MessageEntry(message, presentationData, isRead, location, selection, attributes) = entry,
              let gift = self.gifts[message.id], let sender = self.sender else {
            return entry
        }
        var peers = message.peers
        peers[sender.id] = sender._asPeer()
        let displayMessage = message.withUpdatedPeers(peers)
            .withUpdatedAuthor(sender._asPeer())
            .withUpdatedMedia([TelegramMediaAction(action: gift)])
            .withUpdatedText("")
        var displayAttributes = attributes
        displayAttributes.isCreatorGiftPreview = true
        return .MessageEntry(displayMessage, presentationData, isRead, location, selection, displayAttributes)
    }
}

final class CreatorChatGiftResolver {
    private struct CachedGift {
        let gift: StarGift.UniqueGift?
        let expiry: Date
    }

    private let context: AccountContext
    private lazy var bearCatalog = CreatorBearCatalog(context: self.context)
    private var cache: [String: CachedGift] = [:]

    init(context: AccountContext) {
        self.context = context
    }

    func resolve(view: EngineRawMessageHistoryView, chatId: EnginePeer.Id, settings: CreatorSceneSettings) -> Signal<CreatorChatGiftState, NoError> {
        guard settings.isActive, settings.targetChatPeerId == chatId.id._internalGetInt64Value(),
              let appearanceId = settings.appearanceProfilePeerId else {
            return .single(.empty)
        }

        let accountId = self.context.account.peerId.id._internalGetInt64Value()
        let senderId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(appearanceId))
        var collectibles: [String: (command: CreatorGiftCommand, messages: [(EngineMessage.Id, String?)])] = [:]
        var bearMessages: [(id: EngineMessage.Id, caption: String?)] = []
        var stars: [EngineMessage.Id: Int64] = [:]
        var dates: [EngineMessage.Id: Int32] = [:]
        for entry in view.entries {
            let message = entry.message
            guard message.flags.contains(.Incoming), message.author?.id == chatId,
                  message.forwardInfo == nil, message.media.isEmpty,
                  let command = CreatorChatCommand.parse(message.text) else {
                continue
            }
            switch command {
            case let .collectible(command):
                collectibles[command.telegramSlug, default: (command, [])].messages.append((message.id, command.caption))
            case let .bear(caption):
                bearMessages.append((message.id, caption))
            case let .stars(count):
                stars[message.id] = count
            }
            dates[message.id] = message.timestamp
        }
        guard !collectibles.isEmpty || !bearMessages.isEmpty || !stars.isEmpty else {
            return .single(.empty)
        }

        if !stars.isEmpty {
            CreatorGiftLedger.receive(Dictionary(uniqueKeysWithValues: stars.map { (creatorGiftKey($0.key), $0.value) }), accountId: accountId)
        }

        let sender = self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: senderId))
        let requests = collectibles.values.map { item in
            self.lookup(item.command)
            |> map { (item.messages, $0) }
        }
        let resolved: Signal<[([(EngineMessage.Id, String?)], StarGift.UniqueGift?)], NoError> = requests.isEmpty ? .single([]) : combineLatest(requests)
        let bear: Signal<StarGift.Gift?, NoError>
        if bearMessages.isEmpty {
            bear = .single(nil)
        } else {
            let payments = self.context.engine.payments
            bear = Signal<[StarGift]?, NoError> { subscriber in
                let disposables = DisposableSet()
                disposables.add(payments.cachedStarGifts().start(next: subscriber.putNext))
                disposables.add(payments.keepStarGiftsUpdated().start())
                return disposables
            }
            |> map { gifts -> StarGift.Gift? in
                for item in gifts ?? [] {
                    if case let .generic(gift) = item, gift.id == 5170233102089322756 {
                        return gift
                    }
                }
                return nil
            }
            |> distinctUntilChanged
        }
        let catalog = bearMessages.isEmpty ? nil : self.bearCatalog

        return combineLatest(queue: .mainQueue(), sender, resolved, bear, CreatorGiftLedger.observe(accountId: accountId))
        |> map { sender, resolved, bear, ledger in
            var gifts: [EngineMessage.Id: TelegramMediaActionType] = [:]
            var profileGifts: [CreatorGiftLedger.ProfileGift] = []
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            func save(_ gift: StarGift, id: EngineMessage.Id, caption: String?, isBear: Bool) {
                guard let sender, let date = dates[id], let data = try? encoder.encode(gift) else { return }
                profileGifts.append(.init(
                    key: creatorGiftKey(id), chatId: id.peerId.id._internalGetInt64Value(), namespace: id.namespace,
                    messageId: id.id, date: date, senderName: sender.compactDisplayTitle, caption: caption,
                    giftData: data, isBear: isBear
                ))
            }
            for (id, amount) in stars {
                let count = ledger.receivedStars(for: creatorGiftKey(id)) ?? amount
                gifts[id] = .giftStars(currency: "XTR", amount: count, count: count, cryptoCurrency: nil, cryptoAmount: nil, transactionId: nil)
            }
            for (messages, gift) in resolved {
                if let gift {
                    for (id, caption) in messages {
                        gifts[id] = creatorUniqueGiftAction(gift, caption: caption, senderId: senderId)
                        save(.unique(gift), id: id, caption: caption, isBear: false)
                    }
                }
            }
            if let bear {
                for (id, caption) in bearMessages {
                    let key = creatorGiftKey(id)
                    save(.generic(bear), id: id, caption: caption, isBear: true)
                    if ledger.upgradedBears.contains(key), let catalog {
                        let variant = ledger.bearVariant(for: key) ?? Int(id.id.magnitude)
                        let upgraded = catalog.gift(bear, id: id, variant: variant, crafted: ledger.isCraftedBear(key))
                        gifts[id] = creatorUniqueGiftAction(upgraded, caption: caption, senderId: senderId, isCrafted: ledger.isCraftedBear(key))
                    } else {
                        gifts[id] = .starGift(
                            gift: .generic(bear), convertStars: nil, text: caption, entities: nil, nameHidden: false,
                            savedToProfile: false, converted: false, upgraded: false,
                            canUpgrade: !ledger.isCraftingMaterial(key), upgradeStars: nil,
                            isRefunded: false, isPrepaidUpgrade: false, upgradeMessageId: nil, peerId: nil, senderId: senderId,
                            savedId: nil, prepaidUpgradeHash: nil, giftMessageId: nil, upgradeSeparate: false,
                            isAuctionAcquired: false, toPeerId: nil, number: nil
                        )
                    }
                }
            }
            CreatorGiftLedger.saveProfileGifts(profileGifts, accountId: accountId)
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

private func creatorUniqueGiftAction(_ gift: StarGift.UniqueGift, caption: String?, senderId: EnginePeer.Id, isCrafted: Bool = false) -> TelegramMediaActionType {
    return .starGiftUnique(
        gift: .unique(gift), isUpgrade: false, isTransferred: false, savedToProfile: false,
        canExportDate: nil, transferStars: nil, isRefunded: false, isPrepaidUpgrade: false,
        peerId: nil, senderId: senderId, savedId: nil, resaleAmount: nil, canTransferDate: nil,
        canResaleDate: nil, dropOriginalDetailsStars: nil, assigned: false, fromOffer: false,
        canCraftAt: nil, isCrafted: isCrafted, text: caption, entities: nil, nameHidden: false
    )
}
