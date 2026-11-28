import Foundation

// MARK: - Label

// What each saved label setting starts as when a project from another version lacks it: the
// same values a new label starts with.

extension EmbeddedLabelSpec: PersistedDefault {
    public static var persistedDefault: Self { Self() }
}

extension LabelTextElement: PersistedDefault {
    public static var persistedDefault: Self { Self() }
}

extension BackgroundAdjustments: PersistedDefault {
    public static var persistedDefault: Self { Self() }
}

extension PlanetSettings: PersistedDefault {
    public static var persistedDefault: Self { Self() }
}

extension LabelPrintSettings: PersistedDefault {
    public static var persistedDefault: Self { Self() }
}

extension RGBAColor: PersistedDefault {
    public static var persistedDefault: Self { Self(r: 0, g: 0, b: 0, a: 1) }
}

// MARK: - Label Choices

// A choice a later version added and this one doesn't know falls back to the first, plainest one.

extension VectorBackgroundStyle: PersistedDefault {
    public static var persistedDefault: Self { .templateDefault }
}

extension GPUSeedPattern: PersistedDefault {
    public static var persistedDefault: Self { .neonLaserPrism }
}

extension KaleidoscopeMirrorRig: PersistedDefault {
    public static var persistedDefault: Self { .twoMirrorRosette }
}

extension VectorShapeKind: PersistedDefault {
    public static var persistedDefault: Self { .line }
}

extension PlanetSettings.Projection: PersistedDefault {
    public static var persistedDefault: Self { .stereographic }
}

extension PlanetSettings.Orientation: PersistedDefault {
    public static var persistedDefault: Self { .planet }
}

extension PlanetSettings.Seam: PersistedDefault {
    public static var persistedDefault: Self { .wrap }
}

extension LabelPrintSettings.Target: PersistedDefault {
    public static var persistedDefault: Self { .discTray }
}

// MARK: - Discs

extension SpanningDiscMedium: PersistedDefault {
    public static var persistedDefault: Self { .cd80Min700MB }
}

extension KrutCoreSpec: PersistedDefault {
    public static var persistedDefault: Self { Self() }
}

extension DiscVolumeMetadata: PersistedDefault {
    public static var persistedDefault: Self { Self(discNumber: 1) }
    /// Metadata without its disc number would land on disc 1.
    public static var requiredKeys: Set<String> { ["discNumber"] }
}
