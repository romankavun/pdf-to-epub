// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ScanCore",
    platforms: [.macOS(.v26)],
    products: [
        .library(
            name: "ScanCore",
            targets: [
                "DocumentModel",
                "EPUBExport",
                "OCR",
                "LayoutAnalysis",
                "Importing",
                "Preprocessing",
                "Conversion",
                "Quality",
                "Corrections",
                "ProjectStore",
                "AppModel",
                "Styles",
            ]
        ),
        .executable(name: "pagescan", targets: ["pagescan"]),
    ],
    targets: [
        .target(name: "DocumentModel"),
        .target(name: "EPUBExport", dependencies: ["DocumentModel"]),
        .target(name: "OCR"),
        .target(name: "LayoutAnalysis", dependencies: ["DocumentModel", "OCR"]),
        .target(name: "Importing"),
        .target(name: "Preprocessing"),
        .target(name: "Conversion", dependencies: ["DocumentModel", "OCR", "LayoutAnalysis", "Preprocessing"]),
        .target(name: "Quality", dependencies: ["DocumentModel", "LayoutAnalysis", "Conversion"]),
        .target(name: "Styles", dependencies: ["DocumentModel", "LayoutAnalysis"]),
        .target(name: "Corrections", dependencies: ["DocumentModel", "LayoutAnalysis", "Conversion"]),
        .target(name: "ProjectStore", dependencies: ["DocumentModel", "LayoutAnalysis", "Conversion", "Corrections"]),
        .target(
            name: "AppModel",
            dependencies: [
                "DocumentModel", "OCR", "Importing", "Preprocessing", "LayoutAnalysis", "Conversion", "EPUBExport",
                "Quality", "Corrections", "ProjectStore", "Styles",
            ]
        ),
        .executableTarget(
            name: "pagescan",
            dependencies: [
                "DocumentModel", "OCR", "Importing", "Preprocessing", "LayoutAnalysis", "Conversion", "EPUBExport",
                "Quality", "Styles",
            ]
        ),
        // Test-only helpers: synthetic page rendering and golden-file comparison.
        .target(
            name: "TestSupport",
            dependencies: ["DocumentModel", "LayoutAnalysis", "Conversion"],
            path: "Tests/TestSupport"
        ),
        .testTarget(
            name: "InvariantTests",
            dependencies: [
                "TestSupport", "AppModel", "ProjectStore", "Corrections", "Conversion", "DocumentModel",
                "EPUBExport", "LayoutAnalysis", "OCR",
            ]
        ),
        .testTarget(
            name: "GoldenPagesTests",
            dependencies: [
                "TestSupport", "Conversion", "DocumentModel", "Importing", "LayoutAnalysis", "OCR", "Preprocessing",
            ]
        ),
        .testTarget(
            name: "QualityTests",
            dependencies: ["Quality", "Conversion", "DocumentModel", "LayoutAnalysis", "TestSupport"]
        ),
        .testTarget(
            name: "CorrectionsTests",
            dependencies: ["Corrections", "Conversion", "DocumentModel", "LayoutAnalysis", "TestSupport"]
        ),
        .testTarget(
            name: "ProjectStoreTests",
            dependencies: [
                "ProjectStore", "Corrections", "Conversion", "DocumentModel", "LayoutAnalysis", "TestSupport",
            ]
        ),
        .testTarget(
            name: "AppModelTests",
            dependencies: [
                "AppModel", "Conversion", "DocumentModel", "Importing", "Preprocessing", "LayoutAnalysis",
                "Corrections", "ProjectStore", "Styles", "TestSupport",
            ]
        ),
        .testTarget(name: "ImportingTests", dependencies: ["Importing"]),
        .testTarget(name: "PreprocessingTests", dependencies: ["Preprocessing"]),
        .testTarget(name: "ConversionTests", dependencies: ["Conversion", "DocumentModel", "OCR", "Preprocessing"]),
        .testTarget(name: "OCRTests", dependencies: ["OCR"]),
        .testTarget(name: "pagescanTests", dependencies: ["pagescan"]),
        .testTarget(name: "LayoutAnalysisTests", dependencies: ["LayoutAnalysis", "DocumentModel", "OCR"]),
        .testTarget(name: "DocumentModelTests", dependencies: ["DocumentModel"]),
        .testTarget(name: "StylesTests", dependencies: ["Styles", "DocumentModel", "LayoutAnalysis"]),
        .testTarget(name: "EPUBExportTests", dependencies: ["EPUBExport", "DocumentModel"]),
    ],
    swiftLanguageModes: [.v6]
)
