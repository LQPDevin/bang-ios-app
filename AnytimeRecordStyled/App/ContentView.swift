import AVKit
import CoreTransferable
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct PickedVideoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let fileManager = FileManager.default
            let copiedURL = fileManager.temporaryDirectory.appendingPathComponent(
                "\(UUID().uuidString).\(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)"
            )

            if fileManager.fileExists(atPath: copiedURL.path) {
                try fileManager.removeItem(at: copiedURL)
            }

            try fileManager.copyItem(at: received.file, to: copiedURL)
            return Self(url: copiedURL)
        }
    }
}

private struct ImagePreviewContext: Identifiable {
    let filenames: [String]
    let startIndex: Int

    var id: String {
        "\(filenames.joined(separator: "|"))-\(startIndex)"
    }
}

private struct VideoPreviewContext: Identifiable {
    let filename: String

    var id: String {
        filename
    }
}

private struct MonthFilter: Identifiable, Hashable {
    let year: Int
    let month: Int

    var id: String {
        "\(year)-\(month)"
    }

    var label: String {
        "\(year)年\(month)月"
    }
}

private struct ComposerImageDropDelegate: DropDelegate {
    let item: Data
    @Binding var items: [Data]
    @Binding var draggedItem: Data?

    func dropEntered(info: DropInfo) {
        guard let draggedItem,
              draggedItem != item,
              let fromIndex = items.firstIndex(of: draggedItem),
              let toIndex = items.firstIndex(of: item) else {
            return
        }

        if items[toIndex] != draggedItem {
            withAnimation(.easeInOut(duration: 0.2)) {
                items.move(
                    fromOffsets: IndexSet(integer: fromIndex),
                    toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex
                )
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedItem = nil
        return true
    }
}

struct ContentView: View {
    @StateObject private var store = RecordStore()
    @State private var path = NavigationPath()
    @State private var isShowingComposer = false
    @State private var commentTarget: RecordEntry?
    @State private var editingPost: RecordEntry?
    @State private var previewContext: ImagePreviewContext?
    @State private var videoPreviewContext: VideoPreviewContext?
    @State private var draft = RecordDraft()
    @State private var editDraft = RecordDraft()
    @State private var selectedMediaItems: [PhotosPickerItem] = []
    @State private var selectedImageDatas: [Data] = []
    @State private var draggedComposerImage: Data?
    @State private var selectedVideoURLs: [URL] = []
    @State private var coverPhotoItem: PhotosPickerItem?
    @State private var coverImageData: Data?
    @State private var isShowingCoverPicker = false
    @State private var showsCoverActions = false
    @State private var isExportingBackup = false
    @State private var isImportingBackup = false
    @State private var backupDocument = BackupDocument(data: Data())
    @State private var pendingBackupImportURL: URL?
    @State private var isShowingMonthFilter = false
    @State private var selectedMonthFilter: MonthFilter?
    @State private var commentText = ""
    @State private var statusMessage: String?
    @State private var pendingDeletionPost: RecordEntry?

    private let coverHeight: CGFloat = 280

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottomTrailing) {
                LinearGradient(
                    colors: [
                        Color(red: 0.10, green: 0.10, blue: 0.09),
                        Color(red: 0.16, green: 0.14, blue: 0.10),
                        Color(red: 0.11, green: 0.13, blue: 0.12)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 0) {
                        coverHeader
                        feedList
                    }
                    .padding(.bottom, 96)
                }

                publishButton
            }
            .overlay(alignment: .top) {
                if let statusMessage {
                    Text(statusMessage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.75))
                        .clipShape(Capsule())
                        .padding(.top, 12)
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $isShowingComposer) {
                composerSheet
            }
            .sheet(item: $editingPost) { post in
                editMomentSheet(for: post)
            }
            .sheet(item: $commentTarget) { post in
                commentSheet(for: post)
            }
            .confirmationDialog(
                "删除这条朋友圈？",
                isPresented: Binding(
                    get: { pendingDeletionPost != nil },
                    set: { if !$0 { pendingDeletionPost = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    confirmDeletePost()
                }

                Button("取消", role: .cancel) {
                    pendingDeletionPost = nil
                }
            } message: {
                Text("删除后将无法恢复。")
            }
            .confirmationDialog(
                "按日期筛选",
                isPresented: $isShowingMonthFilter,
                titleVisibility: .visible
            ) {
                Button("查看全部") {
                    selectedMonthFilter = nil
                }

                ForEach(availableMonthFilters) { filter in
                    Button(filter.label) {
                        selectedMonthFilter = filter
                    }
                }

                Button("取消", role: .cancel) {}
            }
            .confirmationDialog(
                "导入备份会覆盖当前 App 内已有内容，是否继续？",
                isPresented: Binding(
                    get: { pendingBackupImportURL != nil },
                    set: { if !$0 { pendingBackupImportURL = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("继续导入", role: .destructive) {
                    confirmBackupImport()
                }

                Button("取消", role: .cancel) {
                    pendingBackupImportURL = nil
                }
            }
            .fullScreenCover(item: $previewContext) { context in
                imagePreviewSheet(context: context)
            }
            .fullScreenCover(item: $videoPreviewContext) { context in
                videoPreviewSheet(context: context)
            }
            .fileExporter(
                isPresented: $isExportingBackup,
                document: backupDocument,
                contentType: .json,
                defaultFilename: backupFileName
            ) { result in
                switch result {
                case .success:
                    flashStatus("备份已导出")
                case .failure:
                    flashStatus("导出备份失败")
                }
            }
            .fileImporter(
                isPresented: $isImportingBackup,
                allowedContentTypes: [.json]
            ) { result in
                handleBackupImport(result)
            }
            .photosPicker(isPresented: $isShowingCoverPicker, selection: $coverPhotoItem, matching: .images)
            .navigationDestination(for: UUID.self) { postID in
                if let post = store.posts.first(where: { $0.id == postID }) {
                    momentDetailView(for: post)
                }
            }
        }
        .task(id: selectedMediaItems) {
            await loadSelectedMedia()
        }
        .task(id: coverPhotoItem) {
            await loadCoverImage()
        }
        .task {
            if coverImageData == nil {
                coverImageData = store.loadCoverImageData()
            }
        }
    }

    private var coverHeader: some View {
        ZStack(alignment: .bottomTrailing) {
            coverBackground
                .frame(height: coverHeight)
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 0.35) {
                    revealCoverActions()
                }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("棒！")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                    Text("记录我们闪光的日子～")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.top, 72)
            }
            .overlay(alignment: .topTrailing) {
                if showsCoverActions {
                    Button {
                        isShowingCoverPicker = true
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(.ultraThinMaterial.opacity(0.75))
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(0.35), lineWidth: 1)
                            )
                            .clipShape(Circle())
                            .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 6)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 64)
                    .padding(.trailing, 20)
                    .transition(.scale(scale: 0.88).combined(with: .opacity))
                }
            }

            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .trailing, spacing: 6) {
                    Text(store.currentUserName)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                    Text("今天也值得发一条朋友圈")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                }

                avatarView(letter: store.currentUserAvatar, size: 56, background: Color.white, foreground: Color.black.opacity(0.78))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(.white, lineWidth: 2.5)
                    )
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
        }
        .animation(.easeInOut(duration: 0.2), value: showsCoverActions)
    }

    private var coverBackground: some View {
        ZStack {
            if let coverUIImage {
                Image(uiImage: coverUIImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: coverHeight)
                    .clipped()

                LinearGradient(
                    colors: [
                        Color.black.opacity(0.35),
                        Color.black.opacity(0.12)
                    ],
                    startPoint: .bottomLeading,
                    endPoint: .topTrailing
                )
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.20, green: 0.27, blue: 0.38),
                        Color(red: 0.32, green: 0.42, blue: 0.55),
                        Color(red: 0.62, green: 0.72, blue: 0.80)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .clipShape(Rectangle())
    }

    private var feedList: some View {
        LazyVStack(spacing: 14) {
            Color.clear.frame(height: 18)

            HStack {
                Button {
                    isShowingMonthFilter = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar")
                        Text(selectedMonthFilter?.label ?? "全部日期")
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(red: 0.86, green: 0.91, blue: 0.80))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.06))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Menu {
                    Button("导出备份") {
                        exportBackup()
                    }

                    Button("导入恢复") {
                        isImportingBackup = true
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "externaldrive")
                        Text("备份")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(red: 0.86, green: 0.91, blue: 0.80))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.06))
                    .clipShape(Capsule())
                }
            }

            ForEach(filteredPosts) { post in
                postCard(post)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 22)
    }

    private func postCard(_ post: RecordEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cardDateString(from: post.publishedAt))
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 0.86, green: 0.91, blue: 0.80))

                        Text(weekdayString(from: post.publishedAt))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.5))
                    }

                    Spacer()
                }

                Button {
                    openDetail(for: post)
                } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(summaryLine(for: post))
                            .font(.body)
                            .foregroundStyle(.white)
                            .lineSpacing(5)

                        journalMediaPreview(for: post)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                HStack(alignment: .center, spacing: 14) {
                    Label(detailedLocationText(for: post), systemImage: "mappin.and.ellipse")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(red: 0.86, green: 0.91, blue: 0.80))

                    if post.authorName == store.currentUserName {
                        Button {
                            beginEditing(post)
                        } label: {
                            Image(systemName: "pencil")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.white.opacity(0.74))
                        }
                        .buttonStyle(.plain)
                    }

                    if post.authorName == store.currentUserName {
                        Button {
                            pendingDeletionPost = post
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.white.opacity(0.68))
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()
                }

                if !post.likes.isEmpty || !post.comments.isEmpty {
                    socialPanel(for: post)
                }
            }

        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.16, green: 0.20, blue: 0.17),
                            Color(red: 0.15, green: 0.18, blue: 0.14)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func postBody(_ post: RecordEntry, imageSize: CGFloat, useCarouselForMultipleImages: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !post.text.isEmpty {
                Text(post.text)
                    .font(.body)
                    .foregroundStyle(.white)
                    .lineSpacing(5)
            }

            if !post.videoFilenames.isEmpty {
                videoScroller(for: post)
            }

            if !post.imageFilenames.isEmpty {
                if useCarouselForMultipleImages && post.imageFilenames.count > 1 {
                    imageCarousel(for: post)
                } else {
                    imageGrid(for: post, imageSize: imageSize)
                }
            }

            if let location = post.location, !location.isEmpty {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.6))
            }
        }
    }

    @ViewBuilder
    private func journalMediaPreview(for post: RecordEntry) -> some View {
        if !post.videoFilenames.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(post.videoFilenames, id: \.self) { filename in
                        compactVideoCard(filename: filename)
                    }
                }
            }
        }

        if !post.imageFilenames.isEmpty {
            compactImageGrid(for: post)
        }
    }

    private func compactImageGrid(for post: RecordEntry) -> some View {
        let items = Array(post.imageFilenames.prefix(9).enumerated())
        let columnCount = min(3, max(1, items.count))

        return GeometryReader { geometry in
            let totalSpacing = CGFloat(max(0, columnCount - 1)) * 8
            let itemSize = max(68, floor((geometry.size.width - totalSpacing) / CGFloat(columnCount)))
            let rowCount = max(1, Int(ceil(Double(items.count) / Double(columnCount))))
            let gridHeight = CGFloat(rowCount) * itemSize + CGFloat(max(0, rowCount - 1)) * 8
            let columns = Array(repeating: GridItem(.fixed(itemSize), spacing: 8), count: columnCount)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(items, id: \.offset) { item in
                    compactImageButton(
                        filename: item.element,
                        filenames: post.imageFilenames,
                        index: item.offset,
                        itemSize: itemSize
                    )
                }
            }
            .frame(height: gridHeight, alignment: .topLeading)
        }
        .frame(height: {
            let screenWidth = UIScreen.main.bounds.width
            let availableWidth = max(120, screenWidth - 20 - 28 - 12 - 8)
            let totalSpacing = CGFloat(max(0, columnCount - 1)) * 8
            let itemSize = max(68, floor((availableWidth - totalSpacing) / CGFloat(columnCount)))
            let rowCount = max(1, Int(ceil(Double(items.count) / Double(columnCount))))
            return CGFloat(rowCount) * itemSize + CGFloat(max(0, rowCount - 1)) * 8
        }())
    }

    private func compactImageButton(filename: String, filenames: [String], index: Int, itemSize: CGFloat) -> some View {
        Group {
            if let data = store.imageData(for: filename),
               let image = UIImage(data: data) {
                Button {
                    showImagePreview(filenames: filenames, startIndex: index)
                } label: {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: itemSize, height: itemSize)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func compactVideoCard(filename: String) -> some View {
        Button {
            showVideoPreview(filename: filename)
        } label: {
            ZStack {
                if let image = videoThumbnail(for: store.videoURL(for: filename)) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.black.opacity(0.18))
                }

                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.14))

                Image(systemName: "play.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.white)
            }
            .frame(width: 96, height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func imageCarousel(for post: RecordEntry) -> some View {
        TabView {
            ForEach(Array(post.imageFilenames.enumerated()), id: \.offset) { item in
                let index = item.offset
                let filename = item.element

                Button {
                    showImagePreview(filenames: post.imageFilenames, startIndex: index)
                } label: {
                    ZStack {
                        if let data = store.imageData(for: filename),
                           let image = UIImage(data: data) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity)
                                .frame(height: 260)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.gray.opacity(0.15))
                                .frame(height: 260)
                        }

                        VStack {
                            HStack {
                                Spacer()
                            }

                            Spacer()

                            HStack {
                                Spacer()

                                Text("\(index + 1) / \(post.imageFilenames.count)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.black.opacity(0.42))
                                    .clipShape(Capsule())
                            }
                        }
                        .padding(12)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 260)
        .tabViewStyle(.page(indexDisplayMode: .automatic))
    }

    private func imageGrid(for post: RecordEntry) -> some View {
        imageGrid(for: post, imageSize: gridImageSize(for: post.imageFilenames.count))
    }

    private func imageGrid(for post: RecordEntry, imageSize: CGFloat) -> some View {
        Group {
            if post.imageFilenames.count == 2 {
                HStack(spacing: 8) {
                    ForEach(Array(post.imageFilenames.enumerated()), id: \.offset) { item in
                        gridImageButton(filename: item.element, filenames: post.imageFilenames, index: item.offset, imageSize: imageSize)
                    }
                }
            } else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: min(3, max(1, post.imageFilenames.count)))

                LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                    ForEach(Array(post.imageFilenames.enumerated()), id: \.offset) { item in
                        gridImageButton(filename: item.element, filenames: post.imageFilenames, index: item.offset, imageSize: imageSize)
                    }
                }
            }
        }
    }

    private func gridImageButton(filename: String, filenames: [String], index: Int, imageSize: CGFloat) -> some View {
        Group {
            if let data = store.imageData(for: filename),
               let image = UIImage(data: data) {
                Button {
                    showImagePreview(filenames: filenames, startIndex: index)
                } label: {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: imageSize, height: imageSize)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func socialPanel(for post: RecordEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !post.likes.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "heart.fill")
                        .font(.caption)
                        .foregroundStyle(Color(red: 0.98, green: 0.76, blue: 0.36))
                        .padding(.top, 2)

                    Text(post.likes.joined(separator: "、"))
                        .font(.caption)
                        .foregroundStyle(Color(red: 0.99, green: 0.86, blue: 0.58))
                }
            }

            if !post.comments.isEmpty {
                ForEach(post.comments) { comment in
                    Text("\(comment.author)：\(comment.content)")
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.84))
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func videoScroller(for post: RecordEntry) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(post.videoFilenames, id: \.self) { filename in
                    videoCard(filename: filename)
                }
            }
        }
    }

    private func videoCard(filename: String) -> some View {
        Button {
            showVideoPreview(filename: filename)
        } label: {
            ZStack {
                if let image = videoThumbnail(for: store.videoURL(for: filename)) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.black.opacity(0.12))
                }

                LinearGradient(
                    colors: [Color.black.opacity(0.06), Color.black.opacity(0.34)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Image(systemName: "play.circle.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.28), radius: 8, x: 0, y: 4)
            }
            .frame(width: 220, height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .topLeading) {
                Label("点开全屏", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.38))
                    .clipShape(Capsule())
                    .padding(10)
            }
        }
        .buttonStyle(.plain)
    }

    private var publishButton: some View {
        Button {
            resetComposer()
            isShowingComposer = true
        } label: {
            Label("记下这一刻", systemImage: "camera.on.rectangle")
                .font(.body.weight(.bold))
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(Color(red: 0.10, green: 0.12, blue: 0.16))
                .foregroundStyle(.white)
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.18), radius: 14, x: 0, y: 8)
        }
        .padding(.trailing, 18)
        .padding(.bottom, 28)
    }

    private var composerSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("文字内容")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.7))

                        TextField("写下这一刻的心情...", text: $draft.text, axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(.body)
                            .foregroundStyle(.white)
                            .lineLimit(5...10)

                        PhotosPicker(selection: $selectedMediaItems, maxSelectionCount: 20, matching: .any(of: [.images, .videos])) {
                            HStack {
                                Image(systemName: "photo.on.rectangle.angled")
                                Text(selectedImageDatas.isEmpty && selectedVideoURLs.isEmpty ? "选择照片或视频" : "继续添加内容")
                            }
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color(red: 0.90, green: 0.95, blue: 0.88))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        if !selectedImageDatas.isEmpty || !selectedVideoURLs.isEmpty {
                            Rectangle()
                                .fill(Color.white.opacity(0.08))
                                .frame(height: 1)

                            Text("已选内容")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color(red: 0.90, green: 0.95, blue: 0.88))

                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(92), spacing: 10), count: 3), alignment: .leading, spacing: 10) {
                                ForEach(Array(selectedImageDatas.enumerated()), id: \.offset) { item in
                                    composerImagePreview(data: item.element, index: item.offset)
                                }

                                ForEach(Array(selectedVideoURLs.enumerated()), id: \.offset) { item in
                                    composerVideoPreview(url: item.element)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if !selectedImageDatas.isEmpty {
                                Text("已选照片可删除，也可以直接长按拖拽调整顺序")
                                    .font(.caption)
                                    .foregroundStyle(Color.white.opacity(0.58))
                            }

                            mediaCaptureTimeHint
                        }
                    }
                    .padding(20)
                    .background(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.16, green: 0.20, blue: 0.17),
                                        Color(red: 0.14, green: 0.17, blue: 0.14)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )
                    .padding(.horizontal, 14)
                    .padding(.top, 18)

                    Spacer(minLength: 120)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.10, green: 0.10, blue: 0.09),
                        Color(red: 0.16, green: 0.14, blue: 0.10),
                        Color(red: 0.11, green: 0.13, blue: 0.12)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        isShowingComposer = false
                    }
                    .foregroundStyle(Color.white.opacity(0.86))
                }

                ToolbarItem(placement: .principal) {
                    Text("记下这一刻")
                        .font(.headline)
                        .foregroundStyle(.white)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        publishMoment()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(red: 0.90, green: 0.95, blue: 0.88))
                    .disabled(!canPublish)
                }
            }
        }
    }

    private func commentSheet(for post: RecordEntry) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("评论给 \(post.authorName)")
                    .font(.headline)

                TextField("写下你的评论", text: $commentText, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...6)

                Spacer()
            }
            .padding(20)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        commentTarget = nil
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("发送") {
                        store.addComment(commentText, to: post.id)
                        commentTarget = nil
                        flashStatus("评论已发送")
                    }
                    .disabled(commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.height(240)])
    }

    private func momentDetailView(for post: RecordEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 14) {
                        avatarView(letter: post.authorAvatar, size: 54, background: Color.white, foreground: Color.black.opacity(0.78))

                        VStack(alignment: .leading, spacing: 6) {
                            Text(post.authorName)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)

                            Text(fullTimestamp(post.publishedAt))
                                .font(.subheadline)
                                .foregroundStyle(Color.white.opacity(0.6))
                        }

                        Spacer()

                        VStack(spacing: 2) {
                            Text(cardDateString(from: post.publishedAt))
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 0.86, green: 0.91, blue: 0.80))

                            Text(weekdayString(from: post.publishedAt))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.white.opacity(0.5))
                        }
                    }

                    if post.authorName == store.currentUserName {
                        Button {
                            beginEditing(post)
                        } label: {
                            Label("编辑这条内容", systemImage: "pencil")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color(red: 0.90, green: 0.95, blue: 0.88))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.06))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 1)

                    postBody(post, imageSize: 110, useCarouselForMultipleImages: true)
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.16, green: 0.20, blue: 0.17),
                                    Color(red: 0.14, green: 0.17, blue: 0.14)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )

                if !post.likes.isEmpty || !post.comments.isEmpty {
                    socialPanel(for: post)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 18)
            .padding(.bottom, 28)
        }
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.10, green: 0.10, blue: 0.09),
                    Color(red: 0.16, green: 0.14, blue: 0.10),
                    Color(red: 0.11, green: 0.13, blue: 0.12)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .navigationTitle("详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func editMomentSheet(for post: RecordEntry) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    TextField("修改这条内容...", text: $editDraft.text, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.body)
                        .foregroundStyle(.white)
                        .lineLimit(5...10)

                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 1)

                    if !post.imageFilenames.isEmpty || !post.videoFilenames.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(Array(post.imageFilenames.enumerated()), id: \.offset) { item in
                                    if let data = store.imageData(for: item.element),
                                       let image = UIImage(data: data) {
                                        Image(uiImage: image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 92, height: 92)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                }

                                ForEach(Array(post.videoFilenames.enumerated()), id: \.offset) { item in
                                    composerVideoPreview(url: store.videoURL(for: item.element))
                                }
                            }
                        }

                        Text("当前图片和视频会保留，本次可修改正文内容。")
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.6))
                    }
                }
                .padding(20)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.16, green: 0.20, blue: 0.17),
                                    Color(red: 0.14, green: 0.17, blue: 0.14)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
                .padding(.horizontal, 14)
                .padding(.top, 18)

                Spacer()
            }
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.10, green: 0.10, blue: 0.09),
                        Color(red: 0.16, green: 0.14, blue: 0.10),
                        Color(red: 0.11, green: 0.13, blue: 0.12)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        editingPost = nil
                    }
                    .foregroundStyle(Color.white.opacity(0.86))
                }

                ToolbarItem(placement: .principal) {
                    Text("编辑内容")
                        .font(.headline)
                        .foregroundStyle(.white)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        saveEditedMoment(post)
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(red: 0.90, green: 0.95, blue: 0.88))
                }
            }
        }
    }

    private func imagePreviewSheet(context: ImagePreviewContext) -> some View {
        ImagePreviewScreen(
            context: context,
            imageProvider: { filename in
                store.imageData(for: filename).flatMap(UIImage.init(data:))
            },
            dismiss: {
                previewContext = nil
            }
        )
    }

    private func videoPreviewSheet(context: VideoPreviewContext) -> some View {
        VideoPreviewScreen(
            videoURL: store.videoURL(for: context.filename),
            dismiss: {
                videoPreviewContext = nil
            }
        )
    }

    private var canPublish: Bool {
        draft.hasText || !selectedImageDatas.isEmpty || !selectedVideoURLs.isEmpty
    }

    private var mediaCaptureTimeHint: some View {
        Group {
            if let range = store.captureDateRange(from: selectedImageDatas) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("将使用图片拍摄时间", systemImage: "clock.badge.checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(red: 0.90, green: 0.95, blue: 0.88))

                    if range.earliest == range.latest {
                        Text("拍摄时间：\(range.latest.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.62))
                    } else {
                        Text("最早：\(range.earliest.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.62))

                        Text("最晚：\(range.latest.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.62))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else if !selectedVideoURLs.isEmpty {
                Label("视频可多条发布，时长不受限制，将优先使用视频创建时间，没有则使用当前时间", systemImage: "video.badge.plus")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.62))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Label("未读取到拍摄时间，将使用当前时间发布", systemImage: "clock.badge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.62))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func publishMoment() {
        Task {
            do {
                try await store.publishPost(
                    text: draft.trimmedText,
                    imageDatas: selectedImageDatas,
                    videoURLs: selectedVideoURLs
                )
                isShowingComposer = false
                flashStatus("朋友圈发布成功")
                resetComposer()
            } catch {
                flashStatus("发布失败，请重试")
            }
        }
    }

    private func beginEditing(_ post: RecordEntry) {
        editDraft.text = post.text
        editingPost = post
    }

    private func saveEditedMoment(_ post: RecordEntry) {
        store.updatePost(post.id, text: editDraft.text)
        editingPost = nil
        flashStatus("内容已更新")
    }

    private func exportBackup() {
        do {
            backupDocument = BackupDocument(data: try store.exportBackupData())
            isExportingBackup = true
        } catch {
            flashStatus("导出备份失败")
        }
    }

    private func handleBackupImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            pendingBackupImportURL = url
        case .failure:
            flashStatus("导入恢复失败")
        }
    }

    private func confirmBackupImport() {
        guard let url = pendingBackupImportURL else {
            return
        }

        let shouldStop = url.startAccessingSecurityScopedResource()
        defer {
            if shouldStop {
                url.stopAccessingSecurityScopedResource()
            }
            pendingBackupImportURL = nil
        }

        do {
            let data = try Data(contentsOf: url)
            try store.importBackupData(data)
            coverImageData = store.loadCoverImageData()
            flashStatus("备份已恢复")
        } catch {
            flashStatus("导入恢复失败")
        }
    }

    private func resetComposer() {
        draft = RecordDraft()
        selectedMediaItems = []
        selectedImageDatas = []
        selectedVideoURLs = []
    }

    private func loadSelectedMedia() async {
        guard !selectedMediaItems.isEmpty else {
            selectedImageDatas = []
            selectedVideoURLs = []
            return
        }

        var loadedImages: [Data] = []
        var loadedVideos: [URL] = []

        for item in selectedMediaItems {
            let contentTypes = item.supportedContentTypes

            if contentTypes.contains(where: { $0.conforms(to: .image) }) {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    loadedImages.append(data)
                }
                continue
            }

            if contentTypes.contains(where: { $0.conforms(to: .movie) || $0.conforms(to: .video) }) {
                if let video = try? await item.loadTransferable(type: PickedVideoFile.self) {
                    loadedVideos.append(video.url)
                }
            }
        }

        selectedImageDatas = loadedImages
        selectedVideoURLs = loadedVideos
    }

    private func loadCoverImage() async {
        guard let coverPhotoItem else {
            return
        }

        if let data = try? await coverPhotoItem.loadTransferable(type: Data.self) {
            coverImageData = data
            try? store.saveCoverImageData(data)
            showsCoverActions = false
            flashStatus("背景已更新")
        } else {
            flashStatus("背景更新失败")
        }
    }

    private func revealCoverActions() {
        showsCoverActions = true

        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if showsCoverActions {
                showsCoverActions = false
            }
        }
    }

    private func flashStatus(_ text: String) {
        statusMessage = text

        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if statusMessage == text {
                statusMessage = nil
            }
        }
    }

    private func gridImageSize(for count: Int) -> CGFloat {
        count == 1 ? 210 : 104
    }

    private func summaryLine(for post: RecordEntry) -> String {
        if !post.text.isEmpty {
            return post.text
        }

        if !post.videoFilenames.isEmpty {
            return "今天拍下了 \(post.videoFilenames.count) 段视频，想把这一刻完整留下来。"
        }

        if !post.imageFilenames.isEmpty {
            return "记录了 \(post.imageFilenames.count) 张照片，把日常装进今天的卡片里。"
        }

        return "把今天的心情和片段安静地写进这一页。"
    }

    private func detailedLocationText(for post: RecordEntry) -> String {
        let trimmed = (post.location ?? "上海").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "上海" : trimmed
    }

    private var availableMonthFilters: [MonthFilter] {
        var seen = Set<MonthFilter>()
        var ordered: [MonthFilter] = []
        let calendar = Calendar.current

        for post in store.posts {
            let components = calendar.dateComponents([.year, .month], from: post.publishedAt)
            guard let year = components.year, let month = components.month else {
                continue
            }

            let filter = MonthFilter(year: year, month: month)
            if seen.insert(filter).inserted {
                ordered.append(filter)
            }
        }

        return ordered.sorted {
            if $0.year == $1.year {
                return $0.month > $1.month
            }
            return $0.year > $1.year
        }
    }

    private var filteredPosts: [RecordEntry] {
        guard let selectedMonthFilter else {
            return store.posts
        }

        let calendar = Calendar.current
        return store.posts.filter { post in
            let components = calendar.dateComponents([.year, .month], from: post.publishedAt)
            return components.year == selectedMonthFilter.year && components.month == selectedMonthFilter.month
        }
    }

    private var backupFileName: String {
        "bang-backup-\(backupDateFormatter.string(from: .now))"
    }

    private func cardDateString(from date: Date) -> String {
        cardDateFormatter.string(from: date)
    }

    private func weekdayString(from date: Date) -> String {
        weekdayFormatter.string(from: date)
    }

    private func fullTimestamp(_ date: Date) -> String {
        fullDateFormatter.string(from: date)
    }

    private var fullDateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy年MM月dd日 HH:mm:ss"
        return formatter
    }

    private var cardDateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy/MM/dd"
        return formatter
    }

    private var weekdayFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = .current
        formatter.dateFormat = "E"
        return formatter
    }

    private var backupDateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }

    private func openDetail(for post: RecordEntry) {
        path.append(post.id)
    }

    private func showImagePreview(filenames: [String], startIndex: Int) {
        previewContext = ImagePreviewContext(filenames: filenames, startIndex: startIndex)
    }

    private func showVideoPreview(filename: String) {
        videoPreviewContext = VideoPreviewContext(filename: filename)
    }

    private func confirmDeletePost() {
        guard let post = pendingDeletionPost else {
            return
        }

        store.deletePost(post.id)
        pendingDeletionPost = nil

        if path.count > 0 {
            path.removeLast()
        }

        flashStatus("朋友圈已删除")
    }

    private func avatarView(letter: String, size: CGFloat, background: Color, foreground: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .fill(background)

            Text(letter)
                .font(.system(size: size * 0.36, weight: .bold, design: .rounded))
                .foregroundStyle(foreground)
        }
        .frame(width: size, height: size)
    }

    private var coverUIImage: UIImage? {
        guard let coverImageData else {
            return nil
        }

        return UIImage(data: coverImageData)
    }

    private func composerVideoPreview(url: URL) -> some View {
        ZStack {
            if let image = videoThumbnail(for: url) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(0.08))

                Image(systemName: "video.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }

            Image(systemName: "play.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 6, x: 0, y: 2)
        }
        .frame(width: 92, height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func composerImagePreview(data: Data, index: Int) -> some View {
        ZStack(alignment: .topTrailing) {
            if let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 92, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Button {
                removeSelectedImage(at: index)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(Color.black.opacity(0.55))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(6)
        }
        .overlay(alignment: .bottomLeading) {
            Text("\(index + 1)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.45))
                .clipShape(Capsule())
                .padding(6)
        }
        .opacity(draggedComposerImage == data ? 0.75 : 1)
        .scaleEffect(draggedComposerImage == data ? 0.96 : 1)
        .onDrag {
            draggedComposerImage = data
            return NSItemProvider(object: NSString(string: "\(index)"))
        }
        .onDrop(of: [UTType.text], delegate: ComposerImageDropDelegate(
            item: data,
            items: $selectedImageDatas,
            draggedItem: $draggedComposerImage
        ))
    }

    private func removeSelectedImage(at index: Int) {
        guard selectedImageDatas.indices.contains(index) else {
            return
        }

        selectedImageDatas.remove(at: index)
    }

    private func videoThumbnail(for url: URL) -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true

        guard let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) else {
            return nil
        }

        return UIImage(cgImage: cgImage)
    }
}

private struct ImagePreviewScreen: View {
    let context: ImagePreviewContext
    let imageProvider: (String) -> UIImage?
    let dismiss: () -> Void

    @State private var selection: Int
    @State private var dismissOffsetY: CGFloat = 0
    @State private var zoomingImageIndex: Int?

    init(
        context: ImagePreviewContext,
        imageProvider: @escaping (String) -> UIImage?,
        dismiss: @escaping () -> Void
    ) {
        self.context = context
        self.imageProvider = imageProvider
        self.dismiss = dismiss
        _selection = State(initialValue: context.startIndex)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black
                .opacity(backgroundOpacity)
                .ignoresSafeArea()

            TabView(selection: $selection) {
                ForEach(Array(context.filenames.enumerated()), id: \.offset) { item in
                    let index = item.offset
                    let filename = item.element

                    ZStack {
                        Color.black.ignoresSafeArea()

                        if let image = imageProvider(filename) {
                            ZoomableImageView(
                                image: image,
                                isZoomed: Binding(
                                    get: { zoomingImageIndex == index },
                                    set: { isZoomed in
                                        zoomingImageIndex = isZoomed ? index : nil
                                    }
                                ),
                                dismissOffsetY: $dismissOffsetY,
                                dismiss: dismiss
                            )
                                .padding(.horizontal, 12)
                        } else {
                            ProgressView()
                                .tint(.white)
                        }
                    }
                    .tag(index)
                }
            }
            .offset(y: dismissOffsetY)
            .tabViewStyle(.page(indexDisplayMode: .always))
            .onChange(of: selection) { _ in
                zoomingImageIndex = nil
            }

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(Color.white.opacity(0.14))
                    .clipShape(Circle())
            }
            .padding(.top, 18)
            .padding(.trailing, 18)
        }
        .overlay(alignment: .bottom) {
            Text("\(selection + 1) / \(max(context.filenames.count, 1))")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.14))
                .clipShape(Capsule())
                .padding(.bottom, 28)
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: dismissOffsetY)
        .statusBarHidden()
    }

    private var backgroundOpacity: Double {
        let progress = min(abs(dismissOffsetY) / 240, 1)
        return max(0.35, 1 - progress * 0.65)
    }
}

