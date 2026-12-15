import SwiftUI

struct LinkstrPageHeader<Actions: View>: View {
  @Environment(\.dismiss) private var dismiss

  let title: String
  var backLabel: String?
  @ViewBuilder let actions: Actions

  var body: some View {
    if let backLabel {
      ViewThatFits(in: .horizontal) {
        LinkstrPageTopBar(hasBackButton: true) {
          backButton(backLabel)
          LinkstrSheetTitle(title: title).fixedSize()
        } actions: {
          actions
        }
        VStack(alignment: .leading, spacing: LinkstrTheme.tightSpacing) {
          LinkstrPageTopBar(hasBackButton: true) {
            backButton(backLabel)
          } actions: {
            actions
          }
          LinkstrSheetTitle(title: title).lineLimit(3)
        }
      }
    } else {
      VStack(alignment: .leading, spacing: LinkstrTheme.tightSpacing) {
        LinkstrPageTopBar {
          EmptyView()
        } actions: {
          actions
        }
        LinkstrScreenTitle(title: title)
      }
    }
  }

  private func backButton(_ label: String) -> some View {
    LinkstrHeaderButton(title: label, icon: "chevron.backward") { dismiss() }
  }
}

struct LinkstrPageTopBar<Leading: View, Actions: View>: View {
  var hasBackButton = false
  @ViewBuilder let leading: Leading
  @ViewBuilder let actions: Actions

  var body: some View {
    HStack(spacing: LinkstrTheme.metaSpacing) {
      leading.padding(.leading, hasBackButton ? -LinkstrTheme.toolbarOpticalInset : 0)
      if !hasBackButton {
        LinkstrBrandLabel()
          .dynamicTypeSize(...DynamicTypeSize.large)
      }
      Spacer(minLength: 0)
      HStack(spacing: 0) { actions }
        .padding(.trailing, -LinkstrTheme.toolbarOpticalInset)
    }
    .frame(minHeight: LinkstrTheme.minimumInteractiveDimension)
  }
}

struct LinkstrHeaderButton: View {
  @Environment(\.isEnabled) private var isEnabled

  let title: String
  let icon: String
  var foreground: Color = LinkstrTheme.accent
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      LinkstrToolbarIcon(symbol: icon)
        .foregroundStyle(foreground)
        .opacity(isEnabled ? 1 : 0.45)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
  }
}

struct LinkstrPageShortcut: View {
  let title: String
  let icon: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: LinkstrTheme.buttonRowSpacing) {
        Image(systemName: icon)
          .dynamicTypeSize(...DynamicTypeSize.xLarge)
          .foregroundStyle(LinkstrTheme.accent)
          .accessibilityHidden(true)
        Text(title)
          .frame(maxWidth: .infinity, alignment: .leading)
        LinkstrDisclosureIndicator()
      }
      .font(LinkstrTheme.font(.subheadline, weight: .semibold))
      .foregroundStyle(LinkstrTheme.textPrimary)
      .padding(.horizontal, LinkstrTheme.fieldHorizontalPadding)
      .padding(.vertical, LinkstrTheme.compactSpacing)
      .frame(minHeight: LinkstrTheme.minimumInteractiveDimension)
      .background(LinkstrTheme.panel, in: .rect(cornerRadius: LinkstrTheme.fieldCornerRadius))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

struct LinkstrDisclosureIndicator: View {
  var body: some View {
    Image(systemName: "chevron.forward")
      .font(LinkstrTheme.font(.caption, weight: .semibold))
      .dynamicTypeSize(...DynamicTypeSize.xLarge)
      .foregroundStyle(LinkstrTheme.textSecondary)
      .accessibilityHidden(true)
  }
}

struct LinkstrScreenTitle: View {
  let title: String

