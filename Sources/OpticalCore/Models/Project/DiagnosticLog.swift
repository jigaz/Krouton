import Foundation
import os

/// Shared `os.Logger` instances.
public enum DiagnosticLog {
    /// Logs mastering work under the `app.krouton.optical` subsystem.
    public static let opticalLogger = Logger(subsystem: "app.krouton.optical", category: "Optical")
}
