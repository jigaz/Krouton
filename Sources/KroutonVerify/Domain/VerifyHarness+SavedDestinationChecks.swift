import Foundation

// MARK: - VerifyHarness — Saved Destination Kinds (Suite 21)

extension VerifyHarness {
    /// Sessions and projects save a destination card's kind as `DestinationKind`'s raw value.
    /// Those are short identifiers ("physical-burner", "label-pdf"), never the titles the cards
    /// show, so a title can change without changing what is saved.
    static func verifySavedDestinationKinds(_ h: inout VerifyHarness) {
        let modelsURL = VerifyHarness.repositoryRoot
            .appendingPathComponent("Sources/KroutonApp/Shell/StateAndModels/Destinations/DestinationCard.swift")
        let modelsSrc = (try? String(contentsOf: modelsURL, encoding: .utf8)) ?? ""
        let body = modelsSrc.components(separatedBy: "enum DestinationKind").dropFirst().first?
            .components(separatedBy: "var id: String").first ?? ""
        let rawValues = body.split(separator: "\n").compactMap { line -> String? in
            let parts = line.split(separator: "\"")
            guard line.contains("case "), line.contains(" = \""), parts.count >= 2 else { return nil }
            return String(parts[1])
        }
        let identifier = CharacterSet.lowercaseLetters.union(CharacterSet(charactersIn: "-"))
        h.lint(rawValues.count == 7
               && rawValues.allSatisfy { !$0.isEmpty && $0.unicodeScalars.allSatisfy(identifier.contains) },
               "DestinationKind must save its 7 kinds as short lowercase identifiers, not display titles: \(rawValues)")
    }
}
