import Foundation
import NostrSDK

struct ContactAliasSnapshot: Equatable {
  let owner: String
  let target: String
  let alias: String?

  init(_ contact: ContactEntity) {
    owner = contact.ownerPubkey
    target = contact.targetPubkey
    alias = contact.localAlias
  }
}

extension AppSession {
  @discardableResult
  func addContact(
    npub: String, alias: String,
    timeoutSeconds: TimeInterval = RelayMutationDefaults.timeoutSeconds,
    pollIntervalSeconds: TimeInterval = RelayMutationDefaults.pollIntervalSeconds
  ) async -> Bool {
    await changeContact(
      key: npub, adding: true, alias: contactStore.normalizeAlias(alias),
      timeoutSeconds: timeoutSeconds, pollIntervalSeconds: pollIntervalSeconds
    )
  }

  @discardableResult
  func ensureContact(pubkey: String) async -> Bool {
    await changeContact(key: pubkey, adding: true)
  }

  @discardableResult
  func removeContact(
    _ contact: ContactEntity,
    timeoutSeconds: TimeInterval = RelayMutationDefaults.timeoutSeconds,
    pollIntervalSeconds: TimeInterval = RelayMutationDefaults.pollIntervalSeconds
  ) async -> Bool {
    guard contact.ownerPubkey == identityService.pubkeyHex else {
      composeError = "this contact belongs to a different account."
      return false
    }
    return await changeContact(
      key: contact.targetPubkey, adding: false,
      timeoutSeconds: timeoutSeconds, pollIntervalSeconds: pollIntervalSeconds
    )
  }

  private func changeContact(
    key: String, adding: Bool, alias: String? = nil,
    timeoutSeconds: TimeInterval = RelayMutationDefaults.timeoutSeconds,
    pollIntervalSeconds: TimeInterval = RelayMutationDefaults.pollIntervalSeconds
  ) async -> Bool {
    guard let owner = identityService.pubkeyHex else {
      composeError = "you're signed out. sign in to manage contacts."
      return false
    }
    let target: String
    do {
      target = try contactStore.normalizeFollowTarget(key)
    } catch {
      report(error: error)
      return false
    }
    if adding, target == owner {
      composeError = "you can’t add yourself as a contact."
      return false
    }
    let sourceService = nostrService
    return await contactMutations.run { [self] in
      do {
        try checkMutationContext(ownerPubkey: owner, sourceService: sourceService)
        let isFollowing = try contactStore.contact(ownerPubkey: owner, targetPubkey: target) != nil
        if isFollowing != adding {
          try await prepareRelayMutationIfNeeded(
            timeoutSeconds: timeoutSeconds, pollIntervalSeconds: pollIntervalSeconds
          )
          try checkMutationContext(ownerPubkey: owner, sourceService: sourceService)
          guard try await publishContactChange(owner: owner, target: target, adding: adding, alias: alias)
          else { return false }
        }
        if let alias, try contactStore.contact(ownerPubkey: owner, targetPubkey: target)?.localAlias != alias {
          composeError = "contact synced. review the private alias before saving your change."
          return false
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
  }

  private func publishContactChange(owner: String, target: String, adding: Bool, alias: String?)
    async throws -> Bool
  {
    let sourceService = nostrService
    for _ in 0..<3 {
      let timestamp = try await nextFollowListTimestamp()
      try checkMutationContext(ownerPubkey: owner, sourceService: sourceService)
      var followed = Set(try contactStore.followedPubkeys(ownerPubkey: owner))
      if followed.contains(target) == adding { return true }
      if adding { followed.insert(target) } else { followed.remove(target) }
      let receipt = try await publishFollowListAwaitingRelayAcceptance(
        followedPubkeyHexes: followed.sorted(), createdAt: timestamp
      )
      try checkMutationContext(ownerPubkey: owner, sourceService: sourceService)
      let isCurrentReceipt = latestAppliedFollowListEventID == receipt.eventID
      if !isCurrentReceipt && !shouldApplyFollowList(receipt) { continue }
      let change: PrivatePreference? = adding && alias == nil ? nil : .alias(pubkey: target, name: alias)
      do {
        try applyFollowListState(receipt, aliasChange: change)
        return true
      } catch {
        composeError =
          "contacts updated on relays, but couldn't be saved on this device. reconnect to sync again."
        return false
      }
    }
    composeError = "contacts changed on another device. try again."
    return false
  }

  @discardableResult
  func updateContactAlias(_ original: ContactAliasSnapshot, alias: String) -> Bool {
    guard let owner = identityService.pubkeyHex else {
      composeError = "you're signed out. sign in to manage contacts."
      return false
    }
    guard original.owner == owner else {
      composeError = "this contact belongs to a different account."
      return false
    }
    do {
      guard let current = try contactStore.contact(ownerPubkey: owner, targetPubkey: original.target) else {
        composeError = "this person is no longer in your contacts."
        return false
      }
      guard ContactAliasSnapshot(current) == original else {
        composeError = "this alias changed on another device. review it before saving."
        return false
      }
      try savePrivatePreference(
        .alias(pubkey: original.target, name: contactStore.normalizeAlias(alias)))
      composeError = nil
      return true
    } catch {
      report(error: error)
      return false
    }
  }

  private func nextFollowListTimestamp() async throws -> Int64 {
    try await nextPublicationTimestamp(
      after: latestAppliedFollowListCreatedAt, subject: "contact list",
      publicationOverridden: testingOverrides.publishFollowList != nil)
  }

  func publishFollowListAwaitingRelayAcceptance(
    followedPubkeyHexes: [String], createdAt: Int64? = nil
  ) async throws -> ReceivedFollowList {
    guard let keypair = identityService.keypair else { throw NostrServiceError.missingIdentity }
    let sourceService = nostrService
    let timestamp: Int64
    if let createdAt {
      timestamp = createdAt
    } else {
      timestamp = try await nextFollowListTimestamp()
    }
    try checkMutationContext(ownerPubkey: keypair.publicKey.hex, sourceService: sourceService)
    let retainedTags = try accountStateStore.followListTags(ownerPubkey: keypair.publicKey.hex)
    let desired = Set(followedPubkeyHexes)
    let tags = retainedTags.filter { $0.name != "p" || desired.contains($0.value) }
    let retainedKeys = Set(tags.filter { $0.name == "p" }.map(\.value))
    let newTags = try followedPubkeyHexes.filter { !retainedKeys.contains($0) }.map {
      try PubkeyTag(pubkey: $0).tag
    }
    let allTags = tags + newTags
    let event = try NostrEvent.Builder<NostrEvent>(kind: .followList)
      .createdAt(timestamp).appendTags(contentsOf: allTags).build(signedBy: keypair)
    let eventID: String
    if let publish = testingOverrides.publishFollowList {
      eventID = try await publish(followedPubkeyHexes)
    } else if isRelayPublicationEnabledForCurrentProcess() {
      eventID = try await nostrService.publishEventAwaitingRelayAcceptance(event)
    } else {
      eventID = event.id
    }
    return ReceivedFollowList(
      eventID: eventID, authorPubkey: keypair.publicKey.hex,
      followedPubkeys: followedPubkeyHexes, createdAt: event.createdDate, tags: allTags
    )
  }
}
