import AccountContext
import AVFoundation
import Foundation
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore

final class CreatorAudioPlayback {
    struct Emoji {
        let file: TelegramMediaFile
        let text: String
        let pack: StickerPackReference
    }

    struct Plan {
        let peer: EnginePeer
        let cues: [CreatorAudioLine]
        let emoji: [Emoji]
    }

    private static var active: [Int64: CreatorAudioPlayback] = [:]
    private let context: AccountContext
    private let peer: EnginePeer
    private let directory: URL
    private let player: AVAudioPlayer
    private let clip: Range<Double>
    private let cues: [CreatorAudioLine]
    private let emojis: [Emoji]
    private var timer: Foundation.Timer?
    private var next = 0
    private let accountId: Int64

    init(context: AccountContext, peer: EnginePeer, url: URL, directory: URL, clip: Range<Double>, cues: [CreatorAudioLine], emoji: [Emoji]) throws {
        self.context = context
        self.peer = peer
        self.directory = directory
        self.player = try AVAudioPlayer(contentsOf: url)
        self.clip = clip
        self.cues = cues.sorted { $0.time < $1.time }
        self.emojis = emoji
        self.accountId = context.account.peerId.id._internalGetInt64Value()
        self.player.prepareToPlay()
    }

    deinit {
        self.timer?.invalidate()
        try? FileManager.default.removeItem(at: self.directory)
    }

