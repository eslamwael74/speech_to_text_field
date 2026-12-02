// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "speech_to_text_field",
    platforms: [.iOS(.v13)],
    products: [
        .library(name: "speech-to-text-field", targets: ["speech_to_text_field"]),
    ],
    targets: [.target(name: "speech_to_text_field")]
)
