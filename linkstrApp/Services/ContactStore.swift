import Foundation
import SwiftData

@MainActor
final class ContactStore {
  private let modelContext: ModelContext

  init(modelContext: ModelContext) {
    self.modelContext = modelContext
  }

  private func fetchContacts(ownerPubkey: String) throws
    -> [ContactEntity]
  {
    let descriptor = FetchDescriptor<ContactEntity>(
      predicate: #Predicate { $0.ownerPubkey == ownerPubkey },
      sortBy: [SortDescriptor(\.createdAt)]
    )
    return try modelContext.fetch(descriptor)
  }

  func clearAllContacts(ownerPubkey: String) throws {
    let contacts = try fetchContacts(ownerPubkey: ownerPubkey)
    contacts.forEach(modelContext.delete)
    try modelContext.save()
  }

  func normalizeFollowTarget(_ input: String) throws -> String {
    if let normalized = NostrValueNormalizer.normalizedPubkeyHex(fromAnyPublicKeyString: input) {
      return normalized
    }
    throw ContactStoreError.invalidContactKey
  }

  func normalizeAlias(_ alias: String) -> String? {
    let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  func contact(ownerPubkey: String, targetPubkey: String) throws -> ContactEntity? {
    var descriptor = FetchDescriptor<ContactEntity>(
      predicate: #Predicate {
        $0.ownerPubkey == ownerPubkey && $0.targetPubkey == targetPubkey
      })
    descriptor.fetchLimit = 1
    return try modelContext.fetch(descriptor).first
  }

  func followedPubkeys(ownerPubkey: String) throws -> [String] {
    let contacts = try fetchContacts(ownerPubkey: ownerPubkey)
    return NostrValueNormalizer.dedupedNormalizedPubkeyHexes(contacts.map(\.targetPubkey))
  }

  @discardableResult
  func replaceFollowedPubkeys(
    ownerPubkey: String,
    pubkeyHexes: [String],
    knownProfiles: [String: KnownProfileSnapshot] = [:],
    save: Bool = true
  ) throws -> [ContactEntity] {
    let normalizedSet = Set(NostrValueNormalizer.dedupedNormalizedPubkeyHexes(pubkeyHexes))

    let existing = try fetchContacts(ownerPubkey: ownerPubkey)
    var existingByPubkey: [String: ContactEntity] = [:]
    existingByPubkey.reserveCapacity(existing.count)
    for contact in existing {
      // Retain the oldest row per pubkey and prune any duplicate rows for correctness.
      if existingByPubkey[contact.targetPubkey] == nil {
        existingByPubkey[contact.targetPubkey] = contact
      } else {
        modelContext.delete(contact)
      }
    }

    var added: [ContactEntity] = []
    for pubkey in normalizedSet where existingByPubkey[pubkey] == nil {
      let contact = try ContactEntity(ownerPubkey: ownerPubkey, targetPubkey: pubkey, alias: nil)
      contact.profileSnapshot = knownProfiles[pubkey]
      modelContext.insert(contact)
      added.append(contact)
    }

    for (pubkey, contact) in existingByPubkey where normalizedSet.contains(pubkey) == false {
      modelContext.delete(contact)
    }

    if save { try modelContext.save() }
    return added
  }

  func updateProfile(
    _ profile: KnownProfileSnapshot, ownerPubkey: String, targetPubkey: String
  ) throws -> KnownProfileSnapshot {
    guard let contact = try contact(ownerPubkey: ownerPubkey, targetPubkey: targetPubkey) else { return profile }
    let previousProfile = contact.profileSnapshot
    if let previousProfile,
      !NostrValueNormalizer.shouldApplyReplaceableEvent(
        currentUpdatedAt: previousProfile.updatedAt,
        currentEventID: previousProfile.eventID,
        incomingUpdatedAt: profile.updatedAt,
        incomingEventID: profile.eventID
      )
    {
      return previousProfile
    }
    contact.profileSnapshot = profile
    do {
      try modelContext.save()
    } catch {
      contact.profileSnapshot = previousProfile
      throw error
    }
    return profile
  }

  func updateAlias(_ contact: ContactEntity, ownerPubkey: String, alias: String?) throws {
    guard contact.ownerPubkey == ownerPubkey else {
      throw ContactStoreError.contactOwnershipMismatch
    }

    let previousEncryptedAlias = contact.encryptedAlias
    try contact.updateAlias(alias)
    do {
      try modelContext.save()
    } catch {
      contact.restoreEncryptedAlias(previousEncryptedAlias)
      throw error
    }
  }

}

private enum ContactStoreError: LocalizedError {
  case invalidContactKey
  case contactOwnershipMismatch

  var errorDescription: String? {
    switch self {
    case .invalidContactKey:
      return "invalid public key (npub)."
    case .contactOwnershipMismatch:
      return "this contact belongs to a different account."
    }
  }
}