    func start() {
        Self.stop(accountId: self.accountId)
        self.player.currentTime = self.clip.lowerBound
        guard self.player.play() else { return }
        Self.active[self.accountId] = self
        let timer = Foundation.Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in self?.tick() }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        self.tick()
    }

    static func stop(accountId: Int64) {
        guard let session = Self.active.removeValue(forKey: accountId) else { return }
        session.player.stop()
        session.timer?.invalidate()
        session.timer = nil
    }

    private func tick() {
        let settings = CreatorModeManager.shared.loadSettings(accountId: self.accountId)
        guard settings.isActive, settings.matchesTarget(id: self.peer.id.id._internalGetInt64Value(), namespace: self.peer.id.namespace._internalGetInt32Value()),
              self.player.isPlaying else {
            Self.stop(accountId: self.accountId)
            return
        }
        let time = self.player.currentTime
        defer {
            if time >= self.clip.upperBound { Self.stop(accountId: self.accountId) }
        }
        while self.next < self.cues.count && self.cues[self.next].time <= time {
            let cue = self.cues[self.next]
            var command = cue.gift + " " + cue.text
            let emoji = self.emojis.isEmpty ? nil : self.emojis[self.next % self.emojis.count]
            var entities: [MessageTextEntity] = []
            if let emoji {
                let offset = command.utf16.count + 1
                command += " " + emoji.text
                entities.append(MessageTextEntity(range: offset ..< (offset + emoji.text.utf16.count),
                                                  type: .CustomEmoji(stickerPack: emoji.pack, fileId: emoji.file.fileId.id)))
            }
            self.next += 1
            let _ = self.context.engine.messages.insertCreatorAudioCue(peerId: self.peer.id, command: command, entities: entities, emoji: emoji?.file).startStandalone()
        }
    }

    static func prepare(context: AccountContext, peerId: EnginePeer.Id, cues: [CreatorAudioLine], pack: String?) -> Signal<Plan?, NoError> {
        let peer = context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        let catalog = Signal<[StarGift]?, NoError> { subscriber in
            let disposables = DisposableSet()
            disposables.add(context.engine.payments.cachedStarGifts().start(next: subscriber.putNext))
            disposables.add(context.engine.payments.keepStarGiftsUpdated().start())
            return disposables
        }
        |> filter { $0?.isEmpty == false }
        |> timeout(7.0, queue: .mainQueue(), alternate: .single(nil))
        |> take(1)
        return combineLatest(peer, catalog, Self.loadEmoji(context: context, pack: pack))
        |> mapToSignal { peer, catalog, emoji -> Signal<Plan?, NoError> in
            guard let peer, let emoji else { return .single(nil) }
            let gifts = catalog ?? []
            let accountId = context.account.peerId.id._internalGetInt64Value()
            let customAliases = Set(((try? CreatorCustomGiftLibrary.load(accountId: accountId)) ?? []).map(\.alias))
            var resolved: [CreatorAudioLine] = []
            var collectibles: Set<String> = []
            for cue in cues {
                guard let gift = Self.command(cue.gift, catalog: gifts, customAliases: customAliases) else { return .single(nil) }
                var cue = cue
                cue.gift = gift.prefix
                resolved.append(cue)
                if let slug = gift.slug { collectibles.insert(slug) }
            }
            guard !collectibles.isEmpty else { return .single(Plan(peer: peer, cues: resolved, emoji: emoji)) }
            let lookups = collectibles.map { slug in
                context.engine.payments.getUniqueStarGift(slug: slug)
                |> map { _ in true }
                |> `catch` { _ -> Signal<Bool, NoError> in .single(false) }
                |> timeout(8.0, queue: .mainQueue(), alternate: .single(false))
            }
            let plan = Plan(peer: peer, cues: resolved, emoji: emoji)
            return combineLatest(lookups)
            |> map { $0.allSatisfy { $0 } ? plan : nil }
        }
        |> take(1)
    }

    private static func command(_ value: String, catalog: [StarGift], customAliases: Set<String>) -> (prefix: String, slug: String?)? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasPrefix = text.lowercased().hasPrefix("gift ") || text.lowercased().hasPrefix("/gift ")
        let withPrefix = hasPrefix ? text : "gift " + text
        if case let .custom(alias, caption)? = CreatorChatCommand.parse(withPrefix) {
            guard caption == nil, customAliases.contains(alias) else { return nil }
            return ("gift custom " + alias, nil)
        }
        if let command = CreatorGiftCommand.parseCraftTarget(text), command.caption == nil,
           CreatorChatCommand.regularGiftAliases[CreatorChatCommand.regularGiftName(text)] == nil {
            return ("gift " + command.telegramSlug, command.telegramSlug)
        }
        let query = withPrefix.split(maxSplits: 1, whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
        let regular = query.lowercased().hasPrefix("regular ") ? String(query.dropFirst(8)) : query
        let name = CreatorChatCommand.regularGiftName(regular)
        guard !name.isEmpty else { return nil }
        let id = Int64(regular) ?? CreatorChatCommand.regularGiftAliases[name]
        if let id, CreatorChatCommand.archivedGifts[id] != nil {
            return ("gift regular \(id)", nil)
        }
        for item in catalog {
            guard case let .generic(gift) = item else { continue }
            let names = [gift.title, gift.auctionSlug].compactMap { $0 }.map(CreatorChatCommand.regularGiftName)
            if id == gift.id || (id == nil && names.contains(name)) {
                return ("gift regular \(gift.id)", nil)
            }
        }
        return nil
    }

    private static func loadEmoji(context: AccountContext, pack: String?) -> Signal<[Emoji]?, NoError> {
        guard let pack else { return .single([]) }
        let name = pack.split(separator: "/").last.map(String.init) ?? ""
        guard !name.isEmpty, name.utf8.allSatisfy({ (48 ... 57).contains($0) || (65 ... 90).contains($0) || (97 ... 122).contains($0) || $0 == 95 }) else {
            return .single(nil)
        }
        let reference = StickerPackReference.name(name)
        return context.engine.stickers.loadedStickerPack(reference: reference, forceActualized: false)
        |> filter { if case .fetching = $0 { return false }; return true }
        |> map { loaded -> [Emoji]? in
            guard case let .result(_, items, _) = loaded else { return nil }
            let emojis = items.compactMap { item -> Emoji? in
                let file = item.file._parse()
                for attribute in file.attributes {
                    if case let .CustomEmoji(premium, _, text, _) = attribute, premium, !text.isEmpty {
                        return Emoji(file: file, text: text, pack: reference)
                    }
                }
                return nil
            }
            return emojis.isEmpty ? nil : emojis
        }
        |> timeout(7.0, queue: .mainQueue(), alternate: .single(nil))
        |> take(1)
    }
}
