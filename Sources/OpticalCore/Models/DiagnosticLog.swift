import Foundation
import os

/// Shared `os.Logger` instances.
public enum DiagnosticLog {
    /// Logs mastering work under the `app.krouton.optical` subsystem.
    public static let masteringLogger = Logger(subsystem: "app.krouton.optical", category: "MasteringEngine")
}
