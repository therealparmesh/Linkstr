import SwiftUI

struct LinkstrContactIdentityView: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  let identity: LinkstrResolvedIdentity
  var primaryFont = LinkstrTheme.font(.subheadline, weight: .medium)
  var nameLineLimit: Int = 1
  var keyLineLimit: Int? = 1

  var body: some View {
    VStack(alignment: .leading, spacing: LinkstrTheme.metaSpacing) {
      if identity.showsNPubLine {
        Text(identity.displayName)
          .font(primaryFont)
          .foregroundStyle(LinkstrTheme.textPrimary)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : nameLineLimit)
      }

      if let aliasedNostrName = identity.aliasedChosenName {
        Text(aliasedNostrName)
          .font(LinkstrTheme.font(.caption))
          .foregroundStyle(LinkstrTheme.accentPink.opacity(0.88))
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : nameLineLimit)
      }

      Text(keyLineLimit == nil ? identity.npub : LinkstrResolvedIdentity.shortenedNPub(identity.npub))
        .accessibilityLabel(identity.npub)
        .typesettingLanguage(.init(languageCode: .unavailable))
        .font(identity.showsNPubLine ? LinkstrTheme.font(.caption) : primaryFont)
        .foregroundStyle(identity.showsNPubLine ? LinkstrTheme.textSecondary : LinkstrTheme.textPrimary)
        .lineLimit(keyLineLimit)
        .truncationMode(.middle)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }
  }
}
