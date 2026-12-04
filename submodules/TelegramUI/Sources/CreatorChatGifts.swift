import AccountContext
import ChatHistoryEntry
import Foundation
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
        var displayMessage = message.withUpdatedPeers(peers).withUpdatedMedia([TelegramMediaAction(action: gift)]).withUpdatedText("")
        if case .giftStars = gift, sender.id != message.id.peerId {
            displayMessage = displayMessage.withUpdatedAuthor(sender._asPeer())
        }
        return .MessageEntry(displayMessage, presentationData, isRead, location, selection, attributes)
    }
}

final class CreatorChatGiftResolver {
    private struct CachedGift {
        let gift: StarGift.UniqueGift?
        let expiry: Date
    }

    private let context: AccountContext
    private var cachedBearPatterns: [StarGift.UniqueGift.Attribute]?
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
        var bearIds: [EngineMessage.Id] = []
        var stars: [EngineMessage.Id: Int64] = [:]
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
            case .bear:
                bearIds.append(message.id)
            case let .stars(count):
                stars[message.id] = count
            }
        }
        guard !collectibles.isEmpty || !bearIds.isEmpty || !stars.isEmpty else {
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
        if bearIds.isEmpty {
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
        let bearPatterns: Signal<[StarGift.UniqueGift.Attribute], NoError> = bearIds.isEmpty ? .single([]) : self.bearPatterns()

        return combineLatest(sender, resolved, bear, bearPatterns, CreatorGiftLedger.observe(accountId: accountId))
        |> map { sender, resolved, bear, patterns, ledger in
            var gifts: [EngineMessage.Id: TelegramMediaActionType] = [:]
            for (id, amount) in stars {
                let count = ledger.receivedStars(for: creatorGiftKey(id)) ?? amount
                gifts[id] = .giftStars(currency: "XTR", amount: count, count: count, cryptoCurrency: nil, cryptoAmount: nil, transactionId: nil)
            }
            for (messages, gift) in resolved {
                if let gift {
                    for (id, caption) in messages {
                        gifts[id] = creatorUniqueGiftAction(gift, caption: caption, senderId: senderId)
                    }
                }
            }
            if let bear {
                for id in bearIds {
                    if ledger.upgradedBears.contains(creatorGiftKey(id)),
                       let upgraded = creatorUpgradedBear(bear, id: id, patterns: patterns) {
                        gifts[id] = creatorUniqueGiftAction(upgraded, caption: nil, senderId: senderId)
                    } else {
                        gifts[id] = .starGift(
                            gift: .generic(bear), convertStars: nil, text: nil, entities: nil, nameHidden: false,
                            savedToProfile: false, converted: false, upgraded: false, canUpgrade: true, upgradeStars: nil,
                            isRefunded: false, isPrepaidUpgrade: false, upgradeMessageId: nil, peerId: nil, senderId: senderId,
                            savedId: nil, prepaidUpgradeHash: nil, giftMessageId: nil, upgradeSeparate: false,
                            isAuctionAcquired: false, toPeerId: nil, number: nil
                        )
                    }
                }
            }
            return CreatorChatGiftState(gifts: gifts, sender: sender)
        }
    }

    private func bearPatterns() -> Signal<[StarGift.UniqueGift.Attribute], NoError> {
        if let cachedBearPatterns = self.cachedBearPatterns {
            return .single(cachedBearPatterns)
        }
        return .single([])
        |> then(creatorBearPatterns(context: self.context)
        |> deliverOnMainQueue
        |> map { [weak self] patterns in
            if !patterns.isEmpty {
                self?.cachedBearPatterns = patterns
            }
            return patterns
        })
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

private func creatorUniqueGiftAction(_ gift: StarGift.UniqueGift, caption: String?, senderId: EnginePeer.Id) -> TelegramMediaActionType {
    return .starGiftUnique(
        gift: .unique(gift), isUpgrade: false, isTransferred: false, savedToProfile: false,
        canExportDate: nil, transferStars: nil, isRefunded: false, isPrepaidUpgrade: false,
        peerId: nil, senderId: senderId, savedId: nil, resaleAmount: nil, canTransferDate: nil,
        canResaleDate: nil, dropOriginalDetailsStars: nil, assigned: false, fromOffer: false,
        canCraftAt: nil, isCrafted: false, text: caption, entities: nil, nameHidden: false
    )
}

func creatorBearPatterns(context: AccountContext) -> Signal<[StarGift.UniqueGift.Attribute], NoError> {
    let payments = context.engine.payments
    return payments.getUniqueStarGift(slug: "plushpepe-999")
    |> map { Optional($0) }
    |> `catch` { _ -> Signal<StarGift.UniqueGift?, NoError> in .single(nil) }
    |> mapToSignal { source -> Signal<[StarGift.UniqueGift.Attribute], NoError> in
        guard let source else {
            return .single([])
        }
        func patterns(_ attributes: [StarGift.UniqueGift.Attribute]) -> [StarGift.UniqueGift.Attribute] {
            return attributes.compactMap { attribute in
                if case .pattern = attribute { return attribute }
                return nil
            }
        }
        return payments.getStarGiftUpgradeAttributes(giftId: source.giftId)
        |> take(1)
        |> map { attributes in
            let variants = patterns(attributes ?? []).sorted { lhs, rhs in
                if case let .pattern(_, a, _) = lhs, case let .pattern(_, b, _) = rhs {
                    return a.fileId.id < b.fileId.id
                }
                return false
            }
            return variants.isEmpty ? patterns(source.attributes) : variants
        }
    }
}

func creatorUpgradedBear(_ bear: StarGift.Gift, id: EngineMessage.Id, patterns: [StarGift.UniqueGift.Attribute]) -> StarGift.UniqueGift? {
    guard !patterns.isEmpty else {
        return nil
    }
    let palettes: [(String, Int32, Int32, Int32)] = [
        ("Rose", 0xC35782, 0x7C264A, 0xFFA8C9),
        ("Mint", 0x469F80, 0x175741, 0x93E9C0),
        ("Lavender", 0x7867CC, 0x413476, 0xC6BCFF),
        ("Sky", 0x3B8FC6, 0x22547E, 0xA4E2FF),
        ("Amber", 0xBD772F, 0x77431E, 0xFFD188)
    ]
    let seed = Int(id.id.magnitude)
    let variant = seed % palettes.count
    let (name, inner, outer, patternColor) = palettes[variant]
    return StarGift.UniqueGift(
        id: -Int64(seed) - 1, giftId: bear.id, title: bear.title ?? "Teddy Bear", number: Int32(clamping: seed),
        slug: "creator-preview-bear-\(seed)", owner: nil,
        attributes: [
            .model(name: name, file: bear.file, rarity: .permille(200), crafted: false),
            patterns[seed % patterns.count],
            .backdrop(name: name, id: -Int32(variant + 1), innerColor: inner, outerColor: outer,
                      patternColor: patternColor, textColor: 0xFFFFFF, rarity: .permille(200))
        ],
        availability: StarGift.UniqueGift.Availability(issued: 0, total: 0),
        giftAddress: nil, resellAmounts: nil, resellForTonOnly: false, releasedBy: nil,
        valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil, flags: [], themePeerId: nil,
        peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil
    )
}
