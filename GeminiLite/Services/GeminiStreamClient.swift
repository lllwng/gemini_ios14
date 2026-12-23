import Foundation

final class GeminiStreamClient: NSObject, URLSessionDataDelegate {

    struct Callbacks {
        let onDelta: (String) -> Void
        let onComplete: () -> Void
        let onError: (String) -> Void
    }

    private final class StreamTaskContext {
        let taskID: Int
        let callbacks: Callbacks
        var httpStatusCode: Int = 0
        /// 字节级 SSE 缓冲，按 0x0A (`\n`) 切行，彻底避免跨 chunk 截断 UTF-8 中文多字节字符产生乱码
        var sseByteBuffer = Data()
        /// HTTP 非 200 响应原始报文缓冲
        var errorBodyBuffer = Data()
        var didReceiveAnyDelta = false
        var didReportFailure = false
        var didReachDoneMarker = false

        init(taskID: Int, callbacks: Callbacks) {
            self.taskID = taskID
            self.callbacks = callbacks
        }
    }

    private let serialDelegateQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.trollstore.geminilite.sse.queue"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()

    private lazy var urlSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 300
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config, delegate: self, delegateQueue: serialDelegateQueue)
    }()

    private var activeTask: URLSessionDataTask?
    private var activeContext: StreamTaskContext?
    private var requestSequence: UInt64 = 0
    private(set) var isStreaming: Bool = false

    func cancelCurrentStream() {
        requestSequence &+= 1
        isStreaming = false
        let taskToCancel = activeTask
        activeTask = nil
        serialDelegateQueue.addOperation { [weak self] in
            self?.activeContext = nil
        }
        taskToCancel?.cancel()
    }

    /// 发起 OpenAI Chat Completions 兼容的多模态流式请求（纯文本与多图 Base64 自动适配）
    func startStream(messages: [ChatMessage], settings: AppSettings = .shared, callbacks: Callbacks) {
        cancelCurrentStream()

        guard let endpointURL = settings.resolvedEndpointURL() else {
            DispatchQueue.main.async {
                callbacks.onError("Base URL 格式无效，请在设置页检查地址：\(settings.baseURL)")
            }
            return
        }

        let apiKey = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            DispatchQueue.main.async {
                callbacks.onError("尚未配置 API Key，请点击右上角「设置」填入您的 Gemini API Key。")
            }
            return
        }

        let modelName = AppSettings.normalizeModelID(settings.modelID, forBaseURL: settings.baseURL)
        guard !modelName.isEmpty else {
            DispatchQueue.main.async {
                callbacks.onError("尚未选择模型，请点击顶部标题栏或设置页从接口抓取并选择可用模型。")
            }
            return
        }

        requestSequence &+= 1
        let expectedSequence = requestSequence
        isStreaming = true

        // 在后台线程组装可能包含多轮本地图片的 Base64 JSON 请求体，避免阻塞主线程 UI
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            let payloadDict = self.buildRequestPayload(messages: messages, settings: settings, modelName: modelName)
            let bodyData: Data
            do {
                bodyData = try JSONSerialization.data(withJSONObject: payloadDict, options: [])
            } catch {
                DispatchQueue.main.async {
                    guard self.requestSequence == expectedSequence else { return }
                    self.isStreaming = false
                    callbacks.onError("序列化请求 JSON 失败：\(error.localizedDescription)")
                }
                return
            }

            var request = URLRequest(url: endpointURL)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.httpBody = bodyData

            DispatchQueue.main.async {
                guard self.requestSequence == expectedSequence, self.isStreaming else { return }
                let task = self.urlSession.dataTask(with: request)
                let context = StreamTaskContext(taskID: task.taskIdentifier, callbacks: callbacks)
                self.activeTask = task
                self.serialDelegateQueue.addOperation {
                    self.activeContext = context
                    task.resume()
                }
            }
        }
    }

    private func buildRequestPayload(
        messages: [ChatMessage],
        settings: AppSettings,
        modelName: String
    ) -> [String: Any] {
        var openAIMessages: [[String: Any]] = []

        let systemPrompt = settings.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !systemPrompt.isEmpty {
            openAIMessages.append([
                "role": "system",
                "content": systemPrompt
            ])
        }

        for msg in messages {
            // 跳过失败报错气泡与尚未生成内容的空 assistant 占位消息
            if msg.isError { continue }
            if msg.role == .assistant && msg.text.isEmpty { continue }

            if msg.imageFileNames.isEmpty {
                openAIMessages.append([
                    "role": msg.role.rawValue,
                    "content": msg.text
                ])
            } else {
                var contentArray: [[String: Any]] = []
                let trimmedText = msg.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedText.isEmpty {
                    contentArray.append([
                        "type": "text",
                        "text": trimmedText
                    ])
                }

                // 自动从 Documents/ChatImages 读取会话内历史图片并编码为 Base64
                for fileName in msg.imageFileNames {
                    if let dataURI = ChatStorage.shared.loadBase64DataURI(fileName: fileName) {
                        contentArray.append([
                            "type": "image_url",
                            "image_url": [
                                "url": dataURI
                            ]
                        ])
                    }
                }

                if contentArray.isEmpty {
                    openAIMessages.append([
                        "role": msg.role.rawValue,
                        "content": msg.text
                    ])
                } else {
                    openAIMessages.append([
                        "role": msg.role.rawValue,
                        "content": contentArray
                    ])
                }
            }
        }

        let roundedTemp = (Double(settings.temperature) * 100.0).rounded() / 100.0
        return [
            "model": modelName,
            "messages": openAIMessages,
            "temperature": roundedTemp,
            "stream": true
        ]
    }

    // MARK: - URLSessionDataDelegate (iOS 14.0 兼容流式解析)

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let ctx = activeContext, ctx.taskID == dataTask.taskIdentifier {
            ctx.httpStatusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let ctx = activeContext, ctx.taskID == dataTask.taskIdentifier else {
            return
        }

        if ctx.httpStatusCode != 200 && ctx.httpStatusCode != 0 {
            ctx.errorBodyBuffer.append(data)
            return
        }

        ctx.sseByteBuffer.append(data)

        // 按换行符 0x0A 逐行切片：UTF-8 多字节序列内部绝不会出现 0x0A，因此完整行解码 100% 不会切断中文字符
        while let newlineIndex = ctx.sseByteBuffer.firstIndex(of: 0x0A) {
            let lineData = ctx.sseByteBuffer.subdata(in: 0..<newlineIndex)
            ctx.sseByteBuffer.removeSubrange(0...newlineIndex)
            parseSSELine(lineData, context: ctx)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let ctx = activeContext, ctx.taskID == task.taskIdentifier else {
            return
        }
        activeContext = nil
        DispatchQueue.main.async { [weak self] in
            if self?.activeTask?.taskIdentifier == task.taskIdentifier {
                self?.activeTask = nil
                self?.isStreaming = false
            }
        }

        if let urlError = error as? URLError, urlError.code == .cancelled {
            DispatchQueue.main.async {
                ctx.callbacks.onComplete()
            }
            return
        }

        if let error = error {
            let nsErr = error as NSError
            let errMsg = "网络异常 [\(nsErr.domain) \(nsErr.code)]\n\(error.localizedDescription)"
            ctx.didReportFailure = true
            DispatchQueue.main.async {
                ctx.callbacks.onError(errMsg)
            }
            return
        }

        // HTTP 非 200 状态码：直观输出状态码与服务端原始错误信息
        if ctx.httpStatusCode != 200 {
            let rawData = ctx.errorBodyBuffer.isEmpty ? ctx.sseByteBuffer : ctx.errorBodyBuffer
            let rawText = String(decoding: rawData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let formattedBody = prettyErrorBodyIfPossible(from: rawData) ?? (rawText.isEmpty ? "(服务端未返回错误详情)" : rawText)
            let message = "HTTP 状态码: \(ctx.httpStatusCode)\n\(formattedBody)"
            ctx.didReportFailure = true
            DispatchQueue.main.async {
                ctx.callbacks.onError(message)
            }
            return
        }

        // 处理末尾未带换行符的残留数据（兼容非标准 SSE 结尾或非流式 JSON 回退）
        if !ctx.sseByteBuffer.isEmpty {
            let leftover = ctx.sseByteBuffer
            ctx.sseByteBuffer.removeAll()
            let leftoverString = String(decoding: leftover, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if leftoverString.hasPrefix("data:") {
                parseSSELine(leftover, context: ctx)
            } else if !ctx.didReceiveAnyDelta && !leftoverString.isEmpty {
                parseFallbackFullJSON(leftover, fallbackRawText: leftoverString, context: ctx)
            }
        }

        guard !ctx.didReportFailure else { return }

        DispatchQueue.main.async {
            ctx.callbacks.onComplete()
        }
    }

    // MARK: - SSE & JSON Helpers

    private func parseSSELine(_ lineData: Data, context: StreamTaskContext) {
        guard !lineData.isEmpty else { return }
        var line = String(decoding: lineData, as: UTF8.self)
        if line.hasSuffix("\r") {
            line.removeLast()
        }

        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.hasPrefix(":") {
            return
        }

        guard trimmed.hasPrefix("data:") else {
            return
        }

        let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        if payload.isEmpty {
            return
        }

        if payload == "[DONE]" {
            context.didReachDoneMarker = true
            return
        }

        guard let jsonData = payload.data(using: .utf8),
              let jsonObj = try? JSONSerialization.jsonObject(with: jsonData, options: []),
              let dict = jsonObj as? [String: Any] else {
            return
        }

        // 兼容部分网关在 200 SSE 流中返回 {"error": {...}}
        if let errObj = dict["error"] {
            let detail: String
            if let errDict = errObj as? [String: Any], let msg = errDict["message"] as? String {
                let code = errDict["code"].map { "\($0)" } ?? ""
                detail = code.isEmpty ? msg : "[\(code)] \(msg)"
            } else {
                detail = "\(errObj)"
            }
            context.didReportFailure = true
            DispatchQueue.main.async {
                context.callbacks.onError("流式响应返回错误：\n\(detail)")
            }
            return
        }

        guard let choices = dict["choices"] as? [[String: Any]],
              let firstChoice = choices.first else {
            return
        }

        if let delta = firstChoice["delta"] as? [String: Any] {
            if let text = extractContentText(from: delta["content"]), !text.isEmpty {
                context.didReceiveAnyDelta = true
                DispatchQueue.main.async {
                    context.callbacks.onDelta(text)
                }
            }
        } else if let message = firstChoice["message"] as? [String: Any],
                  let text = extractContentText(from: message["content"]),
                  !text.isEmpty {
            context.didReceiveAnyDelta = true
            DispatchQueue.main.async {
                context.callbacks.onDelta(text)
            }
        }
    }

    private func parseFallbackFullJSON(_ data: Data, fallbackRawText: String, context: StreamTaskContext) {
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = obj as? [String: Any] else {
            return
        }

        if dict["error"] != nil {
            let readable = prettyErrorBodyIfPossible(from: data) ?? fallbackRawText
            context.didReportFailure = true
            DispatchQueue.main.async {
                context.callbacks.onError("服务端返回错误：\n\(readable)")
            }
            return
        }

        if let choices = dict["choices"] as? [[String: Any]],
           let first = choices.first,
           let message = first["message"] as? [String: Any],
           let content = extractContentText(from: message["content"]),
           !content.isEmpty {
            context.didReceiveAnyDelta = true
            DispatchQueue.main.async {
                context.callbacks.onDelta(content)
            }
        }
    }

    private func extractContentText(from rawContent: Any?) -> String? {
        if let str = rawContent as? String {
            return str
        }
        if let parts = rawContent as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined()
            return joined.isEmpty ? nil : joined
        }
        return nil
    }

    private func prettyErrorBodyIfPossible(from data: Data) -> String? {
        guard !data.isEmpty,
              let jsonObj = try? JSONSerialization.jsonObject(with: data, options: []),
              let prettyData = try? JSONSerialization.data(withJSONObject: jsonObj, options: [.prettyPrinted]),
              let prettyStr = String(data: prettyData, encoding: .utf8) else {
            return nil
        }
        return prettyStr
    }
}
