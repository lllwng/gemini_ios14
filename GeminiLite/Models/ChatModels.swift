import Foundation

enum MessageRole: String, Codable {
    case system
    case user
    case assistant
}

struct ChatMessage: Codable, Equatable {
    var id: String
    var role: MessageRole
    var text: String
    /// 仅存储 `Documents/ChatImages/` 下的文件名，严禁在 JSON 中直接存储 Base64
    var imageFileNames: [String]
    var createdAt: Date
    var isError: Bool

    init(
        id: String = UUID().uuidString,
        role: MessageRole,
        text: String,
        imageFileNames: [String] = [],
        createdAt: Date = Date(),
        isError: Bool = false
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.imageFileNames = imageFileNames
        self.createdAt = createdAt
        self.isError = isError
    }
}

struct ChatSession: Codable {
    var id: String
    var title: String
    var messages: [ChatMessage]
    var createdAt: Date
    var updatedAt: Date

    init(
        id: String = UUID().uuidString,
        title: String = "新对话",
        messages: [ChatMessage] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var containsImages: Bool {
        return messages.contains { !$0.imageFileNames.isEmpty }
    }

    var previewText: String {
        guard let lastMsg = messages.last else {
            return "暂无消息"
        }
        let cleaned = lastMsg.text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty {
            return cleaned
        }
        if !lastMsg.imageFileNames.isEmpty {
            return "[图片 x\(lastMsg.imageFileNames.count)]"
        }
        return "暂无消息"
    }
}
