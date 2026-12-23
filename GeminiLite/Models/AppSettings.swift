import Foundation

struct FetchedModelInfo: Codable, Equatable {
    let id: String
    let displayName: String
    let isRecommendedChatModel: Bool
}

final class AppSettings {

    static let shared = AppSettings()

    static let defaultBaseURL = "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
    static let defaultPhotoTranslatePrompt = "请识别图片中的所有文字并准确翻译为自然流畅的简体中文。尽量保留原排版结构；若为菜单、路标、说明书或外文界面，请简明对应标注原文与译文。"
    static let defaultTemperature: Float = 0.7

    private enum Keys {
        static let baseURL = "gemini_lite_base_url"
        static let apiKey = "gemini_lite_api_key"
        // 使用独立的新 Key，彻底淘汰旧版写入的硬编码默认模型
        static let selectedModelID = "gemini_lite_selected_model_id_v2"
        static let cachedModelsJSON = "gemini_lite_cached_models_v2"
        static let photoTranslatePrompt = "gemini_lite_photo_translate_prompt"
        static let systemPrompt = "gemini_lite_system_prompt"
        static let temperature = "gemini_lite_temperature"
        static let hasSavedTemperature = "gemini_lite_has_saved_temperature"
    }

    private let defaults = UserDefaults.standard

    private init() {}

    var baseURL: String {
        get {
            let value = defaults.string(forKey: Keys.baseURL)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? Self.defaultBaseURL : value
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(trimmed.isEmpty ? Self.defaultBaseURL : trimmed, forKey: Keys.baseURL)
        }
    }

    var apiKey: String {
        get {
            return defaults.string(forKey: Keys.apiKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.apiKey)
        }
    }

    /// 当前选中的模型 ID（无任何硬编码默认值，完全由接口实时抓取或用户手动指定）
    var modelID: String {
        get {
            return defaults.string(forKey: Keys.selectedModelID)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(trimmed, forKey: Keys.selectedModelID)
        }
    }

    /// 本地缓存的上次从接口抓取到的模型列表（用于离线秒开展示，随时可刷新）
    var cachedModels: [FetchedModelInfo] {
        get {
            guard let data = defaults.data(forKey: Keys.cachedModelsJSON),
                  let decoded = try? JSONDecoder().decode([FetchedModelInfo].self, from: data) else {
                return []
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.cachedModelsJSON)
            }
        }
    }

    var photoTranslatePrompt: String {
        get {
            let value = defaults.string(forKey: Keys.photoTranslatePrompt)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? Self.defaultPhotoTranslatePrompt : value
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(trimmed.isEmpty ? Self.defaultPhotoTranslatePrompt : trimmed, forKey: Keys.photoTranslatePrompt)
        }
    }

    var systemPrompt: String {
        get {
            return defaults.string(forKey: Keys.systemPrompt) ?? ""
        }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.systemPrompt)
        }
    }

    var temperature: Float {
        get {
            guard defaults.bool(forKey: Keys.hasSavedTemperature) else {
                return Self.defaultTemperature
            }
            let raw = defaults.float(forKey: Keys.temperature)
            return min(max(raw, 0.0), 2.0)
        }
        set {
            let clamped = min(max(newValue, 0.0), 2.0)
            defaults.set(true, forKey: Keys.hasSavedTemperature)
            defaults.set(clamped, forKey: Keys.temperature)
        }
    }

    /// 解析最终请求的 Chat Completions URL；若用户仅填写到 `/v1` 或 `/openai`，自动补全 `/chat/completions`
    func resolvedEndpointURL() -> URL? {
        return Self.resolveChatCompletionsURL(from: baseURL)
    }

    static func resolveChatCompletionsURL(from rawBaseURL: String) -> URL? {
        var raw = rawBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while raw.hasSuffix("/") {
            raw.removeLast()
        }
        if raw.hasSuffix("/v1") || raw.hasSuffix("/openai") {
            raw += "/chat/completions"
        }
        return URL(string: raw)
    }

    /// 规范化模型 ID：针对 Google 官方或 `/v1beta/openai` 兼容层，自动剥离前导 `models/` 避免路径重复拼接
    static func normalizeModelID(_ rawModelID: String, forBaseURL baseURL: String) -> String {
        let trimmed = rawModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerURL = baseURL.lowercased()
        if (lowerURL.contains("generativelanguage.googleapis.com") || lowerURL.contains("/v1beta/openai")),
           trimmed.hasPrefix("models/") {
            return String(trimmed.dropFirst("models/".count))
        }
        return trimmed
    }
}
