import AccountContext
import ChatHistoryEntry
import Foundation
import GiftViewScreen
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore

func creatorGiftKey(_ id: EngineMessage.Id) -> String {
    let key = "\(id.peerId.id._internalGetInt64Value()):\(id.namespace):\(id.id)"
    return id.peerId.namespace == Namespaces.Peer.CloudUser ? key : "\(id.peerId.namespace._internalGetInt32Value()):\(key)"
}

struct CreatorChatGiftState {
    let gifts: [EngineMessage.Id: TelegramMediaActionType]
    let sender: EnginePeer?
    let sourceAuthorId: EnginePeer.Id?
    let outgoingGifts: Set<EngineMessage.Id>

    static var empty: CreatorChatGiftState {
        return CreatorChatGiftState(gifts: [:], sender: nil, sourceAuthorId: nil, outgoingGifts: [])
    }

    func render(_ entry: ChatHistoryEntry) -> ChatHistoryEntry {
        if case let .MessageGroupEntry(groupId, messages, presentationData) = entry {
            return .MessageGroupEntry(groupId, messages.map { message in
                let updated = self.render(.MessageEntry(message.0, presentationData, message.1, message.4, message.2, message.3))
                if case let .MessageEntry(updatedMessage, _, isRead, location, selection, attributes) = updated {
                    return (updatedMessage, isRead, selection, attributes, location)
                }
                return message
            }, presentationData)
        }
        if case let .MessageEntry(message, presentationData, isRead, location, selection, attributes) = entry,
           self.outgoingGifts.contains(message.id), let gift = self.gifts[message.id] {
            var displayAttributes = attributes
            displayAttributes.isCreatorGiftPreview = true
            let displayMessage = message.withUpdatedMedia([TelegramMediaAction(action: gift)]).withUpdatedText("")
            return .MessageEntry(displayMessage, presentationData, isRead, location, selection, displayAttributes)
        }
        guard case let .MessageEntry(message, presentationData, isRead, location, selection, attributes) = entry,
              let sender = self.sender, message.flags.contains(.Incoming),
              let author = message.author.flatMap(EnginePeer.init), author.id == self.sourceAuthorId else {
            return entry
        }
        let displayAuthor = creatorDisplayPeer(sender, retaining: author)._asPeer()
        guard let gift = self.gifts[message.id] else {
            var peers = message.peers
            peers[displayAuthor.id] = displayAuthor
            let displayMessage = message.withUpdatedPeers(peers).withUpdatedAuthor(displayAuthor)
            return .MessageEntry(displayMessage, presentationData, isRead, location, selection, attributes)
        }
        var peers = message.peers
        peers[sender.id] = sender._asPeer()
        if message.id.peerId != author.id {
            peers[displayAuthor.id] = displayAuthor
        }
        let displayMessage = message.withUpdatedPeers(peers)
            .withUpdatedAuthor(message.id.peerId == author.id ? sender._asPeer() : displayAuthor)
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
        guard settings.isActive, settings.matchesTarget(id: chatId.id._internalGetInt64Value(), namespace: chatId.namespace._internalGetInt32Value()),
              let appearanceId = settings.appearanceProfilePeerId else {
            return .single(.empty)
        }

        let accountId = self.context.account.peerId.id._internalGetInt64Value()
        let sourceAuthorId: EnginePeer.Id
        if settings.usesGroupTarget {
            guard let groupSender = settings.groupSenderPeerId, groupSender != accountId else { return .single(.empty) }
            sourceAuthorId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(groupSender))
        } else {
            sourceAuthorId = chatId
        }
        let senderId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(appearanceId))
        var collectibles: [String: (command: CreatorGiftCommand, messages: [(EngineMessage.Id, String?)])] = [:]
        var regularMessages: [(id: EngineMessage.Id, query: String, caption: String?, outgoing: Bool)] = []
        var customMessages: [(id: EngineMessage.Id, alias: String, caption: String?, outgoing: Bool)] = []
        var stars: [EngineMessage.Id: Int64] = [:]
        var dates: [EngineMessage.Id: Int32] = [:]
        var captionEntities: [EngineMessage.Id: [MessageTextEntity]] = [:]
        for entry in view.entries {
            let message = entry.message
            let incoming = message.flags.contains(.Incoming)
            let outgoing = !incoming && message.author?.id == self.context.account.peerId
            guard (incoming && message.author?.id == sourceAuthorId) || outgoing,
                  message.forwardInfo == nil, message.media.allSatisfy({ $0 is TelegramMediaWebpage }),
                  let command = CreatorChatCommand.parse(message.text) else {
                continue
            }
            if outgoing {
                switch command {
                case .custom, .regular, .bear: break
                default: continue
                }
            }
            switch command {
            case let .collectible(command):
                collectibles[command.telegramSlug, default: (command, [])].messages.append((message.id, command.caption))
                captionEntities[message.id] = creatorCaptionEntities(message, caption: command.caption)
            case let .bear(caption):
                regularMessages.append((message.id, "bear", caption, outgoing))
                captionEntities[message.id] = creatorCaptionEntities(message, caption: caption)
            case let .regular(query, caption):
                if let alias = CreatorChatCommand.customAlias(query),
                   CreatorChatCommand.regularGiftId(alias) == nil {
                    customMessages.append((message.id, alias, caption, outgoing))
                }
                regularMessages.append((message.id, query, caption, outgoing))
                captionEntities[message.id] = creatorCaptionEntities(message, caption: caption)
            case let .custom(alias, caption):
                customMessages.append((message.id, alias, caption, outgoing))
                captionEntities[message.id] = creatorCaptionEntities(message, caption: caption)
            case let .stars(count):
                stars[message.id] = count
            }
            dates[message.id] = message.timestamp
        }
        if !stars.isEmpty {
            CreatorGiftLedger.receive(Dictionary(uniqueKeysWithValues: stars.map { (creatorGiftKey($0.key), $0.value) }), accountId: accountId)
        }

        let sender = self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: senderId))
        |> map { $0.map { creatorDisplayPeer($0) } }
        let requests = collectibles.values.map { item in
            self.lookup(item.command)
            |> map { (item.command.telegramSlug, item.messages, $0) }
        }
        let resolved: Signal<[(String, [(EngineMessage.Id, String?)], StarGift.UniqueGift?)], NoError> = requests.isEmpty ? .single([]) : combineLatest(requests)
        let regular: Signal<[StarGift.Gift], NoError>
        if regularMessages.isEmpty {
            regular = .single([])
        } else {
            let payments = self.context.engine.payments
            regular = Signal<[StarGift]?, NoError> { subscriber in
                let disposables = DisposableSet()
                disposables.add(payments.cachedStarGifts().start(next: subscriber.putNext))
                disposables.add(payments.keepStarGiftsUpdated().start())
                return disposables
            }
            |> map { gifts -> [StarGift.Gift] in
                return (gifts ?? []).compactMap { item in
                    guard case let .generic(gift) = item else { return nil }
                    return gift
                }
            }
            |> distinctUntilChanged
        }
        let catalog = regularMessages.isEmpty ? nil : self.bearCatalog

        let custom = customMessages.isEmpty ? .single([]) : CreatorCustomGiftLibrary.observe(accountId: accountId)
        return combineLatest(queue: .mainQueue(), sender, resolved, regular, CreatorGiftLedger.observe(accountId: accountId), custom)
        |> map { sender, resolved, regular, ledger, custom in
            var gifts: [EngineMessage.Id: TelegramMediaActionType] = [:]
            var profileGifts: [CreatorGiftLedger.ProfileGift] = []
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            func save(_ gift: StarGift, id: EngineMessage.Id, caption: String?, isBear: Bool, outgoing: Bool = false) {
                guard let date = dates[id], let data = try? encoder.encode(gift), outgoing || sender != nil else { return }
                profileGifts.append(.init(
                    key: creatorGiftKey(id), chatId: id.peerId.id._internalGetInt64Value(), namespace: id.namespace,
                    messageId: id.id, date: date, senderName: outgoing ? "" : (sender?.compactDisplayTitle ?? ""), caption: caption,
                    captionEntities: captionEntities[id].flatMap { try? encoder.encode($0) },
                    giftData: data, isBear: isBear, chatPeerNamespace: id.peerId.namespace == Namespaces.Peer.CloudUser ? nil : id.peerId.namespace._internalGetInt32Value()
                ))
            }
            for (id, amount) in stars {
                let count = ledger.receivedStars(for: creatorGiftKey(id)) ?? amount
                gifts[id] = .giftStars(currency: "XTR", amount: count, count: count, cryptoCurrency: nil, cryptoAmount: nil, transactionId: nil)
            }
            let decoder = JSONDecoder()
            for (slug, messages, resolvedGift) in resolved {
                for (id, caption) in messages {
                    var previous: StarGift.UniqueGift?
                    if let data = ledger.profileGift(for: creatorGiftKey(id))?.giftData,
                       case let .unique(saved)? = try? decoder.decode(StarGift.self, from: data),
                       saved.slug.lowercased() == slug {
                        previous = saved
                    }
                    guard let gift = resolvedGift ?? previous else { continue }
                    gifts[id] = creatorUniqueGiftAction(gift, caption: caption, entities: captionEntities[id], senderId: senderId)
                    save(.unique(gift), id: id, caption: caption, isBear: false)
                }
            }
            var outgoingGifts = Set<EngineMessage.Id>()
            for (id, query, caption, outgoing) in regularMessages {
                let key = creatorGiftKey(id)
                let giftId = CreatorChatCommand.regularGiftId(query)
                let previous: StarGift.Gift?
                if let data = ledger.profileGift(for: key)?.giftData,
                   case let .generic(saved)? = try? decoder.decode(StarGift.self, from: data),
                   CreatorChatCommand.catalogGiftMatches(query, id: saved.id, title: saved.title, auctionSlug: saved.auctionSlug) {
                    previous = saved
                } else {
                    previous = nil
                }
                let match = regular.first { gift in
                    CreatorChatCommand.catalogGiftMatches(query, id: gift.id, title: gift.title, auctionSlug: gift.auctionSlug)
                }
                guard let gift = match ?? previous ?? giftId.flatMap({ CreatorBearCatalog.archivedGift(context: self.context, id: $0) }) else {
                    continue
                }
                let displaySender = outgoing ? self.context.account.peerId : senderId
                if outgoing { outgoingGifts.insert(id) }
                save(.generic(gift), id: id, caption: caption, isBear: gift.id == CreatorChatCommand.classicBearId, outgoing: outgoing)
                if let upgraded = CreatorCollectibleGift.savedUpgradeResult(context: self.context, ledger: ledger, key: key) {
                    gifts[id] = creatorUniqueGiftAction(upgraded, caption: caption, entities: captionEntities[id], senderId: displaySender)
                } else if let craftedGift = CreatorCollectibleGift.savedCraftResult(context: self.context, ledger: ledger, key: key) {
                    gifts[id] = creatorUniqueGiftAction(craftedGift, caption: caption, entities: captionEntities[id], senderId: displaySender, isCrafted: true)
                } else if ledger.upgradedBears.contains(key), let catalog {
                    let variant = ledger.bearVariant(for: key) ?? Int(id.id.magnitude)
                    let upgraded = catalog.gift(gift, id: id, variant: variant, crafted: ledger.isCraftedBear(key))
                    gifts[id] = creatorUniqueGiftAction(upgraded, caption: caption, entities: captionEntities[id], senderId: displaySender, isCrafted: ledger.isCraftedBear(key))
                } else {
                    gifts[id] = creatorRegularGiftAction(
                        gift, caption: caption, entities: captionEntities[id], senderId: displaySender,
                        canUpgrade: (CreatorLocalUpgrade.kind(for: gift.id) != nil || ledger.outcomeRule(for: gift.id, operation: .upgrade) != nil) && !ledger.isCraftingMaterial(key)
                    )
                }
            }
            var customByAlias: [String: StarGift] = [:]
            for (id, alias, caption, outgoing) in customMessages {
                let gift: StarGift
                if let data = ledger.profileGift(for: creatorGiftKey(id))?.giftData,
                   let saved = try? decoder.decode(StarGift.self, from: data),
                   CreatorBearCatalog.customGift(saved, matches: alias) {
                    CreatorBearCatalog.restoreCustomAnimation(context: self.context, gift: saved)
                    if case let .generic(previous) = saved, previous.price == 0 {
                        gift = .generic(CreatorBearCatalog.customRegularGift(id: previous.id, title: previous.title, file: previous.file))
                    } else {
                        gift = saved
                    }
                } else if let cached = customByAlias[alias] {
                    gift = cached
                } else if let entry = custom.first(where: { $0.alias == alias }),
                          let imported = CreatorBearCatalog.customGift(context: self.context, entry: entry) {
                    customByAlias[alias] = imported
                    gift = imported
                } else {
                    continue
                }
                let displaySender = outgoing ? self.context.account.peerId : senderId
                switch gift {
                case let .generic(gift):
                    let key = creatorGiftKey(id)
                    if let upgraded = CreatorCollectibleGift.savedUpgradeResult(context: self.context, ledger: ledger, key: key) {
                        gifts[id] = creatorUniqueGiftAction(upgraded, caption: caption, entities: captionEntities[id], senderId: displaySender)
                    } else if let crafted = CreatorCollectibleGift.savedCraftResult(context: self.context, ledger: ledger, key: key) {
                        gifts[id] = creatorUniqueGiftAction(crafted, caption: caption, entities: captionEntities[id], senderId: displaySender, isCrafted: true)
                    } else {
                        let canUpgrade = ledger.outcomeRule(for: gift.id, operation: .upgrade) != nil && !ledger.isCraftingMaterial(key)
                        gifts[id] = creatorRegularGiftAction(gift, caption: caption, entities: captionEntities[id], senderId: displaySender, canUpgrade: canUpgrade)
                    }
                case let .unique(gift):
                    gifts[id] = creatorUniqueGiftAction(gift, caption: caption, entities: captionEntities[id], senderId: displaySender)
                }
                if outgoing { outgoingGifts.insert(id) }
                save(gift, id: id, caption: caption, isBear: false, outgoing: outgoing)
            }
            CreatorGiftLedger.saveProfileGifts(profileGifts, accountId: accountId)
            return CreatorChatGiftState(gifts: gifts, sender: sender, sourceAuthorId: sourceAuthorId, outgoingGifts: outgoingGifts)
        }
    }

    private func lookup(_ command: CreatorGiftCommand) -> Signal<StarGift.UniqueGift?, NoError> {
        let slug = command.telegramSlug
        if let cached = self.cache[slug], cached.expiry > Date() {
            return .single(cached.gift)
        }
        let resolved = CreatorCollectibleGift.lookup(context: self.context, command: command)
        |> deliverOnMainQueue
        |> map { [weak self] gift in
            if let self {
                if self.cache.count >= 128 {
                    self.cache.removeAll(keepingCapacity: true)
                }
                self.cache[slug] = CachedGift(gift: gift, expiry: Date().addingTimeInterval(gift == nil ? 30 : 3600))
            }
            return gift
        }
        return .single(nil) |> then(resolved)
    }
}

