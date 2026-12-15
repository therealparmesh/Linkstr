import Foundation
import NostrSDK

// MARK: - Reactions

extension AppSession {
  @discardableResult
  func toggleReactionAwaitingRelay(
    emoji: String,
    post: SessionMessageEntity,
    timeoutSeconds: TimeInterval = RelayMutationDefaults.timeoutSeconds,
    pollIntervalSeconds: TimeInterval = RelayMutationDefaults.pollIntervalSeconds
  ) async -> Bool {
    let owner = post.ownerPubkey
    let storageID = post.storageID
    let sourceService = nostrService
    let key = SessionReactionEntity.storageID(
      ownerPubkey: owner, sessionID: post.conversationID, postID: post.rootID,
      emoji: emoji.trimmingCharacters(in: .whitespacesAndNewlines), senderPubkey: owner
    )
    return await reactionMutations.run(key: key) { [self] in
      guard !Task.isCancelled, identityService.pubkeyHex == owner, nostrService === sourceService else { return false }
      return await publishReaction(
        emoji: emoji, storageID: storageID, reactionID: key,
        timeoutSeconds: timeoutSeconds, pollIntervalSeconds: pollIntervalSeconds
      )
    }
  }

  private func publishReaction(
    emoji: String, storageID: String, reactionID: String, timeoutSeconds: TimeInterval,
    pollIntervalSeconds: TimeInterval
  ) async -> Bool {
    guard let owner = identityService.pubkeyHex else { return false }
    let sourceService = nostrService

    do {
      try await prepareRelayMutationIfNeeded(
        timeoutSeconds: timeoutSeconds, pollIntervalSeconds: pollIntervalSeconds
      )
      try checkMutationContext(ownerPubkey: owner, sourceService: sourceService)
      guard let post = try messageStore.message(storageID: storageID),
        let draft = try await makeReactionDraft(emoji: emoji, post: post, reactionID: reactionID)
      else { return false }
      try checkMutationContext(ownerPubkey: owner, sourceService: sourceService)
      guard try messageStore.message(storageID: storageID) != nil else { return false }

      let reactionEventID: String
      let shouldEnqueuePush: Bool
      if isRelayPublicationEnabledForCurrentProcess() {
        reactionEventID = try await sendPayloadAwaitingRelayAcceptance(
          payload: draft.payload,
          recipientPubkeyHexes: draft.recipientPubkeys
        ).rumorEventID
        shouldEnqueuePush = true
      } else {
        reactionEventID = makeLocalEventID()
        shouldEnqueuePush = false
      }
      try checkMutationContext(ownerPubkey: draft.ownerPubkey, sourceService: sourceService)
      guard try messageStore.message(storageID: storageID) != nil else { return false }
      guard try persistReactionState(draft, eventID: reactionEventID) else { return false }
      if shouldEnqueuePush, draft.payload.reactionActive == true {
        schedulePushEnqueue(
          PushEnqueueRequest(
            notificationType: "new_emoji_reaction",
            eventID: reactionEventID,
            conversationID: draft.payload.conversationID,
            recipientPubkeys: draft.recipientPubkeys,
            emoji: draft.payload.emoji,
            postID: draft.payload.rootID
          )
        )
      }
      composeError = nil
      return true
    } catch MutationPreparationError.relayBlocked {
      return false
    } catch {
      reportMutationError(error, ownerPubkey: owner, sourceService: sourceService)
      return false
    }
  }

  private func makeReactionDraft(
    emoji: String, post: SessionMessageEntity, reactionID: String
  ) async throws -> ReactionDraft? {
    let normalizedEmoji = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalizedEmoji.isEmpty else {
      composeError = "pick an emoji reaction."
      return nil
    }
    guard let keypair = identityService.keypair, let ownerPubkey = identityService.pubkeyHex else {
      composeError = "you're signed out. sign in to react."
      return nil
    }
    guard post.ownerPubkey == ownerPubkey else {
      composeError = "this post belongs to a different account."
      return nil
    }

    let existing = try messageStore.reaction(storageID: reactionID)
    let sessionID = post.conversationID
    let rootID = post.rootID
    let nextState = !(existing?.isActive ?? false)
    let sourceService = nostrService
    let timestamp = try await nextPublicationTimestamp(
      after: existing?.updatedAt, subject: "reaction", publicationOverridden: testingOverrides.sendPayload != nil
    )
    try checkMutationContext(ownerPubkey: ownerPubkey, sourceService: sourceService)
    guard
      let recipientPubkeys = resolveOutboundRecipients(
        sessionID: sessionID, ownerPubkey: ownerPubkey, senderPubkey: keypair.publicKey.hex
      )
    else { return nil }
    return ReactionDraft(
      payload: LinkstrPayload(
        conversationID: sessionID, rootID: rootID, kind: .reaction,
        url: nil, note: nil, timestamp: timestamp,
        emoji: normalizedEmoji, reactionActive: nextState
      ),
      ownerPubkey: ownerPubkey,
      senderPubkey: keypair.publicKey.hex,
      recipientPubkeys: recipientPubkeys
    )
  }

  private func persistReactionState(_ draft: ReactionDraft, eventID: String) throws -> Bool {
    guard let isActive = draft.payload.reactionActive else { return false }
    let emoji = draft.payload.emoji?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !emoji.isEmpty else { return false }
    let sessionID = draft.payload.conversationID.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !sessionID.isEmpty else { return false }
    let postID = draft.payload.rootID.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !postID.isEmpty else { return false }

    return try messageStore.upsertReaction(
      UpsertReactionParams(
        ownerPubkey: draft.ownerPubkey,
        sessionID: sessionID,
        postID: postID,
        emoji: emoji,
        senderPubkey: draft.senderPubkey,
        isActive: isActive,
        updatedAt: Date(timeIntervalSince1970: TimeInterval(draft.payload.timestamp)),
        eventID: eventID
      ))
  }
}
