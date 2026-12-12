import Foundation
import NostrSDK

// MARK: - Shared Publishing & Recipient Utilities

extension AppSession {
  func publishEventAwaitingRelayAcceptance(_ event: NostrEvent) async throws -> String {
    if let publishRelayEventOverride = testingOverrides.publishRelayEvent {
      return try await publishRelayEventOverride(event)
    }
    return try await nostrService.publishEventAwaitingRelayAcceptance(event)
  }

  func sendPayloadAwaitingRelayAcceptance(
    payload: LinkstrPayload,
    recipientPubkeyHexes: [String]
  ) async throws -> SentPayloadReceipt {
    if let sendPayloadOverride = testingOverrides.sendPayload {
      guard !recipientPubkeyHexes.isEmpty else {
        throw NostrServiceError.invalidPubkey
      }
      return try await sendPayloadOverride(payload, recipientPubkeyHexes)
    }
    return try await nostrService.sendAwaitingRelayAcceptance(
      payload: payload,
      toMany: recipientPubkeyHexes
    )
  }

  func localSendReceipt(withRumorEventID rumorEventID: String) -> SentPayloadReceipt {
    SentPayloadReceipt(rumorEventID: rumorEventID, publishedEventIDs: [])
  }

  func normalizedMemberPubkeys(fromNPubs memberNPubs: [String], myPubkey: String) -> [String] {
    var members: [String] = []
    if let normalizedMyPubkey = NostrValueNormalizer.normalizedPubkeyHex(myPubkey) {
      members.append(normalizedMyPubkey)
    }
    for npub in memberNPubs {
      guard
        let memberPubkey = NostrValueNormalizer.normalizedPubkeyHex(
          fromAnyPublicKeyString: npub)
      else { continue }
      members.append(memberPubkey)
    }
    return NostrValueNormalizer.dedupedNormalizedPubkeyHexes(members)
  }

  func activeMemberPubkeys(sessionID: String, ownerPubkey: String) throws -> [String] {
    let members = try messageStore.members(
      sessionID: sessionID,
      ownerPubkey: ownerPubkey,
      activeOnly: true
    ).map(\.memberPubkey)
    return NostrValueNormalizer.dedupedNormalizedPubkeyHexes(members)
  }

  func resolveOutboundRecipients(
    sessionID: String,
    ownerPubkey: String,
    senderPubkey: String
  ) -> [String]? {
    do {
      guard
        try messageStore.isMemberActive(
          sessionID: sessionID,
          ownerPubkey: ownerPubkey,
          memberPubkey: senderPubkey,
          at: .now
        )
      else {
        composeError = "you're no longer a member of this session."
        return nil
      }
      let recipientPubkeys = try activeMemberPubkeys(
        sessionID: sessionID,
        ownerPubkey: ownerPubkey
      )
      guard recipientPubkeys.contains(senderPubkey) else {
        composeError = "you're no longer a member of this session."
        return nil
      }
      return recipientPubkeys
    } catch {
      composeError = error.localizedDescription
      return nil
    }
  }

  func resolveDeletionRecipients(
    sessionID: String,
    ownerPubkey: String,
    senderPubkey: String
  ) -> [String]? {
    do {
      let knownMemberPubkeys = try messageStore.members(
        sessionID: sessionID,
        ownerPubkey: ownerPubkey,
        activeOnly: false
      ).map(\.memberPubkey)
      let recipientPubkeys = NostrValueNormalizer.dedupedNormalizedPubkeyHexes(
        knownMemberPubkeys + [senderPubkey])
      guard recipientPubkeys.contains(senderPubkey) else {
        composeError = "this post is no longer associated with a valid session membership set."
        return nil
      }
      return recipientPubkeys
    } catch {
      composeError = error.localizedDescription
      return nil
    }
  }

}
