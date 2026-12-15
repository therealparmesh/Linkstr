import SwiftUI
import UIKit

struct AddContactSheet: View {
  private enum Field: Hashable {
    case npub
    case alias
  }

  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var session: AppSession

  @State private var npub = ""
  @State private var alias = ""
  @State private var isSubmitting = false
  private struct Confirmation: Identifiable {
    let id: String
    let alias: String
    let existing: ContactAliasSnapshot?
    let message: String

    var title: String { existing == nil ? "add contact" : "save contact" }
  }

  @State private var confirmation: Confirmation?
  @State private var isPresentingScanner = false
  @State private var scannerErrorMessage: String?
  @State private var mutationFeedback = LinkstrSheetMutationFeedback()
  @FocusState private var focusedField: Field?

  var body: some View {
    let existingContact = contactForPreview
    let actionTitle = existingContact == nil ? "add contact" : "save contact"
    NavigationStack {
      ZStack {
        LinkstrBackgroundView()
        ScrollView {
          VStack(alignment: .leading, spacing: LinkstrTheme.sectionStackSpacing) {
            LinkstrInsetSection(title: "public key (npub)") {
              TextField("public key (npub)", text: $npub, prompt: LinkstrTheme.placeholder("public key (npub)"))
                .font(LinkstrTheme.font(.subheadline))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .focused($focusedField, equals: .npub)
                .disabled(isSubmitting)
                .submitLabel(.next)
                .onSubmit {
                  focusedField = .alias
                }
                .linkstrInputField()

              LinkstrInputAssistRow(
                text: $npub,
                isDisabled: isSubmitting,
                onScan: {
                  scannerErrorMessage = nil
                  isPresentingScanner = true
                },
                onEdit: { scannerErrorMessage = nil }
              )
            }

            if let previewIdentity {
              LinkstrInsetSection(title: "preview") {
                HStack(spacing: LinkstrTheme.rowSpacing) {
                  LinkstrContactAvatar(
                    name: previewIdentity.avatarName, size: LinkstrTheme.contactAvatarSize, seed: previewIdentity.npub)
                  LinkstrContactIdentityView(
                    identity: previewIdentity,
                    nameLineLimit: 2,
                    keyLineLimit: nil
                  )
                  .frame(maxWidth: .infinity, alignment: .leading)
                }
              }
            }

            LinkstrInsetSection(
              title: "private alias",
              footer: aliasFooter(for: existingContact)
            ) {
              TextField("optional alias", text: $alias, prompt: LinkstrTheme.placeholder("optional alias"))
                .font(LinkstrTheme.font(.subheadline))
                .textInputAutocapitalization(.words)
                .focused($focusedField, equals: .alias)
                .disabled(isSubmitting)
                .submitLabel(.done)
                .onSubmit(confirmFollow)
                .linkstrInputField()
            }
          }
          .linkstrPageContentLayout()
        }
      }
      .task(id: previewPubkeyHex) {
        guard let previewPubkeyHex else { return }
        session.requestRemoteProfilesIfNeeded(pubkeyHexes: [previewPubkeyHex])
      }
      .linkstrBarChrome()
      .linkstrSheetHeader(title: "add contact") {
        LinkstrHeaderButton(title: "cancel", icon: "xmark") { dismiss() }
          .disabled(isSubmitting)
      } actions: {
        if isSubmitting {
          ProgressView()
            .tint(LinkstrTheme.accent)
            .frame(width: LinkstrTheme.minimumInteractiveDimension, height: LinkstrTheme.minimumInteractiveDimension)
            .accessibilityLabel("saving contact")
        } else {
          LinkstrHeaderButton(
            title: actionTitle,
            icon: existingContact == nil ? "person.crop.circle.badge.plus" : "checkmark",
            action: confirmFollow
          )
          .disabled(!canSubmit)
        }
      }
      .sheet(item: $confirmation) { confirmed in
        LinkstrConfirmationSheet(
          title: confirmed.title,
          message: confirmed.message,
          isDestructive: false,
          onConfirm: { submitFollow(confirmed) }
        )
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if let footerStatus {
          LinkstrSheetStatusFooter(
            message: footerStatus.message,
            messageColor: footerStatus.color
          )
        }
      }
      .linkstrKeyboardDismissal($focusedField)
      .sheet(isPresented: $isPresentingScanner) {
        LinkstrQRScannerSheet { scannedValue in
          if let scannedNPub = ContactKeyParser.extractNPub(from: scannedValue) {
            npub = scannedNPub
            scannerErrorMessage = nil
          } else {
            scannerErrorMessage = "no valid public key (npub) found in that qr code."
          }
        }
      }
      .onChange(of: previewPubkeyHex) { previous, _ in
        if let existing = contactForPreview {
          alias = existing.localAlias ?? ""
        } else if previous != nil {
          alias = ""
        }
      }
      .onChange(of: existingContact?.localAlias) { previous, current in
        guard existingContact != nil, normalizedAliasPreview == previous else { return }
        alias = current ?? ""
      }
      .onChange(of: npub) { _, _ in
        mutationFeedback.clear()
        guard normalizedScannerErrorMessage.isEmpty == false else { return }
        scannerErrorMessage = nil
      }
      .onChange(of: alias) { _, _ in
        mutationFeedback.clear()
      }
    }
    .interactiveDismissDisabled(isSubmitting)
  }

