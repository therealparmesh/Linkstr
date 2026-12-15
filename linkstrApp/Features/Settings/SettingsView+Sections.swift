import SwiftUI
import UIKit

extension SettingsView {
  var storageSection: some View {
    LinkstrInsetSection(
      title: "storage",
      footer: storageUsageHint
    ) {
      Button {
        session.clearCachedMedia()
        refreshStorageUsage()
      } label: {
        LinkstrActionButtonLabel(title: "clear downloaded videos")
      }
      .linkstrSecondaryButton()
      .disabled(storageUsage?.hasDownloads == false || isRefreshingStorageUsage)

      Button {
        session.clearCachedMetadata()
        refreshStorageUsage()
      } label: {
        LinkstrActionButtonLabel(title: "clear link previews")
      }
      .linkstrSecondaryButton()
      .disabled(storageUsage?.hasPreviews == false || isRefreshingStorageUsage)
    }
  }

  var storageUsageHint: String? {
    if isRefreshingStorageUsage, storageUsage == nil {
      return "checking local storage…"
    }
    guard let storageUsage else { return "couldn’t check storage. you can still clear the cache." }
    let segments = [
      storageUsageHintSegment(
        label: "downloaded videos",
        clearableBytes: storageUsage.cachedMediaBytes
      ),
      storageUsageHintSegment(
        label: "link previews",
        clearableBytes: storageUsage.previewBytes
      )
    ]
    .compactMap { $0 }
    guard !segments.isEmpty else {
      return storageUsage.hasPreviews || storageUsage.hasDownloads
        ? "you can clear saved titles and file references." : "nothing to clear right now."
    }
    return segments.joined(separator: ". ") + "."
  }

  func storageUsageHintSegment(label: String, clearableBytes: Int64?) -> String? {
    guard let clearableBytes else { return nil }
    guard clearableBytes > 0 else { return nil }
    let size = ByteCountFormatter.string(
      fromByteCount: clearableBytes,
      countStyle: .file
    ).lowercased()
    return "clearing \(label) would free ~\(size)"
  }

  var identitySection: some View {
    LinkstrInsetSection(title: "identity") {
      if session.identityService.keypair != nil {
        LinkstrAdaptiveButtonRow {
          Button {
            if isNsecVisible {
              hideSensitiveIdentityContent()
            } else {
              revealedNsec = (try? session.identityService.revealNsec()) ?? ""
              isNsecVisible = true
            }
          } label: {
            LinkstrActionButtonLabel(
              title: isNsecVisible ? "hide secret key" : "reveal secret key",
              systemImage: "key.fill"
            )
          }
          .linkstrCautionButton()

          if isNsecVisible {
            Button {
              guard !revealedNsec.isEmpty else { return }
              UIPasteboard.general.copySecretKey(revealedNsec)
              LinkstrToast.showSuccess("key copied for 1 minute")
            } label: {
              LinkstrActionButtonLabel(title: "copy secret key", systemImage: "doc.on.doc")
            }
            .linkstrCautionButton()
            .disabled(revealedNsec.isEmpty)
          }
        }

        if isNsecVisible {
          Text(revealedNsec.isEmpty ? "couldn’t reveal the secret key." : revealedNsec)
            .typesettingLanguage(.init(languageCode: .unavailable))
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(LinkstrTheme.font(.footnote))
            .foregroundStyle(LinkstrTheme.textSecondary)
            .textSelection(.enabled)
            .privacySensitive()
            .linkstrInputField()
        }

        Button {
          isPresentingLogoutOptions = true
        } label: {
          LinkstrActionButtonLabel(
            title: "log out",
            systemImage: "rectangle.portrait.and.arrow.right"
          )
        }
        .linkstrSecondaryButton()

        Button(role: .destructive) {
          isPresentingDeleteAccountConfirm = true
        } label: {
          LinkstrActionButtonLabel(
            title: isDeletingAccount ? "deleting account…" : "delete account",
            systemImage: "person.crop.circle.badge.xmark"
          )
        }
        .linkstrDestructiveButton(prominent: true)
        .disabled(isDeletingAccount || session.isUsingRecoveryStore)
        if session.isUsingRecoveryStore {
          Text("restart with local storage available to delete your account or clear local data.")
            .font(LinkstrTheme.font(.footnote))
            .foregroundStyle(LinkstrTheme.amber)
        }
      } else {
        Text("no account found. sign in with a secret key (nsec) or create one.")
          .font(LinkstrTheme.font(.footnote))
          .foregroundStyle(LinkstrTheme.textSecondary)
      }
    }
  }

  var relaySummary: String {
    let enabled = session.configuredRelays.filter(\.isEnabled)
    switch session.relayConnectivityState(for: enabled) {
    case .online: return "\(enabled.count { session.relayStatus(for: $0) == .connected }) writable"
    case .readOnly: return "read only"
    case .connecting: return "connecting…"
    case .offline: return "offline"
    case .noEnabledRelays: return "none enabled"
    }
  }

  func statusDotColor(for relay: RelayEntity) -> Color {
    if relay.isEnabled == false {
      return LinkstrTheme.textSecondary.opacity(0.45)
    }

    let status = session.relayStatus(for: relay)
    switch status {
    case .connected:
      return LinkstrTheme.statusSuccess
    case .connecting:
      return LinkstrTheme.accent
    case .failed:
      return LinkstrTheme.destructive
    case .readOnly:
      return LinkstrTheme.amber
    case .disconnected:
      return LinkstrTheme.textSecondary
    }
  }

  func relayStatusLabel(for relay: RelayEntity) -> String {
    guard relay.isEnabled else { return "disabled" }

    switch session.relayStatus(for: relay) {
    case .connected:
      return "connected"
    case .connecting:
      return session.relayErrorMessage(for: relay) == nil ? "connecting" : "reconnecting"
    case .readOnly:
      return "read only"
    case .failed:
      return "connection failed"
    case .disconnected:
      return "disconnected"
    }
  }

  var sortedRelays: [RelayEntity] {
    session.configuredRelays.sorted {
      $0.url.localizedCaseInsensitiveCompare($1.url) == .orderedAscending
    }
  }

  @MainActor
  func refreshStorageUsage() {
    storageUsageRefreshID += 1
  }

  @MainActor
  func loadStorageUsage() async {
    isRefreshingStorageUsage = true
    let usage = await session.clearableStorageUsage()
    guard !Task.isCancelled else { return }
    storageUsage = usage
    isRefreshingStorageUsage = false
  }

  func hideSensitiveIdentityContent() {
    isNsecVisible = false
    revealedNsec = ""
  }
}

extension UIPasteboard {
  func copySecretKey(_ key: String) {
    setItems(
      [["public.utf8-plain-text": key]],
      options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(60)]
    )
  }
}
