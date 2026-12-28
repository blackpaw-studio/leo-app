import LeoKit
import SwiftUI

/// An annotated image waiting in the composer. The body reopens it in the
/// editor; only the × removes it.
struct LeoAnnotatedFileChip: View {
    private static let thumbnailSize = CGSize(width: 36, height: 26)

    let file: LeoChatOutgoingFile
    let edit: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: edit) {
                HStack(spacing: 6) {
                    thumbnail
                    VStack(alignment: .leading, spacing: 0) {
                        Text(file.filename).font(.callout).lineLimit(1).truncationMode(.middle)
                        Text("Click to edit").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 140, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Edit Annotations")
            .accessibilityLabel("Edit \(file.filename)")
            Button(action: remove) { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove \(file.filename)")
        }
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.quaternary))
    }

    private var thumbnail: some View {
        LeoChatThumbnail(url: file.url) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        }
        .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }
}

/// The shared thumbnail of a local image file, blank until it is decoded.
private struct LeoChatThumbnail<Content: View>: View {
    let url: URL
    var loader: LeoChatThumbnailLoader = .shared
    @ViewBuilder let content: (Image) -> Content
    @Environment(\.displayScale) private var displayScale
    @State private var loaded: LeoChatThumbnailLoader.Thumbnail?

    var body: some View {
        ZStack {
            Color(nsColor: .quaternaryLabelColor)
            if let thumbnail = loader.cached(for: url, scale: displayScale) ?? loaded {
                content(Image(decorative: thumbnail.image, scale: displayScale))
            }
        }
        .task(id: url) { loaded = await loader.thumbnail(for: url, scale: displayScale) }
    }
}
