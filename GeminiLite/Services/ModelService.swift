import Foundation

final class ModelService {

    static let shared = ModelService()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 45
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    private init() {}

    /// 从当前配置的接口实时抓取可用模型列表（零硬编码模型）
    /// - 若为 Gemini `/v1beta/openai` 接口，优先请求 `/v1beta/models?pageSize=1000` 获取全量且支持 `generateContent` 的模型，若网关未透传该路径则自动回退至标准 `/openai/models`；
    /// - 若为其他 OpenAI 兼容网关，直接请求 `<base>/models`。
    func fetchAvailableModels(
        baseURL: String = AppSettings.shared.baseURL,
        apiKey: String = AppSettings.shared.apiKey,
        completion: @escaping (Result<[FetchedModelInfo], NSError>) -> Void
    ) {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedKey.isEmpty else {
            let err = NSError(
                domain: "ModelService",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "请先填写 API Key 后再抓取模型列表。"]
            )
            DispatchQueue.main.async { completion(.failure(err)) }
            return
        }

        guard let openAIModelsURL = deriveOpenAIModelsURL(from: trimmedURL) else {
            let err = NSError(
                domain: "ModelService",
                code: -2,
                userInfo: [NSLocalizedDescriptionKey: "Base URL 格式无效：\(trimmedURL)"]
            )
            DispatchQueue.main.async { completion(.failure(err)) }
            return
        }

