import DriveKit
import SwiftUI

// MARK: - Erase Confirmation Dialog

/// Presents the confirmation dialog for a pending Quick Erase or Full Erase request on its host window.
struct EraseConfirmationModifier: ViewModifier {
    var store: StateStore
    var driveController: DriveController
    var host: EraseConfirmationHost

    private var activeRequest: PendingEraseRequest? {
        guard let request = store.pendingErase, request.host == host else { return nil }
        return request
    }

    func body(content: Content) -> some View {
        content.confirmationDialog(
            activeRequest?.title ?? "",
            isPresented: Binding(
                get: { activeRequest != nil },
                set: { if !$0 { store.cancelPendingErase() } }
            ),
            titleVisibility: .visible,
            presenting: activeRequest
        ) { request in
            Button(verbatim: request.confirmButtonTitle, role: .destructive) {
                store.confirmPendingErase(driveController: driveController)
            }
            Button(KroutonL10n.tr("Cancel"), role: .cancel) {
                store.cancelPendingErase()
            }
        } message: { request in
            Text(verbatim: request.message)
        }
    }
}
