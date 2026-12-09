import CoreGraphics

/// Cross-platform font preference holder shared by macOS and iOS.
///
/// The core only stores the *selected* family and size offset (written by
/// `StorageService` when the user changes preferences). Actually registering
/// bundled fonts (CoreText) and mapping to `NSFont`/`UIFont` is done in each
/// app target, which reads these statics.
public enum FontRegistration {
    /// Selected font family. Default matches the shipped macOS look.
    public static var familyName = "Inter Variable"

    /// Point-size delta applied on top of the base size (fontSizeLevel - 9).
    public static var sizeOffset: CGFloat = 0

    /// Font families offered in Settings on both platforms. Availability of a
    /// given family is a per-platform concern the UI can filter.
    public static let availableFonts: [(label: String, family: String)] = [
        ("Inter", "Inter Variable"),
        ("Avenir Next", "Avenir Next"),
        ("Baskerville", "Baskerville"),
        ("Charter", "Charter"),
        ("DIN Alternate", "DIN Alternate"),
        ("Futura", "Futura"),
        ("Galvji", "Galvji"),
        ("Georgia", "Georgia"),
        ("Gill Sans", "Gill Sans"),
        ("Helvetica Neue", "Helvetica Neue"),
        ("Menlo", "Menlo"),
        ("Monaco", "Monaco"),
        ("Optima", "Optima"),
        ("Palatino", "Palatino"),
        ("SF Mono", "SF Mono"),
    ]
}
