import Foundation

// MARK: - Incoming Message Persistence

extension AppSession {
  func reportIncomingPersistenceError(_ error: Error) {
    nostrService.clearProcessedEventHistory()
    report(error: error)
  }

  func persistIncoming(_ incoming: ReceivedDirectMessage) {
    evaluateInitialHistoricalUnreadPolicyIfNeeded(for: incoming)
    let pending = PendingIncomingMessage(incoming)
    switch reduceIncoming(pending) {
    case .applied:
      removePendingIncomingMessage(eventID: pending.eventID)
      drainPendingIncomingMessagesIfNeeded()
    case .ignored:
      removePendingIncomingMessage(eventID: pending.eventID)
    case .pending:
      enqueuePendingIncomingMessage(pending)
    }
  }

  func reduceIncoming(_ pending: PendingIncomingMessage) -> IncomingPersistenceOutcome {
    switch pending.incoming.payload.kind {
    case .sessionDelete:
      return persistIncomingSessionDelete(pending.incoming)
    case .sessionCreate, .sessionMembers:
      return persistIncomingSessionMembers(pending.incoming)
    case .reaction:
      return persistIncomingReaction(pending.incoming)
    case .noteEdit:
      return persistIncomingNoteEdit(pending.incoming)
    case .root:
      return persistIncomingRootPost(
        pending.incoming,
        transportEventIDs: pending.transportEventIDs
      )
    case .rootDelete:
      return persistIncomingRootDeletion(pending.incoming)
    }
  }

  func enqueuePendingIncomingMessage(_ pending: PendingIncomingMessage) {
    if let index = pendingIncomingMessages.firstIndex(where: { $0.eventID == pending.eventID }) {
      pendingIncomingMessages[index].mergeDuplicate(pending.incoming)
      return
    }
    pendingIncomingMessages.append(pending)
  }

  func removePendingIncomingMessage(eventID: String) {
    pendingIncomingMessages.removeAll { $0.eventID == eventID }
  }

  func discardPendingPostUpdates(sessionID: String, rootID: String) {
    pendingIncomingMessages.removeAll { pending in
      (pending.incoming.payload.kind == .reaction || pending.incoming.payload.kind == .noteEdit)
        && pending.incoming.payload.conversationID.trimmingCharacters(in: .whitespacesAndNewlines)
          == sessionID
        && pending.incoming.payload.rootID.trimmingCharacters(in: .whitespacesAndNewlines) == rootID
    }
  }

  func discardPendingIncomingSessionData(sessionID: String) {
    pendingIncomingMessages.removeAll { pending in
      pending.incoming.payload.conversationID.trimmingCharacters(in: .whitespacesAndNewlines)
        == sessionID
    }
  }

  func discardPendingIncomingSessionDependents(sessionID: String) {
    pendingIncomingMessages.removeAll { pending in
      let payload = pending.incoming.payload
      guard payload.conversationID.trimmingCharacters(in: .whitespacesAndNewlines) == sessionID
      else {
        return false
      }
      return payload.kind != .sessionDelete
    }
  }

  func drainPendingIncomingMessagesIfNeeded() {
    guard !isDrainingPendingIncomingMessages else { return }
    guard !pendingIncomingMessages.isEmpty else { return }

    isDrainingPendingIncomingMessages = true
    defer { isDrainingPendingIncomingMessages = false }

    var madeProgress = true
    while madeProgress {
      madeProgress = false
      // Applying a deletion can remove other queued events. Positions can change mid-pass.
      var finished = Set<String>()
      for pending in pendingIncomingMessages {
        switch reduceIncoming(pending) {
        case .applied:
          madeProgress = true
        case .ignored:
          break
        case .pending:
          continue
        }
        finished.insert(pending.eventID)
      }
      pendingIncomingMessages.removeAll { finished.contains($0.eventID) }
    }
  }

  func resetInitialHistoricalUnreadPolicy() {
    suppressUnreadDuringHistoricalRestore = false
    didEvalHistoricalUnreadPolicy = false
  }

  func finishInitialHistoricalRestore() {
    suppressUnreadDuringHistoricalRestore = false
    didEvalHistoricalUnreadPolicy = true
    drainPendingIncomingMessagesIfNeeded()
  }

