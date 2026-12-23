import UIKit

struct ProcessedImage {
    let image: UIImage
    let jpegData: Data
}

enum ImageProcessor {

    /// 最大边长限制 1600px
    static let maxDimension: CGFloat = 1600.0
    /// JPEG 压缩质量 0.75
    static let jpegCompressionQuality: CGFloat = 0.75

    /// 使用 UIGraphicsImageRenderer 重绘图像：
    /// 1. 彻底修正相机拍摄产生的 EXIF 方向信息（输出统一为 .up）；
    /// 2. 强制 format.scale = 1.0，避免在 iPhone X (3x 屏幕) 上放大 3 倍像素；
    /// 3. 按比例缩放至最长边不超过 1600px，并以 0.75 质量压缩为 JPEG。
    static func process(_ sourceImage: UIImage) -> ProcessedImage? {
        let pixelWidth = sourceImage.size.width * sourceImage.scale
        let pixelHeight = sourceImage.size.height * sourceImage.scale
        guard pixelWidth > 0, pixelHeight > 0 else {
            return nil
        }

        let longestSide = max(pixelWidth, pixelHeight)
        let scaleFactor: CGFloat = longestSide > maxDimension ? (maxDimension / longestSide) : 1.0
        let targetSize = CGSize(
            width: max(1.0, (pixelWidth * scaleFactor).rounded()),
            height: max(1.0, (pixelHeight * scaleFactor).rounded())
        )

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let normalizedImage = renderer.image { context in
            // 先填充白色底，防止透明 PNG 截图转 JPEG 时透明区域变黑
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: targetSize))
            sourceImage.draw(in: CGRect(origin: .zero, size: targetSize))
        }

        guard let jpegData = normalizedImage.jpegData(compressionQuality: jpegCompressionQuality) else {
            return nil
        }

        return ProcessedImage(image: normalizedImage, jpegData: jpegData)
    }
}
