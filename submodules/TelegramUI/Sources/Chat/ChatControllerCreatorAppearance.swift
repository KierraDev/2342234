import AccountContext
import ChatTitleView
import LocalizedPeerData
import PeerInfoScreen
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore

struct CreatorChatAppearance: Equatable {
    let peer: EnginePeer
    let presence: EnginePeer.Presence?
    let bio: String?
}

func creatorDisplayPeer(_ appearance: EnginePeer, retaining realPeer: EnginePeer? = nil) -> EnginePeer {
    guard case let .user(profile) = appearance else { return appearance }
    let flags = profile.flags.subtracting([.requireStars, .requirePremium])
    guard case let .user(real)? = realPeer else { return .user(profile.withUpdatedFlags(flags)) }
    return .user(TelegramUser(
        id: real.id, accessHash: real.accessHash, firstName: profile.firstName, lastName: profile.lastName,
        username: profile.username, phone: nil, photo: profile.photo, botInfo: nil, restrictionInfo: nil,
        flags: flags, emojiStatus: profile.emojiStatus, usernames: profile.usernames, storiesHidden: nil,
        nameColor: profile.nameColor, backgroundEmojiId: profile.backgroundEmojiId, profileColor: profile.profileColor,
        profileBackgroundEmojiId: profile.profileBackgroundEmojiId, subscriberCount: nil,
        verificationIconFileId: profile.verificationIconFileId
    ))
}

extension ChatControllerImpl {
    func openCreatorGroupParticipantProfile(_ peer: EnginePeer, chatId: EnginePeer.Id) -> Bool {
        guard chatId.namespace == Namespaces.Peer.CloudGroup || chatId.namespace == Namespaces.Peer.CloudChannel,
              peer.id.namespace == Namespaces.Peer.CloudUser, !self.presentationInterfaceState.isNotAccessible else { return false }
        let context = self.context
        let accountId = context.account.peerId.id._internalGetInt64Value()
        let settings = CreatorModeManager.shared.loadSettings(accountId: accountId)
        guard settings.isActive, settings.usesGroupTarget,
              settings.matchesTarget(id: chatId.id._internalGetInt64Value(), namespace: chatId.namespace._internalGetInt32Value()),
              settings.groupSenderPeerId == peer.id.id._internalGetInt64Value(),
              let appearanceId = settings.appearanceProfilePeerId else { return false }

        let id = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(appearanceId))
        let _ = context.engine.peers.fetchAndUpdateCachedPeerData(peerId: id).startStandalone()
        self.navigationActionDisposable.set((context.engine.data.get(
            TelegramEngine.EngineData.Item.Peer.Peer(id: id),
            TelegramEngine.EngineData.Item.Peer.CachedData(id: id)
        )
        |> deliverOnMainQueue).startStrict(next: { [weak self] appearance, data in
            guard let self, self.chatLocation.peerId == chatId,
                  CreatorModeManager.shared.loadSettings(accountId: accountId) == settings,
                  let appearance, case .user = appearance, !appearance.isDeleted else { return }
            let controller = PeerInfoScreenImpl(
                context: context, updatedPresentationData: self.updatedPresentationData, peerId: peer.id,
                avatarInitiallyExpanded: false, isOpenedFromChat: true, reactionSourceMessageId: nil,
                callMessages: [], creatorDisplayPeer: creatorDisplayPeer(appearance), creatorBio: (data as? CachedUserData)?.about
            )
            controller.navigationPresentation = .modalInLargeLayout
            self.effectiveNavigationController?.pushViewController(controller)
        }))
        return true
    }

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
            guard settings.isActive, settings.matchesTarget(id: chatId.id._internalGetInt64Value(), namespace: chatId.namespace._internalGetInt32Value()),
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
            let _ = context.engine.peers.fetchAndUpdateCachedPeerData(peerId: id).startStandalone()
            return context.engine.data.subscribe(
                TelegramEngine.EngineData.Item.Peer.Peer(id: id),
                TelegramEngine.EngineData.Item.Peer.Presence(id: chatId),
                TelegramEngine.EngineData.Item.Peer.CachedData(id: id)
            )
            |> map { peer, presence, data in
                guard let peer, case .user = peer, !peer.isDeleted else {
                    return nil
                }
                return CreatorChatAppearance(peer: creatorDisplayPeer(peer), presence: presence, bio: (data as? CachedUserData)?.about)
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
