import SwiftUI

// MARK: - Deck Card and Empty Drop Zone

/// The rounded card every Burn workspace puts its deck in, tinted with the accent.
/// `krouton-verify` checks that each authoring workspace uses it.
struct MasteringDeckCard<Content: View>: View {
    var store: StateStore
    let paddingAmount: CGFloat
    let cornerRadius: CGFloat
    let content: Content

    init(
        store: StateStore,
        paddingAmount: CGFloat = 10,
        cornerRadius: CGFloat = 9,
        @ViewBuilder content: () -> Content
    ) {
        self.store = store
        self.paddingAmount = paddingAmount
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    var body: some View {
        content
            .padding(paddingAmount)
            .background(store.enableSecondaryAccentUITints ? store.activeAccent.opacity(0.11) : Color.clear)
            .background(Color.kroutonControlSurface)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(store.activeAccent.opacity(0.30), lineWidth: 1)
            )
    }
}

/// What an empty deck shows: an icon and a line saying what to drop there.
/// `krouton-verify` checks that each authoring workspace uses it.
struct EmptyDropZoneView: View {
    var store: StateStore
    let isDropTargeted: Bool
    let sfSymbol: String
    let symbolSize: CGFloat
    /// Already localized, as the subtitle and action title are: pass `KroutonL10n.tr("…")`.
    let headline: String
    let subtitle: String
    let actionTitle: String?
    let actionSymbol: String
    let onAction: (() -> Void)?

    init(
        store: StateStore,
        isDropTargeted: Bool = false,
        sfSymbol: String,
        symbolSize: CGFloat = 36,
        headline: String,
        subtitle: String,
        actionTitle: String? = nil,
        actionSymbol: String = "folder.badge.plus",
        onAction: (() -> Void)? = nil
    ) {
        self.store = store
        self.isDropTargeted = isDropTargeted
        self.sfSymbol = sfSymbol
        self.symbolSize = symbolSize
        self.headline = headline
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.actionSymbol = actionSymbol
        self.onAction = onAction
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: sfSymbol)
                .font(.system(size: symbolSize))
                .foregroundStyle(isDropTargeted ? store.activeAccent : store.uiSecondaryAccent.opacity(0.85))
            Text(verbatim: headline)
                .font(.headline)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Text(verbatim: subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            if let actionTitle, let onAction {
                Button(action: onAction) {
                    HStack(spacing: 6) {
                        Image(systemName: actionSymbol)
                        Text(verbatim: actionTitle)
                    }
                    .font(.system(size: 12, weight: .bold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(store.activeAccent)
                    .foregroundStyle(store.activeOnAccentText)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Files dragged over the deck: an accent outline says they can be dropped here.
        .background {
            RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous)
                .fill(store.activeAccent.opacity(isDropTargeted ? 0.07 : 0))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous)
                        .strokeBorder(store.activeAccent.opacity(isDropTargeted ? 0.85 : 0),
                                      style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                )
                .padding(8)
        }
        .animation(.easeOut(duration: 0.15), value: isDropTargeted)
    }
}
