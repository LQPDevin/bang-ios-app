import Foundation
import AVFoundation
import CoreLocation
import ImageIO

private struct BackupAsset: Codable {
    let filename: String
    let data: Data
}

private struct BackupPackage: Codable {
    let version: Int
    let exportedAt: Date
    let posts: [RecordEntry]
    let coverImageData: Data?
    let assets: [BackupAsset]
}

@MainActor
final class RecordStore: ObservableObject {
    @Published private(set) var posts: [RecordEntry] = []

    let currentUserName = "秋双"
    let currentUserAvatar = "Qs"

    private let fileManager = FileManager.default
    private let postsFileName = "moments_posts.json"
    private let coverImageFileName = "cover_background.jpg"
    private let removedAuthors: Set<String> = ["阿泽", "Mia"]

    init() {
        load()
    }

    func publishPost(text: String, imageDatas: [Data], videoURLs: [URL] = []) async throws {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let imageFilenames = try imageDatas.map(saveImage)
        let videoFilenames = try videoURLs.map(saveVideo)
        let publishedAt = latestCaptureDate(from: imageDatas, videoURLs: videoURLs) ?? .now
        let location = await resolvedLocationName(from: imageDatas, videoURLs: videoURLs)

        let post = RecordEntry(
            authorName: currentUserName,
            authorAvatar: currentUserAvatar,
            text: trimmedText,
            imageFilenames: imageFilenames,
            videoFilenames: videoFilenames,
            location: location,
            publishedAt: publishedAt
        )

        posts.append(post)
        posts.sort { $0.publishedAt > $1.publishedAt }
        try persist()
    }

    func toggleLike(for postID: UUID) {
        guard let index = posts.firstIndex(where: { $0.id == postID }) else {
            return
        }

        if posts[index].likedByMe {
            posts[index].likedByMe = false
            posts[index].likes.removeAll(where: { $0 == currentUserName })
        } else {
            posts[index].likedByMe = true
            if !posts[index].likes.contains(currentUserName) {
                posts[index].likes.insert(currentUserName, at: 0)
            }
        }

        try? persist()
    }

    func addComment(_ text: String, to postID: UUID) {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty,
              let index = posts.firstIndex(where: { $0.id == postID }) else {
            return
        }

        posts[index].comments.append(
            FeedComment(author: currentUserName, content: trimmedText)
        )
        try? persist()
    }

    func deletePost(_ postID: UUID) {
        guard let index = posts.firstIndex(where: { $0.id == postID }) else {
            return
        }

        posts.remove(at: index)

        try? persist()
    }

    func updatePost(_ postID: UUID, text: String) {
        guard let index = posts.firstIndex(where: { $0.id == postID }) else {
            return
        }

        posts[index] = RecordEntry(
            id: posts[index].id,
            authorName: posts[index].authorName,
            authorAvatar: posts[index].authorAvatar,
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            imageFilenames: posts[index].imageFilenames,
            videoFilenames: posts[index].videoFilenames,
            location: posts[index].location,
            publishedAt: posts[index].publishedAt,
            likedByMe: posts[index].likedByMe,
            likes: posts[index].likes,
            comments: posts[index].comments
        )

        try? persist()
    }

    func imageData(for filename: String) -> Data? {
        let url = documentsDirectory.appendingPathComponent(filename)
        return try? Data(contentsOf: url)
    }

    func videoURL(for filename: String) -> URL {
        documentsDirectory.appendingPathComponent(filename)
    }

    func loadCoverImageData() -> Data? {
        let url = documentsDirectory.appendingPathComponent(coverImageFileName)
        return try? Data(contentsOf: url)
    }

    func saveCoverImageData(_ data: Data?) throws {
        let url = documentsDirectory.appendingPathComponent(coverImageFileName)

        guard let data else {
            if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
            return
        }

        try data.write(to: url, options: .atomic)
    }

    func captureDateRange(from imageDatas: [Data]) -> (earliest: Date, latest: Date)? {
        let dates = imageDatas.compactMap(captureDate(from:)).sorted()
        guard let earliest = dates.first, let latest = dates.last else {
            return nil
        }

        return (earliest, latest)
    }

    func exportBackupData() throws -> Data {
        let filenames = Set(posts.flatMap { $0.imageFilenames + $0.videoFilenames })
        let assets = filenames.compactMap { filename -> BackupAsset? in
            let url = documentsDirectory.appendingPathComponent(filename)
            guard let data = try? Data(contentsOf: url) else {
                return nil
            }
            return BackupAsset(filename: filename, data: data)
        }

        let package = BackupPackage(
            version: 1,
            exportedAt: .now,
            posts: posts,
            coverImageData: loadCoverImageData(),
            assets: assets
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        return try encoder.encode(package)
    }

    func importBackupData(_ data: Data) throws {
        let decoder = JSONDecoder()
        let package = try decoder.decode(BackupPackage.self, from: data)

        for asset in package.assets {
            let url = documentsDirectory.appendingPathComponent(asset.filename)
            try asset.data.write(to: url, options: .atomic)
        }

        try saveCoverImageData(package.coverImageData)
        posts = package.posts.sorted { $0.publishedAt > $1.publishedAt }
        try persist()
    }

    private func load() {
        let fileURL = documentsDirectory.appendingPathComponent(postsFileName)

        guard
            fileManager.fileExists(atPath: fileURL.path),
            let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([RecordEntry].self, from: data)
        else {
            posts = mockPosts()
            try? persist()
            return
        }

        posts = decoded
            .filter { !removedAuthors.contains($0.authorName) }
            .sorted { $0.publishedAt > $1.publishedAt }
        try? persist()
    }

    private func persist() throws {
        let data = try JSONEncoder().encode(posts)
        let fileURL = documentsDirectory.appendingPathComponent(postsFileName)
        try data.write(to: fileURL, options: .atomic)
    }

    private func saveImage(_ data: Data) throws -> String {
        let filename = "\(UUID().uuidString).jpg"
        let url = documentsDirectory.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return filename
    }

    private func saveVideo(_ sourceURL: URL) throws -> String {
        let pathExtension = sourceURL.pathExtension.isEmpty ? "mov" : sourceURL.pathExtension
        let filename = "\(UUID().uuidString).\(pathExtension)"
        let destinationURL = documentsDirectory.appendingPathComponent(filename)

        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }

        try fileManager.copyItem(at: sourceURL, to: destinationURL)
        return filename
    }

