import SwiftData
import SwiftUI

#if canImport(UIKit)
  import UIKit
#endif

struct ShareComposerView: View {
  @EnvironmentObject var appSession: AppSession
  @EnvironmentObject var deepLinkHandler: DeepLinkHandler
  let draft: LinkstrDeepLinkCodec.ShareDraft

  @Query var sessions: [SessionEntity]
  @Query private var members: [SessionMemberEntity]
  @Query private var contacts: [ContactEntity]
  private let ownerPubkeyHash: String
  private let ownerPubkey: String
  @State private var isCreatingSession = false

  @State var link: String
  @State var note: String
  @State var selectedSessionID: String?
  @State var isPresentingSessionPicker = false
  @State var isSending = false
  @State var mutationFeedback = LinkstrSheetMutationFeedback()
  @FocusState var focusedField: LinkstrShareDraftFields.Field?

  init(draft: LinkstrDeepLinkCodec.ShareDraft, ownerPubkey: String) {
    self.draft = draft
    self.ownerPubkey = ownerPubkey
    ownerPubkeyHash = LocalDataCrypto.shared.digestHex(ownerPubkey)
    _members = Query(
      filter: #Predicate<SessionMemberEntity> { $0.ownerPubkey == ownerPubkey && $0.isActive },
      sort: [SortDescriptor(\SessionMemberEntity.createdAt), SortDescriptor(\SessionMemberEntity.storageID)]
    )
    _contacts = Query(filter: #Predicate<ContactEntity> { $0.ownerPubkey == ownerPubkey })
    _link = State(initialValue: draft.url)
    _note = State(initialValue: draft.note ?? "")
    _sessions = Query(
      filter: #Predicate<SessionEntity> { session in
        session.ownerPubkey == ownerPubkey
      },
      sort: [SortDescriptor(\SessionEntity.updatedAt, order: .reverse)]
    )
  }

  var activeSessions: [SessionEntity] {
    // The send operation rechecks membership at publication time.
    let now = Date.now
    let activeIDs = Set(
      members.lazy.filter {
        $0.memberPubkeyHash == ownerPubkeyHash && $0.updatedAt <= now
      }.map(\.sessionID))
    return sessions.filter { !$0.isArchived && activeIDs.contains($0.sessionID) }
  }

  private func memberAvatars(for sessionIDs: Set<String>) -> [String: [SessionMemberAvatar]] {
    let index = Dictionary(contacts.map { ($0.targetPubkey, $0) }, uniquingKeysWith: { first, _ in first })
    return SessionMemberAvatar.grouped(
      members, sessionIDs: sessionIDs, ownerHash: ownerPubkeyHash, contacts: index, appSession: appSession
    )
  }

  var normalizedURL: String? {
    LinkstrDeepLinkCodec.webURL(fromInput: link)
  }

  private var validationMessage: String? {
    if normalizedURL == nil, !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return "enter a valid link."
    }
    return nil
  }

  private var footerStatus: LinkstrSheetFooterStatus? {
    mutationFeedback.footerStatus(
      isRunning: isSending,
      progressMessage: "connecting to share your link",
      validationMessage: validationMessage,
      validationColor: LinkstrTheme.destructive.opacity(0.9)
    )
  }

  var body: some View {
    let destinations = activeSessions
    let selected = destinations.first { $0.sessionID == selectedSessionID }
    NavigationStack {
      ZStack {
        LinkstrBackgroundView()

        ScrollView {
          VStack(alignment: .leading, spacing: LinkstrTheme.sectionStackSpacing) {
            LinkstrInsetSection(title: "to") {
              selectedSessionRow(selected, hasDestinations: !destinations.isEmpty)
            }

            LinkstrShareDraftFields(
              link: $link, note: $note, normalizedURL: normalizedURL,
              isSending: isSending, focusedField: $focusedField
            )
          }
          .linkstrPageContentLayout()
        }
        .modifier(LinkstrFocusedFieldScrolling(focusedField: focusedField))
      }
      .linkstrBarChrome()
      .navigationBarTitleDisplayMode(.inline)
      .linkstrSheetHeader(title: "share a link") {
        LinkstrHeaderButton(title: "cancel", icon: "xmark") { deepLinkHandler.clearShareDraft(matching: draft) }
          .disabled(isSending)
      } actions: {
        EmptyView()
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if focusedField == nil, !destinations.isEmpty {
          LinkstrShareFooter(
            status: footerStatus,
            canSend: !isSending && selected != nil && normalizedURL != nil,
            isSending: isSending, send: sendSharedLink
          )
        }
      }
      .linkstrKeyboardDismissal($focusedField)
    }
    .interactiveDismissDisabled(isSending)
    .preferredColorScheme(.dark)
    .onAppear {
      if selectedSessionID == nil, destinations.count == 1 { selectedSessionID = destinations[0].sessionID }
    }
    .sheet(isPresented: $isCreatingSession) {
      NewSessionSheet(ownerPubkey: ownerPubkey) { selectedSessionID = $0 }
    }
    .onChange(of: link) { _, _ in
      mutationFeedback.clear()
    }
    .onChange(of: note) { _, _ in
      mutationFeedback.clear()
    }
    .onChange(of: selectedSessionID) { _, _ in
      mutationFeedback.clear()
    }
    .sheet(isPresented: $isPresentingSessionPicker) {
      ShareSessionPickerSheet(
        sessions: destinations,
        avatarsBySessionID: memberAvatars(for: Set(destinations.map(\.sessionID))),
        selectedSessionID: $selectedSessionID
      )
      .presentationDetents([.fraction(0.86), .large])
      .presentationDragIndicator(.visible)
    }
  }

  @ViewBuilder
  private func selectedSessionRow(_ selectedSession: SessionEntity?, hasDestinations: Bool) -> some View {
    if hasDestinations {
      Button {
        focusedField = nil
        isPresentingSessionPicker = true
      } label: {
        if let selectedSession {
          ShareSelectedSessionRow(
            session: selectedSession,
            memberAvatars: memberAvatars(for: [selectedSession.sessionID])[selectedSession.sessionID, default: []],
            isSelectable: true
          )
        } else {
          LinkstrActionButtonLabel(title: "choose a session", systemImage: "bubble.left.and.bubble.right")
        }
      }
      .buttonStyle(.plain)
      .accessibilityHint("choose where to share this link")
      .disabled(isSending)
    } else {
      LinkstrCenteredEmptyStateView(
        title: "no active sessions",
        systemImage: "bubble.left.and.bubble.right",
        description: "create a session to share this link.",
        actionTitle: "new session", actionSystemImage: "plus",
        action: {
          focusedField = nil
          isCreatingSession = true
        }
      )
      .frame(maxWidth: .infinity, minHeight: 140)
    }
  }
}