  func evaluateInitialHistoricalUnreadPolicyIfNeeded(for incoming: ReceivedDirectMessage) {
    guard incoming.source == .historical else { return }
    guard !didEvalHistoricalUnreadPolicy else { return }
    guard let ownerPubkey = identityService.pubkeyHex else { return }

    do {
      let hasRestoredBackup = try accountStateStore.accountState(ownerPubkey: ownerPubkey)?.hasRestoredBackup ?? false
      suppressUnreadDuringHistoricalRestore =
        try !hasRestoredBackup
        && !messageStore.hasPersistedConversationState(ownerPubkey: ownerPubkey)
    } catch {
      suppressUnreadDuringHistoricalRestore = false
      reportIncomingPersistenceError(error)
    }
    didEvalHistoricalUnreadPolicy = true
  }
}

// MARK: - Incoming Session Handlers

extension AppSession {
  func persistIncomingSessionMembers(_ incoming: ReceivedDirectMessage)
    -> IncomingPersistenceOutcome
  {
    guard let ownerPubkey = identityService.pubkeyHex else { return .ignored }
    guard let validated = validatedSessionMembersInputs(incoming),
      incoming.payload.kind != .sessionCreate || validated.members.contains(ownerPubkey)
    else {
      return .ignored
    }

    do {
      guard try !hasDeletedSession(ownerPubkey: ownerPubkey, sessionID: validated.sessionID) else {
        return .ignored
      }
      let existing = try messageStore.session(
        sessionID: validated.sessionID, ownerPubkey: ownerPubkey)
      if let existing {
        guard existing.createdByPubkey == incoming.senderPubkey else { return .ignored }
        guard
          try messageStore.shouldApplyMemberSnapshot(
            ownerPubkey: ownerPubkey,
            sessionID: validated.sessionID,
            updatedAt: incoming.createdAt,
            eventID: incoming.eventID
          )
        else {
          return .ignored
        }
      } else {
        guard validated.members.contains(ownerPubkey) else { return .ignored }
      }

      guard
        try applySessionSnapshotLocally(
          SessionSnapshotParams(
            ownerPubkey: ownerPubkey,
            sessionID: validated.sessionID,
            createdByPubkey: incoming.senderPubkey,
            sessionName: normalizedSessionName(incoming.payload.sessionName),
            memberPubkeys: validated.members,
            updatedAt: incoming.createdAt,
            eventID: incoming.eventID,
            isArchived: incoming.payload.kind == .sessionCreate ? nil : existing?.isArchived
          )) != nil
      else {
        return .ignored
      }
      return .applied
    } catch {
      reportIncomingPersistenceError(error)
      return .ignored
    }
  }

  func validatedSessionMembersInputs(
    _ incoming: ReceivedDirectMessage
  ) -> ValidatedSessionCreateInputs? {
    let sessionID = incoming.payload.conversationID.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !sessionID.isEmpty else { return nil }
    guard
      let members = incoming.payload.normalizedMemberPubkeys(),
      !members.isEmpty
    else {
      return nil
    }
    guard members.contains(incoming.senderPubkey) else { return nil }
    return ValidatedSessionCreateInputs(sessionID: sessionID, members: members)
  }

  func persistIncomingSessionDelete(_ incoming: ReceivedDirectMessage)
    -> IncomingPersistenceOutcome
  {
    guard let ownerPubkey = identityService.pubkeyHex else { return .ignored }

    let sessionID = incoming.payload.conversationID.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !sessionID.isEmpty else { return .ignored }

    do {
      guard
        let authorityPubkey = try sessionDeletionAuthorityPubkey(
          ownerPubkey: ownerPubkey,
          sessionID: sessionID
        )
      else {
        return .pending
      }
      guard authorityPubkey == incoming.senderPubkey else { return .ignored }

      let didApply = try messageStore.applySessionDeletion(
        ownerPubkey: ownerPubkey,
        sessionID: sessionID,
        deletedByPubkey: incoming.senderPubkey,
        updatedAt: incoming.createdAt,
        eventID: incoming.eventID
      )
      let tombstoneExists = try hasDeletedSession(
        ownerPubkey: ownerPubkey,
        sessionID: sessionID
      )
      let isDeleted = didApply || tombstoneExists
      if isDeleted {
        applySessionDeletionSideEffects(sessionID: sessionID)
        return .applied
      }
      return .ignored
    } catch {
      reportIncomingPersistenceError(error)
      return .ignored
    }
  }

  func applySessionDeletionSideEffects(sessionID: String) {
    discardPendingIncomingSessionDependents(sessionID: sessionID)
    invalidateMemberIntervalCache(sessionID: sessionID)
    if pendingSessionNavigationRequest?.sessionID == sessionID {
      pendingSessionNavigationRequest = nil
    }
    schedulePushStateSync()
  }
}