    private func latestCaptureDate(from imageDatas: [Data], videoURLs: [URL]) -> Date? {
        let imageDates = imageDatas.compactMap(captureDate(from:))
        let videoDates = videoURLs.compactMap(videoCaptureDate(from:))
        return (imageDates + videoDates).max()
    }

    private func resolvedLocationName(from imageDatas: [Data], videoURLs: [URL]) async -> String {
        if let coordinate = imageDatas.compactMap(imageCoordinate(from:)).first,
           let locationName = await reverseGeocodeName(for: coordinate) {
            return locationName
        }

        if let coordinate = videoURLs.compactMap(videoCoordinate(from:)).first,
           let locationName = await reverseGeocodeName(for: coordinate) {
            return locationName
        }

        return "上海"
    }

    private func captureDate(from imageData: Data) -> Date? {
        guard
            let source = CGImageSourceCreateWithData(imageData as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else {
            return nil
        }

        if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            if let original = exif[kCGImagePropertyExifDateTimeOriginal] as? String,
               let date = exifDateFormatter.date(from: original) {
                return date
            }

            if let digitized = exif[kCGImagePropertyExifDateTimeDigitized] as? String,
               let date = exifDateFormatter.date(from: digitized) {
                return date
            }
        }

        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           let timestamp = tiff[kCGImagePropertyTIFFDateTime] as? String,
           let date = exifDateFormatter.date(from: timestamp) {
            return date
        }

        return nil
    }

    private func imageCoordinate(from imageData: Data) -> CLLocationCoordinate2D? {
        guard
            let source = CGImageSourceCreateWithData(imageData as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any],
            let latitude = gps[kCGImagePropertyGPSLatitude] as? Double,
            let longitude = gps[kCGImagePropertyGPSLongitude] as? Double
        else {
            return nil
        }

        let latitudeRef = (gps[kCGImagePropertyGPSLatitudeRef] as? String) ?? "N"
        let longitudeRef = (gps[kCGImagePropertyGPSLongitudeRef] as? String) ?? "E"

        let signedLatitude = latitudeRef == "S" ? -latitude : latitude
        let signedLongitude = longitudeRef == "W" ? -longitude : longitude
        return CLLocationCoordinate2D(latitude: signedLatitude, longitude: signedLongitude)
    }

    private func videoCaptureDate(from videoURL: URL) -> Date? {
        let asset = AVURLAsset(url: videoURL)

        if let creationDate = asset.commonMetadata.first(where: { $0.commonKey == .commonKeyCreationDate }),
           let dateString = creationDate.stringValue {
            let isoFormatter = ISO8601DateFormatter()
            if let date = isoFormatter.date(from: dateString) {
                return date
            }
        }

        if let attributes = try? fileManager.attributesOfItem(atPath: videoURL.path) {
            return attributes[.creationDate] as? Date
        }

        return nil
    }

    private func videoCoordinate(from videoURL: URL) -> CLLocationCoordinate2D? {
        let asset = AVURLAsset(url: videoURL)
        let metadataItems = asset.metadata

        if let isoString = metadataItems.first(where: {
            $0.identifier == .quickTimeMetadataLocationISO6709 || $0.identifier == .quickTimeUserDataLocationISO6709
        })?.stringValue {
            return coordinateFromISO6709String(isoString)
        }

        return nil
    }

    private func coordinateFromISO6709String(_ value: String) -> CLLocationCoordinate2D? {
        let trimmed = value.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let pattern = #"^([+-]\d+(?:\.\d+)?)([+-]\d+(?:\.\d+)?)(?:([+-]\d+(?:\.\d+)?))?$"#

        guard
            let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
            let latitudeRange = Range(match.range(at: 1), in: trimmed),
            let longitudeRange = Range(match.range(at: 2), in: trimmed),
            let latitude = Double(trimmed[latitudeRange]),
            let longitude = Double(trimmed[longitudeRange])
        else {
            return nil
        }

        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    private func reverseGeocodeName(for coordinate: CLLocationCoordinate2D) async -> String? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let geocoder = CLGeocoder()

        guard let placemarks = try? await geocoder.reverseGeocodeLocation(location),
              let placemark = placemarks.first else {
            return nil
        }

        let preferredParts: [String] = [
            placemark.locality,
            placemark.subLocality,
            placemark.name
        ].compactMap { value -> String? in
            guard let value, !value.isEmpty else { return nil }
            return value
        }

        if !preferredParts.isEmpty {
            var uniqueParts: [String] = []

            for part in preferredParts {
                if !uniqueParts.contains(part) {
                    uniqueParts.append(part)
                }
            }

            return uniqueParts.joined(separator: " · ")
        }

        if let administrativeArea = placemark.administrativeArea, !administrativeArea.isEmpty {
            return administrativeArea
        }

        if let country = placemark.country, !country.isEmpty {
            return country
        }

        return nil
    }

    private var exifDateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter
    }

    private func mockPosts() -> [RecordEntry] {
        []
    }

    private var documentsDirectory: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
}
