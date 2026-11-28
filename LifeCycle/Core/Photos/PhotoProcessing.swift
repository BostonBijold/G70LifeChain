import ImageIO
import UIKit
import Vision

/// Image helpers for verification photos: shrink and re-encode, check for faces, and simulated placeholders.
enum PhotoProcessing {
    /// Redraws the photo upright, no larger than `maxDimension` on its longest side, as JPEG (~200–400 KB).
    /// Accepts any format UIImage reads (the camera delivers HEIC or JPEG).
    static func prepare(_ data: Data, maxDimension: CGFloat = 1600, quality: CGFloat = 0.7) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let upright = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return upright.jpegData(compressionQuality: quality)
    }

    /// Number of faces Vision finds in an upright image. Checks presence only; it does not identify anyone.
    static func faceCount(in jpeg: Data) async -> Int {
        await Task.detached(priority: .userInitiated) {
            guard let cgImage = UIImage(data: jpeg)?.cgImage else { return 0 }
            let request = VNDetectFaceRectanglesRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
            do {
                try handler.perform([request])
                return request.results?.count ?? 0
            } catch {
                return 0
            }
        }.value
    }

    /// A labelled placeholder "photo" for the simulated camera (no camera in the simulator).
    static func placeholder(title: String, systemImage: String, color: UIColor, size: CGSize = CGSize(width: 900, height: 1200)) -> Data {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let symbolConfig = UIImage.SymbolConfiguration(pointSize: size.width * 0.35, weight: .regular)
            if let symbol = UIImage(systemName: systemImage, withConfiguration: symbolConfig)?
                .withTintColor(.white.withAlphaComponent(0.85), renderingMode: .alwaysOriginal) {
                let s = symbol.size
                symbol.draw(at: CGPoint(x: (size.width - s.width) / 2, y: size.height * 0.28))
            }
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let lines = [(title, size.width * 0.08, UIFont.Weight.bold),
                         ("Simulated photo", size.width * 0.045, .regular),
                         (Date().formatted(date: .omitted, time: .standard), size.width * 0.045, .regular)]
            var y = size.height * 0.68
            for (text, pointSize, weight) in lines {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: pointSize, weight: weight),
                    .foregroundColor: UIColor.white, .paragraphStyle: style,
                ]
                (text as NSString).draw(in: CGRect(x: 0, y: y, width: size.width, height: pointSize * 1.4), withAttributes: attrs)
                y += pointSize * 1.5
            }
        }
        return image.jpegData(compressionQuality: 0.7) ?? Data()
    }
}

/// Small downsampled thumbnails for list rows, cached by file path.
@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(at url: URL, maxPixel: CGFloat = 240) -> UIImage? {
        let key = "\(url.path)#\(Int(maxPixel))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        cache.setObject(image, forKey: key)
        return image
    }

    func removeAll() {
        cache.removeAllObjects()
    }
}
