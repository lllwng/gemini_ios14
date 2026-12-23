import Foundation

final class AppSettings {

    static let shared = AppSettings()

    static let defaultBaseURL = "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
    static let defaultModelID = "gemini-2.5-flash"
    static let defaultPhotoTranslatePrompt = "请识别图片中的所有文字并准确翻译为自然流畅的简体中文。尽量保留原排版结构；若为菜单、路标、说明书或外文界面，请简明对应标注原文与译文。"
    static let defaultTemperature: Float = 0.7

    static let presetModels: [String] = [
        "gemini-2.5-flash",
        "gemini-2.5-pro",
        "gemini-2.5-flash-lite",
        "gemini-3-flash-preview",
        "gemini-3.1-pro-preview",
        "gemini-2.0-flash"
    ]

    private enum Keys {
        static let baseURL = "gemini_lite_base_url"
        static let apiKey = "gemini_lite_api_key"
        static let modelID = "gemini_lite_model_id"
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

    var modelID: String {
        get {
            let value = defaults.string(forKey: Keys.modelID)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? Self.defaultModelID : value
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(trimmed.isEmpty ? Self.defaultModelID : trimmed, forKey: Keys.modelID)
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
        var raw = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while raw.hasSuffix("/") {
            raw.removeLast()
        }
        if raw.hasSuffix("/v1") || raw.hasSuffix("/openai") {
            raw += "/chat/completions"
        }
        return URL(string: raw)
    }
}
