import Foundation

struct RecordEntry: Codable, Identifiable {
    let id: UUID
    let noteText: String
    let createdAt: Date
    let imageFilename: String?

    init(
        id: UUID = UUID(),
        noteText: String,
        createdAt: Date = .now,
        imageFilename: String? = nil
    ) {
        self.id = id
        self.noteText = noteText
        self.createdAt = createdAt
        self.imageFilename = imageFilename
    }
}
