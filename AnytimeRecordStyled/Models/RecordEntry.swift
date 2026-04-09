import Foundation

struct FeedComment: Codable, Identifiable, Hashable {
    let id: UUID
    let author: String
    let content: String

    init(id: UUID = UUID(), author: String, content: String) {
        self.id = id
        self.author = author
        self.content = content
    }
}

struct RecordEntry: Codable, Identifiable, Hashable {
    let id: UUID
    let authorName: String
    let authorAvatar: String
    let text: String
    let imageFilenames: [String]
    let videoFilenames: [String]
    let location: String?
    let publishedAt: Date
    var likedByMe: Bool
    var likes: [String]
    var comments: [FeedComment]

    init(
        id: UUID = UUID(),
        authorName: String,
        authorAvatar: String,
        text: String,
        imageFilenames: [String] = [],
        videoFilenames: [String] = [],
        location: String? = nil,
        publishedAt: Date = .now,
        likedByMe: Bool = false,
        likes: [String] = [],
        comments: [FeedComment] = []
    ) {
        self.id = id
        self.authorName = authorName
        self.authorAvatar = authorAvatar
        self.text = text
        self.imageFilenames = imageFilenames
        self.videoFilenames = videoFilenames
        self.location = location
        self.publishedAt = publishedAt
        self.likedByMe = likedByMe
        self.likes = likes
        self.comments = comments
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case authorName
        case authorAvatar
        case text
        case imageFilenames
        case videoFilenames
        case location
        case publishedAt
        case likedByMe
        case likes
        case comments
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        authorName = try container.decode(String.self, forKey: .authorName)
        authorAvatar = try container.decode(String.self, forKey: .authorAvatar)
        text = try container.decode(String.self, forKey: .text)
        imageFilenames = try container.decodeIfPresent([String].self, forKey: .imageFilenames) ?? []
        videoFilenames = try container.decodeIfPresent([String].self, forKey: .videoFilenames) ?? []
        location = try container.decodeIfPresent(String.self, forKey: .location)
        publishedAt = try container.decode(Date.self, forKey: .publishedAt)
        likedByMe = try container.decodeIfPresent(Bool.self, forKey: .likedByMe) ?? false
        likes = try container.decodeIfPresent([String].self, forKey: .likes) ?? []
        comments = try container.decodeIfPresent([FeedComment].self, forKey: .comments) ?? []
    }
}