  private func aliasFooter(for contact: ContactEntity?) -> String {
    guard let contact else { return "adding a contact follows them publicly on nostr. only you see the alias." }
    if let saved = contact.localAlias, saved != normalizedAliasPreview {
      return normalizedAliasPreview == nil
        ? "saving clears your private alias “\(saved)”."
        : "saving replaces your private alias “\(saved)”."
    }
    return "only you see this alias."
  }

  private var canSubmit: Bool {
    guard let key = previewPubkeyHex, key != session.identityService.pubkeyHex else { return false }
    return !isSubmitting
  }

  private var validationMessage: String? {
    if normalizedScannerErrorMessage.isEmpty == false {
      return normalizedScannerErrorMessage
    }
    if let key = previewPubkeyHex, key == session.identityService.pubkeyHex {
      return "you can’t add yourself as a contact."
    }
    let trimmedNPub = npub.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmedNPub.isEmpty == false && previewPubkeyHex == nil {
      return "enter a valid public key."
    }
    return nil
  }

  private var footerStatus: LinkstrSheetFooterStatus? {
    mutationFeedback.footerStatus(
      isRunning: isSubmitting,
      progressMessage: "saving contact…",
      validationMessage: validationMessage,
      validationColor: LinkstrTheme.destructive.opacity(0.9)
    )
  }

  private func confirmationMessage(for existingContact: ContactEntity?) -> String {
    if let existingContact {
      let name = session.resolvedIdentity(for: existingContact).displayName
      return normalizedAliasPreview == nil
        ? "clear your private alias for \(name)?"
        : "save this private alias for \(name)?"
    }
    return "add \(previewIdentity?.displayName ?? npub) to your contacts and public follow list?"
  }

  private func confirmFollow() {
    guard canSubmit, let key = previewPubkeyHex else { return }
    focusedField = nil
    let existing = contactForPreview
    confirmation = Confirmation(
      id: key, alias: alias, existing: existing.map(ContactAliasSnapshot.init),
      message: confirmationMessage(for: existing))
  }

  private func submitFollow(_ confirmed: Confirmation) {
    guard canSubmit else { return }
    focusedField = nil
    mutationFeedback.clear()
    isSubmitting = true
    Task { @MainActor in
      let result = await session.performFormMutation {
        // A private edit must never turn into a new public follow after a sync.
        if let existing = confirmed.existing {
          return session.updateContactAlias(existing, alias: confirmed.alias)
        }
        return await session.addContact(npub: confirmed.id, alias: confirmed.alias)
      }
      isSubmitting = false
      if result.didSucceed {
        dismiss()
      } else {
        mutationFeedback.record(errorMessage: result.errorMessage)
      }
    }
  }

  private var normalizedScannerErrorMessage: String {
    guard let scannerErrorMessage else { return "" }
    return scannerErrorMessage.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var normalizedAliasPreview: String? {
    let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private var previewPubkeyHex: String? {
    ContactKeyParser.publicKeyHex(from: npub)
  }

  private var contactForPreview: ContactEntity? {
    guard let owner = session.identityService.pubkeyHex, let target = previewPubkeyHex else { return nil }
    return try? session.contactStore.contact(ownerPubkey: owner, targetPubkey: target)
  }

  private var previewIdentity: LinkstrResolvedIdentity? {
    guard let previewPubkeyHex else { return nil }
    let resolvedIdentity = session.resolvedIdentity(for: previewPubkeyHex, contacts: [])
    return LinkstrResolvedIdentity(
      localAlias: normalizedAliasPreview,
      chosenName: resolvedIdentity.chosenName,
      pubkeyHex: previewPubkeyHex
    )
  }
}