        // 若路径包含 /v1beta/openai，优先尝试原生 /v1beta/models?pageSize=1000（无 50 条分页截断，且可根据 supportedGenerationMethods 精准过滤掉非对话模型）
        if let nativeGeminiURL = deriveNativeGeminiModelsURL(from: trimmedURL) {
            fetchNativeGeminiModels(url: nativeGeminiURL, apiKey: trimmedKey, baseURL: trimmedURL) { [weak self] nativeResult in
                switch nativeResult {
                case .success(let models) where !models.isEmpty:
                    AppSettings.shared.cachedModels = models
                    DispatchQueue.main.async { completion(.success(models)) }
                default:
                    // 回退至标准 OpenAI 兼容 /models 接口（兼容仅转发 /v1beta/openai/* 的反代网关）
                    self?.fetchOpenAICompatibleModels(url: openAIModelsURL, apiKey: trimmedKey, baseURL: trimmedURL, completion: completion)
                }
            }
        } else {
            fetchOpenAICompatibleModels(url: openAIModelsURL, apiKey: trimmedKey, baseURL: trimmedURL, completion: completion)
        }
    }

    /// 从抓取到的模型列表中动态挑选最适合作为初始默认值的推荐对话/识图模型（不硬编码任何固定版本号）
    func pickBestDefaultModel(from models: [FetchedModelInfo]) -> FetchedModelInfo? {
        let recommended = models.filter { $0.isRecommendedChatModel }
        let pool = recommended.isEmpty ? models : recommended
        guard !pool.isEmpty else { return nil }

        // pool 已按版本号从高到低排序；在最高版本梯队内优先挑选 flash / flash-lite（兼顾多模态识图速度与免费额度）
        let topVersion = Self.extractVersionTuple(from: pool[0].id)
        if topVersion.major > 0 {
            let highestTier = pool.filter { Self.extractVersionTuple(from: $0.id) == topVersion }
            if let flashStandard = highestTier.first(where: {
                let lower = $0.id.lowercased()
                return lower.contains("flash") && !lower.contains("lite") && !lower.contains("thinking")
            }) {
                return flashStandard
            }
            if let flashLite = highestTier.first(where: { $0.id.lowercased().contains("flash") }) {
                return flashLite
            }
        }
        return pool.first
    }

    // MARK: - URL Derivation

    private func deriveOpenAIModelsURL(from rawBaseURL: String) -> URL? {
        var cleaned = rawBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        if cleaned.lowercased().hasSuffix("/chat/completions") {
            cleaned = String(cleaned.dropLast("/chat/completions".count))
        }
        while cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        guard !cleaned.isEmpty else { return nil }
        return URL(string: cleaned + "/models")
    }

    private func deriveNativeGeminiModelsURL(from rawBaseURL: String) -> URL? {
        let cleaned = rawBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = cleaned.range(of: "/v1beta/openai", options: [.caseInsensitive]) else {
            return nil
        }
        let prefix = String(cleaned[..<range.lowerBound])
        return URL(string: prefix + "/v1beta/models?pageSize=1000")
    }

    // MARK: - Network Requests (iOS 14 URLSession closure API)

    private func fetchNativeGeminiModels(
        url: URL,
        apiKey: String,
        baseURL: String,
        completion: @escaping (Result<[FetchedModelInfo], NSError>) -> Void
    ) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Google 原生 /v1beta/models 使用 x-goog-api-key 认证（不能发 Authorization: Bearer，否则会被识别为 OAuth Token）
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let task = session.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error as NSError))
                return
            }
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard statusCode == 200, let data = data else {
                let err = NSError(domain: "ModelService", code: statusCode, userInfo: nil)
                completion(.failure(err))
                return
            }

            guard let jsonObj = try? JSONSerialization.jsonObject(with: data, options: []),
                  let dict = jsonObj as? [String: Any],
                  let rawModels = dict["models"] as? [[String: Any]] else {
                let err = NSError(domain: "ModelService", code: -3, userInfo: nil)
                completion(.failure(err))
                return
            }

            var parsed: [FetchedModelInfo] = []
            var seen = Set<String>()

            for item in rawModels {
                guard let rawName = item["name"] as? String else { continue }
                // 若接口返回了 supportedGenerationMethods，仅保留支持 generateContent 的生成式模型
                if let methods = item["supportedGenerationMethods"] as? [String],
                   !methods.contains("generateContent") {
                    continue
                }

                let normalizedID = AppSettings.normalizeModelID(rawName, forBaseURL: baseURL)
                guard !normalizedID.isEmpty, !seen.contains(normalizedID) else { continue }
                seen.insert(normalizedID)

                let displayName = (item["displayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let isRecommended = Self.isLikelyMultimodalChatModel(id: normalizedID)
                parsed.append(
                    FetchedModelInfo(
                        id: normalizedID,
                        displayName: displayName,
                        isRecommendedChatModel: isRecommended
                    )
                )
            }

            let sorted = Self.sortModelsNewestFirst(parsed)
            completion(.success(sorted))
        }
        task.resume()
    }

    private func fetchOpenAICompatibleModels(
        url: URL,
        apiKey: String,
        baseURL: String,
        completion: @escaping (Result<[FetchedModelInfo], NSError>) -> Void
    ) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let task = session.dataTask(with: request) { data, response, error in
            if let error = error {
                let nsErr = error as NSError
                let wrapped = NSError(
                    domain: nsErr.domain,
                    code: nsErr.code,
                    userInfo: [NSLocalizedDescriptionKey: "抓取模型网络异常：\(error.localizedDescription)"]
                )
                DispatchQueue.main.async { completion(.failure(wrapped)) }
                return
            }

            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            let rawData = data ?? Data()

            guard statusCode == 200 else {
                let rawBody = String(decoding: rawData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                let msg = "抓取模型失败 (HTTP \(statusCode))\n\(rawBody.isEmpty ? "(服务端无错误详情)" : rawBody)"
                let httpErr = NSError(
                    domain: "ModelService.HTTP",
                    code: statusCode,
                    userInfo: [NSLocalizedDescriptionKey: msg]
                )
                DispatchQueue.main.async { completion(.failure(httpErr)) }
                return
            }

            guard let jsonObj = try? JSONSerialization.jsonObject(with: rawData, options: []) else {
                let parseErr = NSError(
                    domain: "ModelService.Parse",
                    code: -4,
                    userInfo: [NSLocalizedDescriptionKey: "解析 /models 返回的 JSON 失败"]
                )
                DispatchQueue.main.async { completion(.failure(parseErr)) }
                return
            }

            var itemsArray: [[String: Any]] = []
            if let dict = jsonObj as? [String: Any] {
                if let dataList = dict["data"] as? [[String: Any]] {
                    itemsArray = dataList
                } else if let modelsList = dict["models"] as? [[String: Any]] {
                    itemsArray = modelsList
                }
            } else if let directArray = jsonObj as? [[String: Any]] {
                itemsArray = directArray
            }

            var parsed: [FetchedModelInfo] = []
            var seen = Set<String>()

            for item in itemsArray {
                let rawID = (item["id"] as? String) ?? (item["name"] as? String) ?? ""
                let normalizedID = AppSettings.normalizeModelID(rawID, forBaseURL: baseURL)
                guard !normalizedID.isEmpty, !seen.contains(normalizedID) else { continue }
                seen.insert(normalizedID)

                let display = (item["display_name"] as? String)
                    ?? (item["displayName"] as? String)
                    ?? (item["owned_by"] as? String)
                    ?? ""
                let isRecommended = Self.isLikelyMultimodalChatModel(id: normalizedID)
                parsed.append(
                    FetchedModelInfo(
                        id: normalizedID,
                        displayName: display,
                        isRecommendedChatModel: isRecommended
                    )
                )
            }

            guard !parsed.isEmpty else {
                let emptyErr = NSError(
                    domain: "ModelService.Empty",
                    code: -5,
                    userInfo: [NSLocalizedDescriptionKey: "接口返回成功，但未解析到任何可用模型。"]
                )
                DispatchQueue.main.async { completion(.failure(emptyErr)) }
                return
            }

            let sorted = Self.sortModelsNewestFirst(parsed)
            AppSettings.shared.cachedModels = sorted
            DispatchQueue.main.async {
                completion(.success(sorted))
            }
        }
        task.resume()
    }

    // MARK: - Dynamic Classification & Version-Descending Sort (Zero Hardcoded Model Names)

    private static func isLikelyMultimodalChatModel(id: String) -> Bool {
        let lower = id.lowercased()
        let excludedKeywords = [
            "embedding",
            "embed-",
            "text-embedding",
            "whisper",
            "tts",
            "dall-e",
            "imagen",
            "veo",
            "moderation",
            "aqa",
            "bison",
            "gecko",
            "rerank"
        ]
        for keyword in excludedKeywords {
            if lower.contains(keyword) {
                return false
            }
        }
        return true
    }

    private struct VersionTuple: Comparable, Equatable {
        let major: Int
        let minor: Int

        static func < (lhs: VersionTuple, rhs: VersionTuple) -> Bool {
            if lhs.major != rhs.major { return lhs.major < rhs.major }
            return lhs.minor < rhs.minor
        }
    }

    /// 自动从模型名中提取主次版本号（例如 `3.5` -> (3, 5)，`4.0` -> (4, 0)），使未来任意新版本自动排在最前
    private static func extractVersionTuple(from modelID: String) -> VersionTuple {
        let pattern = #"(\d+)(?:\.(\d+))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return VersionTuple(major: 0, minor: 0)
        }
        let nsRange = NSRange(modelID.startIndex..<modelID.endIndex, in: modelID)
        let matches = regex.matches(in: modelID, options: [], range: nsRange)

        for match in matches {
            guard let majorRange = Range(match.range(at: 1), in: modelID),
                  let majorVal = Int(modelID[majorRange]) else {
                continue
            }
            // 忽略类似 20261201 这种日期串或 27b 参数大小（若后面紧跟 b）
            if majorVal > 50 { continue }
            let fullMatchEnd = Range(match.range(at: 0), in: modelID)?.upperBound
            if let end = fullMatchEnd, end < modelID.endIndex {
                let nextChar = modelID[end].lowercased()
                if nextChar == "b" || nextChar == "k" || nextChar == "m" {
                    continue
                }
            }

            var minorVal = 0
            if match.numberOfRanges > 2,
               match.range(at: 2).location != NSNotFound,
               let minorRange = Range(match.range(at: 2), in: modelID),
               let parsedMinor = Int(modelID[minorRange]) {
                minorVal = parsedMinor
            }
            return VersionTuple(major: majorVal, minor: minorVal)
        }
        return VersionTuple(major: 0, minor: 0)
    }

    private static func sortModelsNewestFirst(_ models: [FetchedModelInfo]) -> [FetchedModelInfo] {
        return models.sorted { a, b in
            if a.isRecommendedChatModel != b.isRecommendedChatModel {
                return a.isRecommendedChatModel && !b.isRecommendedChatModel
            }

            let aIsGemini = a.id.lowercased().contains("gemini")
            let bIsGemini = b.id.lowercased().contains("gemini")
            if aIsGemini != bIsGemini {
                return aIsGemini && !bIsGemini
            }

            let vA = extractVersionTuple(from: a.id)
            let vB = extractVersionTuple(from: b.id)
            if vA != vB {
                return vA > vB
            }

            // 同版本内将 flash / pro 常规多模态模型排在前面
            let rankA = tierPriority(for: a.id)
            let rankB = tierPriority(for: b.id)
            if rankA != rankB {
                return rankA < rankB
            }

            return a.id < b.id
        }
    }

    private static func tierPriority(for id: String) -> Int {
        let lower = id.lowercased()
        if lower.contains("image") || lower.contains("audio") || lower.contains("robotics") || lower.contains("computer-use") {
            return 4
        }
        if lower.contains("flash") && !lower.contains("lite") {
            return 0
        }
        if lower.contains("flash-lite") || lower.contains("lite") {
            return 1
        }
        if lower.contains("pro") {
            return 2
        }
        return 3
    }
}
