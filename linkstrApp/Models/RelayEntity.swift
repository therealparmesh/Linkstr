import Foundation
import SwiftData

enum RelayHealthStatus: String, Codable, CaseIterable {
  case connected
  case connecting
  case readOnly
  case failed
  case disconnected
}

@Model
final class RelayEntity {
  @Attribute(.unique) var url: String
  var isEnabled: Bool
  // Retain the existing store schema. Live health is scoped to the relay connection.
  private var statusRaw = RelayHealthStatus.disconnected.rawValue
  private var lastError: String?
  var createdAt: Date

  init(
    url: String, isEnabled: Bool = true, createdAt: Date = .now
  ) {
    self.url = url
    self.isEnabled = isEnabled
    self.createdAt = createdAt
  }
}
