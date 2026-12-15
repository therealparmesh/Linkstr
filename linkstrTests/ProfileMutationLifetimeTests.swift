import SwiftData
import XCTest

@testable import linkstr

@MainActor
final class ProfileMutationLifetimeTests: AppSessionTestCase {
  func testReplacedRelayCannotReportLateProfilePublicationFailure() async throws {
    for rejects in [false, true] {
      let started = expectation(description: "profile publication started")
      var release: CheckedContinuation<Void, Never>?
      let (session, container) = try makeSession(
        disableNostrStartup: false, hasConnectedRelays: { true },
        publishRelayEvent: { event in
          await withCheckedContinuation {
            release = $0
            started.fulfill()
          }
          if rejects { throw URLError(.cannotConnectToHost) }
          return event.id
        }
      )
      try session.identityService.createNewIdentity()
      let publication = Task { await session.updateOwnProfileName("obsolete name") }
      await fulfillment(of: [started], timeout: asyncExpectationTimeoutSeconds)
      session.replaceNostrService()
      session.composeError = "current message"
      release?.resume()
      let result = await publication.value

      XCTAssertFalse(result)
      XCTAssertNil(session.currentProfileName)
      XCTAssertEqual(session.composeError, "current message")
      XCTAssertNil(try fetchAccountStates(in: container.mainContext).first?.nostrProfileName)
    }
  }

  func testReplacedRelayWaitCannotOverwriteCurrentProfileError() async throws {
    let relay = ReconnectingRelay()
    var published = false
    let (session, container) = try makeSession(
      disableNostrStartup: false,
      hasConnectedRelays: relay.isConnected,
      publishRelayEvent: { event in
        published = true
        return event.id
      }
    )
    try session.identityService.createNewIdentity()
    container.mainContext.insert(RelayEntity(url: "wss://relay.example.com"))
    try container.mainContext.save()
    let publication = Task {
      await session.updateOwnProfileName("obsolete name", timeoutSeconds: 0.2, pollIntervalSeconds: 0.05)
    }
    await fulfillment(of: [relay.waiting], timeout: asyncExpectationTimeoutSeconds)
    session.replaceNostrService()
    session.composeError = "current message"
    let result = await publication.value

    XCTAssertFalse(result)
    XCTAssertFalse(published)
    XCTAssertEqual(session.composeError, "current message")
  }

  func testProfileRemovalCannotEraseANameReceivedWhileReconnecting() async throws {
    let relay = ReconnectingRelay()
    let (session, container) = try makeSession(
      disableNostrStartup: false,
      hasConnectedRelays: relay.isConnected,
      publishRelayEvent: { event in
        XCTFail("a stale profile removal must never be published")
        return event.id
      })
    try session.identityService.createNewIdentity()
    let owner = try XCTUnwrap(session.identityService.pubkeyHex)
    container.mainContext.insert(RelayEntity(url: "wss://relay.example.invalid"))
    try container.mainContext.save()
    session.persistIncomingProfileMetadata(
      try makeIncomingProfileMetadata(
        eventID: "original", authorPubkey: owner, createdAt: .now.addingTimeInterval(-60), chosenName: "First"))
    let removal = Task { await session.updateOwnProfileName(nil, pollIntervalSeconds: 0.05) }
    await fulfillment(of: [relay.waiting], timeout: asyncExpectationTimeoutSeconds)
    session.persistIncomingProfileMetadata(
      try makeIncomingProfileMetadata(
        eventID: "new", authorPubkey: owner, createdAt: .now, chosenName: "Remote"))
    relay.connected = true
    let saved = await removal.value
    XCTAssertFalse(saved)
    XCTAssertEqual(session.currentProfileName, "Remote")
    XCTAssertEqual(try fetchAccountStates(in: container.mainContext).first?.nostrProfileName, "Remote")
    XCTAssertNotNil(session.takeComposeError())
  }
}