  var body: some View {
    Text(title)
      .font(LinkstrTheme.font(.largeTitle, weight: .bold))
      .foregroundStyle(LinkstrTheme.textPrimary)
      .accessibilityAddTraits(.isHeader)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Secondary surfaces use a compact title without repeating the app branding.
struct LinkstrSheetTitle: View {
  let title: String

  var body: some View {
    Text(title)
      .font(LinkstrTheme.font(.title2, weight: .bold))
      .foregroundStyle(LinkstrTheme.textPrimary)
      .frame(maxWidth: .infinity, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.isHeader)
  }
}

struct LinkstrSheetHeader: View {
  let title: String
  let closeLabel: String
  let close: () -> Void

  var body: some View {
    LinkstrSheetBar(title: title) {
      LinkstrHeaderButton(title: closeLabel, icon: "xmark", action: close)
    } actions: {
      EmptyView()
    }
  }
}

private struct LinkstrSheetBar<Leading: View, Actions: View>: View {
  let title: String
  @ViewBuilder let leading: Leading
  @ViewBuilder let actions: Actions

  var body: some View {
    HStack(spacing: LinkstrTheme.compactSpacing) {
      leading
      LinkstrSheetTitle(title: title)
      actions
    }
    .padding(.horizontal, -LinkstrTheme.toolbarOpticalInset)
    .linkstrPageHeaderLayout()
    .background(LinkstrTheme.chrome)
  }
}

private struct LinkstrBrandLabel: View {
  var body: some View {
    Text("linkstr")
      .font(LinkstrTheme.font(.headline, weight: .bold))
      .foregroundStyle(LinkstrTheme.accentPink)
      .accessibilityHidden(true)
  }
}

extension View {
  func linkstrSheetHeader<Leading: View, Actions: View>(
    title: String,
    @ViewBuilder leading: () -> Leading,
    @ViewBuilder actions: () -> Actions
  ) -> some View {
    toolbarVisibility(.hidden, for: .navigationBar)
      .safeAreaInset(edge: .top, spacing: 0) {
        LinkstrSheetBar(title: title, leading: leading, actions: actions)
      }
  }

  func linkstrPinnedPageHeader<Header: View>(@ViewBuilder _ header: () -> Header) -> some View {
    safeAreaInset(edge: .top, spacing: 0) {
      header()
        .linkstrPageHeaderLayout()
        .background(LinkstrTheme.chrome)
    }
  }

  func linkstrPageHeaderLayout() -> some View {
    VStack(spacing: 0) {
      linkstrPageHeaderContentLayout()
      LinkstrToastOutlet()
    }
  }

  func linkstrPageHeaderContentLayout() -> some View {
    self
      .padding(.horizontal, LinkstrTheme.screenHorizontalPadding)
      .padding(.top, LinkstrTheme.pageHeaderTopPadding)
      .padding(.bottom, LinkstrTheme.compactSpacing)
      .linkstrReadableContent()
  }

  func linkstrNavigationBarChrome() -> some View {
    toolbarBackground(.visible, for: .navigationBar)
      .toolbarBackground(LinkstrTheme.chrome, for: .navigationBar)
      .toolbarColorScheme(.dark, for: .navigationBar)
  }
}

struct LinkstrToolbarIcon: View {
  let symbol: String

  var body: some View {
    let size = LinkstrTheme.toolbarSymbolSize
    // Compensate for built-in SF Symbol margins without stretching the artwork or moving the hit target.
    let optical: (extraHeight: CGFloat, offset: CGFloat) =
      switch symbol {
      case "square.and.pencil", "square.and.arrow.up", "square.and.arrow.down": (2, -1)
      case "person.2", "person.badge.plus", "person.crop.circle.badge.plus": (1, 0.5)
      case "speaker.slash.fill": (3, 0)
      default: (0, 0)
      }
    Image(systemName: symbol)
      .resizable()
      .scaledToFit()
      .frame(width: symbol == "ellipsis" ? size : nil, height: size + optical.extraHeight)
      .offset(y: optical.offset)
      .fontWeight(.semibold)
      .frame(width: symbol == "chevron.backward" ? size : nil, alignment: .leading)
      .frame(width: LinkstrTheme.minimumInteractiveDimension, height: LinkstrTheme.minimumInteractiveDimension)
      .contentShape(Rectangle())
  }
}
