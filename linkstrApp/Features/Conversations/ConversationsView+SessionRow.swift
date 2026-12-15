import SwiftData
import SwiftUI
import UIKit

struct NewSessionSheet: View {
  enum Field: Hashable {
    case sessionName
    case search
  }

  @Environment(\.dismiss) var dismiss
  @EnvironmentObject var session: AppSession
  @Query
  var contacts: [ContactEntity]

  @State var sessionName = ""
  @State var query = ""
  @State var selectedNPubs = Set<String>()
  @State var isCreating = false
  @State var isPresentingAddContact = false
  @State var mutationFeedback = LinkstrSheetMutationFeedback()
  @FocusState var focusedField: Field?

  let onCreated: ((String) -> Void)?

  init(ownerPubkey: String, onCreated: ((String) -> Void)? = nil) {
    self.onCreated = onCreated
    _contacts = Query(
      filter: #Predicate<ContactEntity> { contact in
        contact.ownerPubkey == ownerPubkey && contact.targetPubkey != ownerPubkey
      },
      sort: [SortDescriptor(\ContactEntity.createdAt)]
    )
  }

  var body: some View {
    let profileLookupPubkeys = contacts.map(\.targetPubkey)
    let visibleContacts = filteredContacts
    let lastContactID = visibleContacts.last?.id

    NavigationStack {
      ZStack {
        LinkstrBackgroundView()
        ScrollView {
          VStack(alignment: .leading, spacing: LinkstrTheme.sectionStackSpacing) {
            LinkstrInsetSection(title: "session details") {
              TextField("session name", text: $sessionName, prompt: LinkstrTheme.placeholder("session name"))
                .font(LinkstrTheme.font(.subheadline))
                .focused($focusedField, equals: .sessionName)
                .textInputAutocapitalization(.words)
                .submitLabel(contacts.isEmpty ? .done : .next)
                .onSubmit(handleSessionNameSubmit)
                .linkstrInputField()
            }

            LinkstrInsetSection(
              title: "members",
              accessory: selectedNPubs.isEmpty ? "only you" : "\(selectedNPubs.count + 1) including you"
            ) {
              if contacts.isEmpty {
                LinkstrNoContactsPrompt(
                  message: "save links on your own or add contacts to invite them.", addContact: addContact
                )
              } else {
                Button(action: addContact) {
                  Label("add contact", systemImage: "person.badge.plus")
                    .font(LinkstrTheme.font(.subheadline, weight: .medium))
                    .frame(minHeight: LinkstrTheme.minimumInteractiveDimension)
                }
                LinkstrSearchField(
                  prompt: "search contacts",
                  text: $query,
                  submitLabel: .done,
                  onSubmit: dismissKeyboard
                )
                .focused($focusedField, equals: .search)

                if visibleContacts.isEmpty {
                  Text("no contacts match.")
                    .font(LinkstrTheme.font(.footnote))
                    .foregroundStyle(LinkstrTheme.textSecondary)
                } else {
                  VStack(spacing: 0) {
                    ForEach(visibleContacts) { contact in
                      let identity = session.resolvedIdentity(for: contact)
                      Button {
                        toggle(contact.npub)
                      } label: {
                        HStack(spacing: LinkstrTheme.rowSpacing) {
                          LinkstrContactAvatar(
                            name: identity.avatarName, size: LinkstrTheme.memberAvatarSize, seed: identity.npub
                          )
                          .accessibilityHidden(true)
                          LinkstrContactIdentityView(
                            identity: identity,
                            primaryFont: LinkstrTheme.font(.footnote, weight: .medium)
                          )

                          Spacer()

                          Image(
                            systemName: selectedNPubs.contains(contact.npub)
                              ? "checkmark.circle.fill" : "circle"
                          )
                          .font(LinkstrTheme.font(.title3, weight: .semibold))
                          .dynamicTypeSize(...DynamicTypeSize.xLarge)
                          .foregroundStyle(
                            selectedNPubs.contains(contact.npub)
                              ? LinkstrTheme.accent : LinkstrTheme.textTertiary
                          )
                          .accessibilityHidden(true)
                        }
                        .padding(.vertical, LinkstrTheme.listRowVerticalPadding)
                        .contentShape(Rectangle())
                      }
                      .buttonStyle(.plain)
                      .contextMenu {
                        Button("copy public key", systemImage: "doc.on.doc") {
                          UIPasteboard.general.string = identity.npub
                        }
                      }
                      .accessibilityAction(named: Text("copy public key")) {
                        UIPasteboard.general.string = identity.npub
                      }
                      .accessibilityAddTraits(selectedNPubs.contains(contact.npub) ? .isSelected : [])
                      .accessibilityHint(
                        selectedNPubs.contains(contact.npub) ? "remove from session" : "add to session"
                      )

                      if contact.id != lastContactID {
                        LinkstrListRowDivider(leadingInset: LinkstrTheme.memberAvatarSize + LinkstrTheme.rowSpacing)
                      }
                    }
                  }
                }
              }
            }
          }
          .linkstrPageContentLayout()
          .disabled(isCreating)
        }
      }

      .linkstrBarChrome()
      .linkstrSheetHeader(title: "new session") {
        LinkstrHeaderButton(title: "cancel", icon: "xmark") {
          dismiss()
        }
        .disabled(isCreating)
      } actions: {
        LinkstrHeaderButton(title: "create session", icon: "checkmark", action: createSession)
          .disabled(isCreating || !canCreateSession)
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
      .task(id: Set(profileLookupPubkeys)) {
        session.requestRemoteProfilesIfNeeded(pubkeyHexes: profileLookupPubkeys)
      }
      .onChange(of: contacts.map(\.npub)) { _, keys in
        selectedNPubs.formIntersection(keys)
      }
      .onChange(of: sessionName) { _, _ in
        mutationFeedback.clear()
      }
    }
    .interactiveDismissDisabled(isCreating)
    .sheet(isPresented: $isPresentingAddContact) {
      AddContactSheet()
    }
  }

  private func addContact() {
    focusedField = nil
    isPresentingAddContact = true
  }
}
