import UIKit
import ImageIO

final class ChatStorage {

    static let shared = ChatStorage()

    private let fileManager = FileManager.default
    private let sessionsDirectoryURL: URL
    private let sessionsFileURL: URL
    private let imagesDirectoryURL: URL

    private let fullImageCache = NSCache<NSString, UIImage>()
    private let thumbnailCache = NSCache<NSString, UIImage>()

    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()

    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    private init() {
        let docsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.sessionsDirectoryURL = docsURL.appendingPathComponent("ChatSessions", isDirectory: true)
        self.sessionsFileURL = sessionsDirectoryURL.appendingPathComponent("sessions.json")
        self.imagesDirectoryURL = docsURL.appendingPathComponent("ChatImages", isDirectory: true)

        fullImageCache.countLimit = 24
        thumbnailCache.countLimit = 120

        ensureDirectoriesExist()
    }

    private func ensureDirectoriesExist() {
        try? fileManager.createDirectory(at: sessionsDirectoryURL, withIntermediateDirectories: true, attributes: nil)
        try? fileManager.createDirectory(at: imagesDirectoryURL, withIntermediateDirectories: true, attributes: nil)
    }

    // MARK: - Sessions Persistence

    func loadSessions() -> [ChatSession] {
        ensureDirectoriesExist()
        guard fileManager.fileExists(atPath: sessionsFileURL.path),
              let data = try? Data(contentsOf: sessionsFileURL),
              let decoded = try? decoder.decode([ChatSession].self, from: data) else {
            return []
        }
        return decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    func saveSessions(_ sessions: [ChatSession]) {
        ensureDirectoriesExist()
        guard let data = try? encoder.encode(sessions) else { return }
        try? data.write(to: sessionsFileURL, options: [.atomic])
    }

    /// 删除指定会话并同步清理该会话关联的所有本地图片文件
    func deleteSession(withID sessionID: String, from sessions: inout [ChatSession]) {
        if let index = sessions.firstIndex(where: { $0.id == sessionID }) {
            let target = sessions[index]
            let allImageFiles = target.messages.flatMap { $0.imageFileNames }
            deleteImages(fileNames: allImageFiles)
            sessions.remove(at: index)
            saveSessions(sessions)
        }
    }

    // MARK: - ChatImages Storage

    func imageFileURL(for fileName: String) -> URL {
        let safeName = (fileName as NSString).lastPathComponent
        return imagesDirectoryURL.appendingPathComponent(safeName)
    }

    /// 将预处理后的 JPEG 数据保存到 `Documents/ChatImages/`，仅返回文件名
    func saveImageJPEG(_ jpegData: Data, previewImage: UIImage? = nil) -> String? {
        ensureDirectoriesExist()
        let fileName = "img_\(UUID().uuidString.lowercased()).jpg"
        let destURL = imageFileURL(for: fileName)
        do {
            try jpegData.write(to: destURL, options: [.atomic])
            if let preview = previewImage {
                fullImageCache.setObject(preview, forKey: fileName as NSString)
            }
            return fileName
        } catch {
            return nil
        }
    }

    func loadFullImage(fileName: String) -> UIImage? {
        let key = (fileName as NSString).lastPathComponent as NSString
        if let cached = fullImageCache.object(forKey: key) {
            return cached
        }
        let url = imageFileURL(for: fileName)
        guard let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else {
            return nil
        }
        fullImageCache.setObject(image, forKey: key)
        return image
    }

    /// 使用 ImageIO 下采样读取缩略图，降低 iPhone X 列表滚动内存占用
    func loadThumbnail(fileName: String, maxPixelSize: CGFloat = 360) -> UIImage? {
        let safeName = (fileName as NSString).lastPathComponent
        let cacheKey = "\(safeName)_\(Int(maxPixelSize))" as NSString
        if let cached = thumbnailCache.object(forKey: cacheKey) {
            return cached
        }

        let url = imageFileURL(for: safeName)
        guard fileManager.fileExists(atPath: url.path) else {
            return nil
        }

        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) {
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) {
                let thumb = UIImage(cgImage: cgImage)
                thumbnailCache.setObject(thumb, forKey: cacheKey)
                return thumb
            }
        }

        if let fallback = loadFullImage(fileName: safeName) {
            thumbnailCache.setObject(fallback, forKey: cacheKey)
            return fallback
        }
        return nil
    }

    /// 读取本地 JPEG 图片并组装为 OpenAI 兼容的 `data:image/jpeg;base64,...` URI
    func loadBase64DataURI(fileName: String) -> String? {
        let url = imageFileURL(for: fileName)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return nil
        }
        return "data:image/jpeg;base64,\(data.base64EncodedString())"
    }

    func deleteImages(fileNames: [String]) {
        for name in fileNames {
            let safeName = (name as NSString).lastPathComponent
            guard !safeName.isEmpty else { continue }
            let url = imageFileURL(for: safeName)
            try? fileManager.removeItem(at: url)
            fullImageCache.removeObject(forKey: safeName as NSString)
            thumbnailCache.removeObject(forKey: "\(safeName)_360" as NSString)
        }
    }

    func imageStorageStats() -> (fileCount: Int, totalBytes: Int64) {
        ensureDirectoriesExist()
        guard let urls = try? fileManager.contentsOfDirectory(
            at: imagesDirectoryURL,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (0, 0)
        }
        var total: Int64 = 0
        for url in urls {
            if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                total += Int64(size)
            }
        }
        return (urls.count, total)
    }
}
