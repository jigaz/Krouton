import SwiftUI

// MARK: - File Thumbnail

/// A file's picture preview from `ThumbnailCache`: `placeholder` until it's decoded (off the
/// main actor, once per file and size), then `content` with the image. The decode is cancelled
/// when the view goes away, so a grid scrolled quickly past a folder of photos only decodes
/// what stays on screen.
struct FileThumbnailView<Content: View, Placeholder: View>: View {
    let url: URL
    /// The longer side to decode, in pixels; `ThumbnailCache.pixelSize(forPoints:)` buckets it so nearby sizes
    /// share a cache entry.
    let maxPixelSize: Int
    let content: (Image) -> Content
    let placeholder: () -> Placeholder

    init(url: URL, maxPixelSize: Int,
         @ViewBuilder content: @escaping (Image) -> Content,
         @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.maxPixelSize = maxPixelSize
        self.content = content
        self.placeholder = placeholder
    }

    private struct Loaded {
        let key: ThumbnailCache.Key
        let image: CGImage?
    }

    @State private var loaded: Loaded?

    var body: some View {
        let key = ThumbnailCache.Key(url: url, maxPixelSize: maxPixelSize)
        let image: CGImage? = loaded?.key == key ? loaded.flatMap { $0.image } : ThumbnailCache.shared.cached(key)
        Group {
            if let image {
                content(Image(decorative: image, scale: 1))
            } else {
                placeholder()
            }
        }
        .task(id: key) {
            guard loaded?.key != key else { return }
            let image = await ThumbnailCache.shared.thumbnail(for: url, maxPixelSize: maxPixelSize)
            if !Task.isCancelled { loaded = Loaded(key: key, image: image) }
        }
    }
}