private struct VideoPreviewScreen: View {
    let videoURL: URL
    let dismiss: () -> Void

    @State private var player: AVPlayer

    init(videoURL: URL, dismiss: @escaping () -> Void) {
        self.videoURL = videoURL
        self.dismiss = dismiss
        _player = State(initialValue: AVPlayer(url: videoURL))
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            VideoPlayer(player: player)
                .ignoresSafeArea()
        }
        .overlay(alignment: .topLeading) {
            Text("全屏播放")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.12))
                .clipShape(Capsule())
                .padding(.top, 18)
                .padding(.leading, 18)
        }
        .overlay(alignment: .topTrailing) {
            Button {
                player.pause()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(Color.white.opacity(0.14))
                    .clipShape(Circle())
            }
            .padding(.top, 18)
            .padding(.trailing, 18)
        }
        .onAppear {
            player.play()
        }
        .onDisappear {
            player.pause()
        }
        .statusBarHidden()
    }
}

private struct ZoomableImageView: View {
    let image: UIImage
    @Binding var isZoomed: Bool
    @Binding var dismissOffsetY: CGFloat
    let dismiss: () -> Void

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    var body: some View {
        GeometryReader { geometry in
            baseImage(in: geometry.size)
        }
    }

    @ViewBuilder
    private func baseImage(in containerSize: CGSize) -> some View {
        let imageView = Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: containerSize.width, height: containerSize.height)
            .scaleEffect(scale)
            .offset(offset)
            .contentShape(Rectangle())
            .simultaneousGesture(magnificationGesture)
            .simultaneousGesture(doubleTapGesture(in: containerSize))
            .simultaneousGesture(singleTapGesture)
            .animation(.easeInOut(duration: 0.18), value: scale)
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: offset)
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: dismissOffsetY)

        if scale > 1.01 {
            imageView.simultaneousGesture(dragGesture(in: containerSize))
        } else {
            imageView
        }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let delta = value / lastScale
                lastScale = value
                scale = min(max(scale * delta, 1), 4)

                if scale <= 1.02 {
                    offset = .zero
                    lastOffset = .zero
                    dismissOffsetY = 0
                    isZoomed = false
                } else {
                    offset = clampedOffset(offset)
                    isZoomed = true
                }
            }
            .onEnded { _ in
                lastScale = 1

                if scale < 1.01 {
                    scale = 1
                    offset = .zero
                    lastOffset = .zero
                    dismissOffsetY = 0
                    isZoomed = false
                } else {
                    offset = clampedOffset(offset)
                    lastOffset = offset
                    isZoomed = true
                }
            }
    }

    private func dragGesture(in containerSize: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                if scale > 1 {
                    offset = clampedOffset(
                        CGSize(
                            width: lastOffset.width + value.translation.width,
                            height: lastOffset.height + value.translation.height
                        )
                    )
                    return
                }
            }
            .onEnded { value in
                if scale > 1 {
                    offset = clampedOffset(offset)
                    lastOffset = offset
                    isZoomed = true
                    return
                }
            }
    }

    private func doubleTapGesture(in containerSize: CGSize) -> some Gesture {
        SpatialTapGesture(count: 2)
            .onEnded { value in
                if scale > 1 {
                    scale = 1
                    offset = .zero
                    lastOffset = .zero
                    dismissOffsetY = 0
                    isZoomed = false
                } else {
                    scale = 2.2

                    let center = CGPoint(x: containerSize.width / 2, y: containerSize.height / 2)
                    let translated = CGSize(
                        width: (center.x - value.location.x) * 0.85,
                        height: (center.y - value.location.y) * 0.85
                    )
                    offset = clampedOffset(translated)
                    lastOffset = offset
                    isZoomed = true
                }
            }
    }

    private var singleTapGesture: some Gesture {
        TapGesture(count: 1)
            .onEnded {
                dismiss()
            }
    }

    private func clampedOffset(_ proposed: CGSize) -> CGSize {
        let horizontalLimit = max(0, (scale - 1) * 180)
        let verticalLimit = max(0, (scale - 1) * 260)

        return CGSize(
            width: min(max(proposed.width, -horizontalLimit), horizontalLimit),
            height: min(max(proposed.height, -verticalLimit), verticalLimit)
        )
    }
}

#Preview {
    ContentView()
}
