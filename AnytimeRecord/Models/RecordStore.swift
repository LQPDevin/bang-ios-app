import Foundation

@MainActor
final class RecordStore: ObservableObject {
    @Published private(set) var records: [RecordEntry] = []

    private let fileManager = FileManager.default
    private let recordsFileName = "records.json"

    init() {
        load()
    }

    func saveRecord(noteText: String, imageData: Data?) throws {
        let trimmedNote = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        var imageFilename: String?

        if let imageData {
            let filename = "\(UUID().uuidString).jpg"
            let imageURL = documentsDirectory.appendingPathComponent(filename)
            try imageData.write(to: imageURL, options: .atomic)
            imageFilename = filename
        }

        let entry = RecordEntry(
            noteText: trimmedNote,
            imageFilename: imageFilename
        )

        records.insert(entry, at: 0)
        try persist()
    }

    func imageData(for record: RecordEntry) -> Data? {
        guard let imageFilename = record.imageFilename else {
            return nil
        }

        let imageURL = documentsDirectory.appendingPathComponent(imageFilename)
        return try? Data(contentsOf: imageURL)
    }

    private func load() {
        let fileURL = documentsDirectory.appendingPathComponent(recordsFileName)

        guard
            fileManager.fileExists(atPath: fileURL.path),
            let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([RecordEntry].self, from: data)
        else {
            records = []
            return
        }

        records = decoded.sorted { $0.createdAt > $1.createdAt }
    }

    private func persist() throws {
        let data = try JSONEncoder().encode(records)
        let fileURL = documentsDirectory.appendingPathComponent(recordsFileName)
        try data.write(to: fileURL, options: .atomic)
    }

    private var documentsDirectory: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
}
