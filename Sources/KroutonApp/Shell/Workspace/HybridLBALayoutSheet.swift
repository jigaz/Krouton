import OpticalCore
import SwiftUI

// MARK: - Hybrid LBA Layout Sheet

/// View › Inspect Hybrid ISO/UDF LBA Layout (⌃⌘L): the data disc's sector map, the same one the
/// workspace's LBA Sector Map button shows, in a sheet over the main window. A sheet works in
/// every window width, where the workspace's popover is only there in some layouts.
struct HybridLBALayoutSheet: View {
    var store: StateStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HybridLBAMapPopoverView(store: store, activeSpec: store.activeFormatSpec())
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
    }
}

/// Shows `HybridLBALayoutSheet` while `WindowRouter.isHybridLBALayoutSheetShown` is set.
struct HybridLBALayoutSheetModifier: ViewModifier {
    var store: StateStore
    var router = WindowRouter.shared

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Bindable(router).isHybridLBALayoutSheetShown) {
                HybridLBALayoutSheet(store: store)
            }
    }
}