private func creatorCaptionEntities(_ message: EngineRawMessage, caption: String?) -> [MessageTextEntity]? {
    guard let caption, let range = message.text.range(of: caption, options: [.backwards, .literal]) else {
        return nil
    }
    let captionRange = NSRange(range, in: message.text)
    let entities = message.attributes.compactMap { ($0 as? TextEntitiesMessageAttribute)?.entities }.flatMap { $0 }
    let rebased = entities.compactMap { entity -> MessageTextEntity? in
        let lower = entity.range.lowerBound - captionRange.location
        let upper = entity.range.upperBound - captionRange.location
        guard lower >= 0, upper <= captionRange.length, lower < upper else { return nil }
        return MessageTextEntity(range: lower ..< upper, type: entity.type)
    }
    return rebased.isEmpty ? nil : rebased
}

private func creatorRegularGiftAction(_ gift: StarGift.Gift, caption: String?, entities: [MessageTextEntity]?, senderId: EnginePeer.Id, canUpgrade: Bool) -> TelegramMediaActionType {
    return .starGift(
        gift: .generic(gift), convertStars: nil, text: caption, entities: entities, nameHidden: false,
        savedToProfile: false, converted: false, upgraded: false, canUpgrade: canUpgrade, upgradeStars: nil,
        isRefunded: false, isPrepaidUpgrade: false, upgradeMessageId: nil, peerId: nil, senderId: senderId,
        savedId: nil, prepaidUpgradeHash: nil, giftMessageId: nil, upgradeSeparate: false,
        isAuctionAcquired: false, toPeerId: nil, number: nil
    )
}

private func creatorUniqueGiftAction(_ gift: StarGift.UniqueGift, caption: String?, entities: [MessageTextEntity]?, senderId: EnginePeer.Id, isCrafted: Bool = false) -> TelegramMediaActionType {
    return .starGiftUnique(
        gift: .unique(gift), isUpgrade: false, isTransferred: false, savedToProfile: false,
        canExportDate: nil, transferStars: nil, isRefunded: false, isPrepaidUpgrade: false,
        peerId: nil, senderId: senderId, savedId: nil, resaleAmount: nil, canTransferDate: nil,
        canResaleDate: nil, dropOriginalDetailsStars: nil, assigned: false, fromOffer: false,
        canCraftAt: nil, isCrafted: isCrafted, text: caption, entities: entities, nameHidden: false
    )
}
