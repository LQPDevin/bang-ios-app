import PhotosUI
import SwiftUI

struct ContentView: View {
    @StateObject private var store = RecordStore()
    @State private var draft = RecordDraft()
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedImageData: Data?
    @State private var savedMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerSection
                    photoSection
                    noteSection
                    saveButton
                    savedRecordsSection

                    if let savedMessage {
                        Label(savedMessage, systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(savedMessage.contains("失败") ? .red : .green)
                            .padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("随手记录")
        }
        .task(id: selectedPhotoItem) {
            await loadSelectedPhoto()
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("记录图片和文字")
                .font(.title2.bold())

            Text("从相册选择一张图片，再写下这一刻想记录的内容。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
    }

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("图片")
                .font(.headline)

            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 260)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(Color(.separator), lineWidth: 1)
                    )

                if let image = selectedUIImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 260)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 42))
                            .foregroundStyle(.blue)

                        Text("还没有选择图片")
                            .font(.body.weight(.medium))

                        Text("支持从 iPhone 相册中挑选")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                Label(selectedImageData == nil ? "选择图片" : "重新选择图片", systemImage: "plus.circle.fill")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.blue)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("文字")
                .font(.headline)

            TextEditor(text: $draft.noteText)
                .frame(minHeight: 180)
                .padding(12)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color(.separator), lineWidth: 1)
                )
                .overlay(alignment: .topLeading) {
                    if draft.noteText.isEmpty {
                        Text("写下今天的想法、地点、心情或备注...")
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 20)
                            .allowsHitTesting(false)
                    }
                }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var saveButton: some View {
        Button {
            saveRecord()
        } label: {
            Text("保存记录")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(canSave ? Color.green : Color.gray.opacity(0.35))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .disabled(!canSave)
        .padding(.horizontal, 16)
    }

    private var savedRecordsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("已保存记录")
                .font(.headline)

            if store.records.isEmpty {
                Text("还没有保存内容，先上传一张图片或写点文字吧。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                ForEach(store.records) { record in
                    VStack(alignment: .leading, spacing: 12) {
                        if let imageData = store.imageData(for: record),
                           let image = UIImage(data: imageData) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(height: 180)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }

                        if !record.noteText.isEmpty {
                            Text(record.noteText)
                                .font(.body)
                                .foregroundStyle(.primary)
                        }

                        Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private var selectedUIImage: UIImage? {
        guard let selectedImageData else {
            return nil
        }

        return UIImage(data: selectedImageData)
    }

    private var canSave: Bool {
        selectedImageData != nil || draft.hasContent
    }

    private func loadSelectedPhoto() async {
        guard let selectedPhotoItem else {
            return
        }

        do {
            selectedImageData = try await selectedPhotoItem.loadTransferable(type: Data.self)
            savedMessage = nil
        } catch {
            savedMessage = "图片加载失败，请重试"
        }
    }

    private func saveRecord() {
        do {
            try store.saveRecord(noteText: draft.noteText, imageData: selectedImageData)
            draft = RecordDraft()
            selectedPhotoItem = nil
            selectedImageData = nil
            savedMessage = "已保存一条图片文字记录"
        } catch {
            savedMessage = "保存失败，请稍后重试"
        }
    }
}

#Preview {
    ContentView()
}
