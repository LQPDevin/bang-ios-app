import Foundation

struct RecordDraft {
    var noteText: String = ""

    var hasContent: Bool {
        !noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
