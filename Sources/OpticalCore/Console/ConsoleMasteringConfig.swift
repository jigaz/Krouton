import Foundation

/// Retro-console burn options. Not wired to any burn yet (see PENDING_INTEGRATION.md); Krouton
/// sends no bitsetting or OPC commands.
public struct ConsoleMasteringConfig: Equatable, Codable, Sendable {
    public var romWriteModeDAO96SubQ: Bool = true
    public var romBitsetDVDROM: Bool = true
    public var romPerformOPCBeforeWrite: Bool = true
    public var xboxLayerBreakPreset: String = "Auto (.dvd / Calculate Optimal)"
    public var ps1AutoMergeMultiBinAndCHD: Bool = true
    public var wiiLayerMode: String = "Auto-Detect (DVD5 4.7GB / DVD9 LBA 2084960)"

    public init() {}
}
