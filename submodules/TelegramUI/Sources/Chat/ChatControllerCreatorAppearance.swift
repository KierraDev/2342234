import AccountContext
import ChatTitleView
import LocalizedPeerData
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore

struct CreatorChatAppearance: Equatable {
    let peer: EnginePeer
    let presence: EnginePeer.Presence?
}

extension ChatControllerImpl {
    func observeCreatorAppearance(in location: ChatLocation) {
        self.creatorChatAppearanceDisposable.set(nil)
        self.creatorChatAppearance = nil
        guard case let .peer(chatId) = location, chatId.namespace == Namespaces.Peer.CloudUser,
              chatId != self.context.account.peerId, self.subject == nil else {
            return
        }

        let context = self.context
        self.creatorChatAppearanceDisposable.set((CreatorModeManager.shared.observeSettings(accountId: context.account.peerId.id._internalGetInt64Value())
        |> map { settings -> EnginePeer.Id? in
            guard settings.isActive, settings.targetChatPeerId == chatId.id._internalGetInt64Value(),
                  let id = settings.appearanceProfilePeerId else {
                return nil
            }
            return EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(id))
        }
        |> distinctUntilChanged
        |> mapToSignal { id -> Signal<CreatorChatAppearance?, NoError> in
            guard let id else {
                return .single(nil)
            }
            return context.engine.data.subscribe(
                TelegramEngine.EngineData.Item.Peer.Peer(id: id),
                TelegramEngine.EngineData.Item.Peer.Presence(id: id)
            )
            |> map { peer, presence in
                guard let peer, case .user = peer, !peer.isDeleted else {
                    return nil
                }
                return CreatorChatAppearance(peer: peer, presence: presence)
            }
        }
        |> distinctUntilChanged
        |> deliverOnMainQueue).startStrict(next: { [weak self] appearance in
            guard let self, self.contentData?.chatLocation == location,
                  self.creatorChatAppearance != appearance, let state = self.contentData?.state else {
                return
            }
            self.creatorChatAppearance = appearance
            self.contentDataUpdated(synchronous: false, forceAnimationTransition: .immediate, previousState: state)
        }))
    }

    func creatorDisplayTitle(_ title: ChatTitleContent) -> ChatTitleContent {
        guard let appearance = self.creatorChatAppearance,
              case let .peer(peerData, _, _, _, false, isMuted, _, _, isEnabled) = title else {
            return title
        }
        var presences: [EnginePeer.Id: EngineRawPeerPresence] = [:]
        if let presence = appearance.presence {
            presences[appearance.peer.id] = presence._asPresence()
        }
        let peer = ChatTitleContent.PeerData(
            peerId: appearance.peer.id,
            peer: appearance.peer._asPeer(),
            isContact: true,
            isSavedMessages: false,
            notificationSettings: peerData.notificationSettings,
            peerPresences: presences,
            cachedData: nil
        )
        let name = appearance.peer.displayTitle(strings: self.presentationData.strings, displayOrder: self.presentationData.nameDisplayOrder)
        return .peer(peerView: peer, customTitle: name, customSubtitle: nil, onlineMemberCount: (nil, nil),
                     isScheduledMessages: false, isMuted: isMuted, customMessageCount: nil, hidePeerStatus: false, isEnabled: isEnabled)
    }
}
