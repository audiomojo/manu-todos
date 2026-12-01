import Foundation

enum DropKind: Equatable { case email, savedCopy }

/// Decides what a promised file (one with nothing on disk yet) becomes, from its name alone —
/// reading other drag data first makes New Outlook cancel the drop.
enum DropClassifier {
    static func kind(forPromisedFileName name: String) -> DropKind {
        (name as NSString).pathExtension.lowercased() == "eml" ? .email : .savedCopy
    }
}
