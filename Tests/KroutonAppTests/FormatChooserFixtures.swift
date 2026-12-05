import Foundation
import OpticalCore
import SwiftUI
import XCTest
@testable import KroutonApp

/// The formats the chooser lists, shared by the format chooser's storage tests.
let formatCatalog = OpticalWorkflowCatalog.defaultFormats

/// One format the catalog shows and one it hides, so a test can flip both.
let shownByDefaultFormat = formatCatalog.first { $0.showInTaskChooser }!.id
let hiddenByDefaultFormat = formatCatalog.first { !$0.showInTaskChooser }!.id
