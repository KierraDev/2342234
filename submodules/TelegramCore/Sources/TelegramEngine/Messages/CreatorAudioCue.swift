import Foundation
import Postbox
import SwiftSignalKit

public final class CreatorAudioCueMessageAttribute: MessageAttribute {
    public init() {}
    public init(decoder: PostboxDecoder) {}
    public func encode(_ encoder: PostboxEncoder) {}
}

public extension TelegramEngine.Messages {
    func insertCreatorAudioCue(peerId: EnginePeer.Id, command: String, entities: [MessageTextEntity], emoji: TelegramMediaFile?) -> Signal<Bool, NoError> {
        let account = self.account
        guard peerId.namespace == Namespaces.Peer.CloudUser, peerId != account.peerId else { return .single(false) }
        let timestamp = Int32(clamping: Int64(account.network.context.globalTime()))
        return account.postbox.transaction { transaction in
            guard transaction.getPeer(peerId) != nil else { return false }
            if let emoji {
                transaction.storeMediaIfNotPresent(media: emoji)
            }
            var attributes: [MessageAttribute] = [CreatorAudioCueMessageAttribute()]
            if !entities.isEmpty {
                attributes.append(TextEntitiesMessageAttribute(entities: entities))
            }
            let cue = StoreMessage(
                peerId: peerId, namespace: Namespaces.Message.Local, customStableId: nil,
                globallyUniqueId: Int64.random(in: Int64.min ... Int64.max), groupingKey: nil, threadId: nil,
                timestamp: timestamp, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil,
                authorId: peerId, text: command, attributes: attributes, media: []
            )
            return !transaction.addMessages([cue], location: .Random).isEmpty
        }
    }
}
