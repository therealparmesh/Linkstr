import SwiftUI

struct ShareSessionPickerSheet: View {
  @Environment(\.dismiss) private var dismiss

  let sessions: [SessionEntity]
  let avatarsBySessionID: [String: [SessionMemberAvatar]]
  @Binding var selectedSessionID: String?
  let createSession: () -> Void

  @FocusState private var isEditingField: Bool
  @State private var query = ""

  private var visibleSessions: [SessionEntity] {
    let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase
    guard !normalizedQuery.isEmpty else { return sessions }

    return sessions.filter { sessionEntity in
      sessionEntity.name.localizedLowercase.contains(normalizedQuery)
        || sessionEntity.sessionID.localizedLowercase.contains(normalizedQuery)
    }
  }

  var body: some View {
    let filteredSessions = visibleSessions

    NavigationStack {
      ZStack {
        LinkstrBackgroundView()

        ScrollView {
          VStack(alignment: .leading, spacing: LinkstrTheme.sectionStackSpacing) {
            LinkstrInsetSection(title: "sessions") {
              LinkstrSearchField(
                prompt: "search sessions",
                text: $query,
                submitLabel: .search
              )
              .focused($isEditingField)

              sessionPicker(filteredSessions)
            }
          }
          .linkstrPageContentLayout()
        }
        .linkstrKeyboardDismissal($isEditingField)
      }
      .linkstrBarChrome()
      .linkstrSheetHeader(title: "choose a session") {
        LinkstrHeaderButton(title: "close session picker", icon: "xmark") { dismiss() }
      } actions: {
        LinkstrHeaderButton(title: "new session", icon: "plus", action: createSession)
      }
    }
    .preferredColorScheme(.dark)
  }

  @ViewBuilder
  private func sessionPicker(_ visibleSessions: [SessionEntity]) -> some View {
    let lastSessionID = visibleSessions.last?.storageID

    if visibleSessions.isEmpty {
      LinkstrCenteredEmptyStateView(
        title: sessions.isEmpty ? "no active sessions" : "no sessions found",
        systemImage: sessions.isEmpty ? "bubble.left.and.bubble.right" : "magnifyingglass",
        description: sessions.isEmpty ? "create a session before sharing links." : "try another search.",
        actionTitle: sessions.isEmpty ? nil : "clear search",
        actionSystemImage: "xmark.circle",
        action: { query = "" }
      )
      .frame(maxWidth: .infinity, minHeight: 180)
    } else {
      VStack(spacing: 0) {
        ForEach(visibleSessions, id: \.storageID) { sessionEntity in
          Button {
            selectedSessionID = sessionEntity.sessionID
            dismiss()
          } label: {
            ShareSessionPickerRow(
              session: sessionEntity,
              memberAvatars: avatarsBySessionID[sessionEntity.sessionID, default: []],
              isSelected: selectedSessionID == sessionEntity.sessionID
            )
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(selectedSessionID == sessionEntity.sessionID ? .isSelected : [])

          if sessionEntity.storageID != lastSessionID {
            LinkstrListRowDivider(leadingInset: 50 + LinkstrTheme.rowSpacing)
          }
        }
      }
    }
  }
}

struct ShareSelectedSessionRow: View {
  let session: SessionEntity
  let memberAvatars: [SessionMemberAvatar]
  var isSelectable = false

  var body: some View {
    HStack(spacing: LinkstrTheme.rowSpacing) {
      SessionAvatarCluster(members: memberAvatars)

      ShareSessionLabel(session: session, members: memberAvatars)

      if isSelectable {
        Spacer(minLength: 8)
        LinkstrDisclosureIndicator()
      }
    }
    .linkstrInputField()
    .accessibilityElement(children: .combine)
    .contentShape(Rectangle())
  }
}

private struct ShareSessionPickerRow: View {
  let session: SessionEntity
  let memberAvatars: [SessionMemberAvatar]
  let isSelected: Bool

  var body: some View {
    HStack(spacing: LinkstrTheme.rowSpacing) {
      SessionAvatarCluster(members: memberAvatars)

      ShareSessionLabel(session: session, members: memberAvatars, compact: true)
      Spacer(minLength: 8)

      Group {
        if isSelected {
          Image(systemName: "checkmark")
            .font(LinkstrTheme.font(.subheadline, weight: .semibold))
            .foregroundStyle(LinkstrTheme.accent)
        } else {
          Color.clear
        }
      }
      .frame(width: 22, height: 22, alignment: .center)
      .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, LinkstrTheme.listRowVerticalPadding)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

private struct ShareSessionLabel: View {
  let session: SessionEntity
  let members: [SessionMemberAvatar]
  var compact = false

  private var recipients: String {
    guard !members.isEmpty else { return "only you" }
    let visible = members.prefix(compact ? 3 : members.count)
    let names = visible.map(\.identity.displayName)
    let suffix = members.count > names.count ? " +\(members.count - names.count) more" : ""
    return names.joined(separator: ", ") + suffix
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LinkstrTheme.metaSpacing) {
      Text(session.name)
        .font(LinkstrTheme.font(.headline, weight: .semibold))
        .foregroundStyle(LinkstrTheme.textPrimary)
      Text(recipients)
        .font(LinkstrTheme.font(.caption))
        .foregroundStyle(LinkstrTheme.textSecondary)
    }
    .multilineTextAlignment(.leading)
    .fixedSize(horizontal: false, vertical: true)
  }
}
