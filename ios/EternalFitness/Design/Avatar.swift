import SwiftUI

/// Someone's picture, or their initials until it loads or when there's none.
struct Avatar: View {
    @Environment(AppModel.self) private var model
    let url: String?
    let name: String
    var size: CGFloat = 36
    /// Letter height as a share of the circle.
    var scale: CGFloat = 0.4
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image = image ?? url.flatMap(PictureCache.image) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(.circle)
            } else {
                Initials(name: name, size: size, scale: scale)
            }
        }
        .accessibilityHidden(true)
        .task(id: url) {
            image = nil
            guard let url, PictureCache.image(url) == nil else { return }
            image = await model.api.picture(url)
        }
    }
}

/// Pictures already decoded this launch. Their addresses change when they do.
enum PictureCache {
    private static let cache = NSCache<NSString, UIImage>()
    static func image(_ url: String) -> UIImage? { cache.object(forKey: url as NSString) }
    static func store(_ image: UIImage, for url: String) { cache.setObject(image, forKey: url as NSString) }
    static func clear() { cache.removeAllObjects() }
}
