import Foundation

struct RecordDraft {
    var text: String = ""

    var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasText: Bool {
        !trimmedText.isEmpty
    }
}
