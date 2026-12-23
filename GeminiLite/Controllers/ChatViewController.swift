import UIKit
import PhotosUI
import AVFoundation

final class ChatViewController: UIViewController {

    private enum CameraPurpose {
        case instantPhotoTranslate
        case attachToInputBar
    }

    // MARK: - Data & Services

    private let streamClient = GeminiStreamClient()
    private var sessions: [ChatSession] = []
    private var currentSession: ChatSession = ChatSession()

    private var cameraPurpose: CameraPurpose = .attachToInputBar

    // 流式打字机节流刷新状态
    private var streamingBufferText: String = ""
    private var streamingRefreshTimer: Timer?
    private var hasPendingStreamingUIUpdate: Bool = false

    // MARK: - UI Elements

    private let navTitleButton: UIButton = {
        let btn = UIButton(type: .system)
        btn.titleLabel?.numberOfLines = 2
        btn.titleLabel?.textAlignment = .center
        return btn
    }()

    private lazy var tableView: UITableView = {
        let tv = UITableView(frame: .zero, style: .plain)
        tv.separatorStyle = .none
        tv.backgroundColor = .systemBackground
        tv.keyboardDismissMode = .interactive
        tv.rowHeight = UITableView.automaticDimension
        tv.estimatedRowHeight = 88
        tv.contentInset = UIEdgeInsets(top: 10, left: 0, bottom: 12, right: 0)
        tv.register(MessageBubbleCell.self, forCellReuseIdentifier: MessageBubbleCell.reuseIdentifier)
        tv.dataSource = self
        tv.delegate = self
        tv.translatesAutoresizingMaskIntoConstraints = false
        return tv
    }()

    private lazy var emptyStateView: UIView = {
        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = UILabel()
        titleLabel.text = "Gemini 多模态助手"
        titleLabel.font = .systemFont(ofSize: 21, weight: .bold)
        titleLabel.textColor = .label

        let subtitleLabel = UILabel()
        subtitleLabel.text = "专为 iPhone X · iOS 14 原生优化\n点击右上角相机可「一键拍照翻译」"
        subtitleLabel.font = .systemFont(ofSize: 14)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 0
        subtitleLabel.textAlignment = .center

        let quickTranslateBtn = UIButton(type: .system)
        quickTranslateBtn.setTitle("📷 立即拍照翻译", for: .normal)
        quickTranslateBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        quickTranslateBtn.setTitleColor(.white, for: .normal)
        quickTranslateBtn.backgroundColor = .systemBlue
        quickTranslateBtn.layer.cornerRadius = 20
        quickTranslateBtn.contentEdgeInsets = UIEdgeInsets(top: 10, left: 22, bottom: 10, right: 22)
        quickTranslateBtn.addTarget(self, action: #selector(handleQuickPhotoTranslateTapped), for: .touchUpInside)

        stack.addArrangedSubview(titleLabel)
        stack.addArrangedSubview(subtitleLabel)
        stack.addArrangedSubview(quickTranslateBtn)

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: -20),
            stack.widthAnchor.constraint(lessThanOrEqualTo: container.widthAnchor, constant: -48)
        ])
        return container
    }()

    private let inputBackgroundContainer: UIView = {
        let view = UIView()
        view.backgroundColor = .systemBackground
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let inputBar: ChatInputBarView = {
        let bar = ChatInputBarView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        return bar
    }()

    private var inputBarBottomConstraint: NSLayoutConstraint!
    private var currentKeyboardOverlap: CGFloat = 0

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        setupNavigationBar()
        setupLayout()
        bindInputBarActions()
        loadInitialSession()
        registerKeyboardNotifications()
        bootstrapLiveModelsIfNeeded()
    }

    deinit {
        streamingRefreshTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateInputBarBottomOffset()
    }

    // MARK: - Setup UI

    private func setupNavigationBar() {
        // 左侧：历史会话按钮
        let historyIcon = UIImage(systemName: "list.bullet")
        if let icon = historyIcon {
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                image: icon,
                style: .plain,
                target: self,
                action: #selector(handleHistoryTapped)
            )
        } else {
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                title: "历史",
                style: .plain,
                target: self,
                action: #selector(handleHistoryTapped)
            )
        }
        navigationItem.leftBarButtonItem?.accessibilityLabel = "历史会话"

        // 中间：显示当前模型名（点击直接弹出实时模型选择器，一键抓取切换）
        navTitleButton.addTarget(self, action: #selector(handleModelTitleTapped), for: .touchUpInside)
        updateNavigationModelTitle()
        navigationItem.titleView = navTitleButton

        // 右侧两个按钮：「拍照翻译」快捷按钮（相机图标） + 「设置」按钮
        let settingsItem: UIBarButtonItem
        if let gearIcon = UIImage(systemName: "gear") {
            settingsItem = UIBarButtonItem(
                image: gearIcon,
                style: .plain,
                target: self,
                action: #selector(handleSettingsTapped)
            )
        } else {
            settingsItem = UIBarButtonItem(
                title: "设置",
                style: .plain,
                target: self,
                action: #selector(handleSettingsTapped)
            )
        }
        settingsItem.accessibilityLabel = "设置"

        let translateItem: UIBarButtonItem
        if let camIcon = UIImage(systemName: "camera.fill") ?? UIImage(systemName: "camera") {
            translateItem = UIBarButtonItem(
                image: camIcon,
                style: .plain,
                target: self,
                action: #selector(handleQuickPhotoTranslateTapped)
            )
        } else {
            translateItem = UIBarButtonItem(
                title: "拍照翻译",
                style: .plain,
                target: self,
                action: #selector(handleQuickPhotoTranslateTapped)
            )
        }
        translateItem.accessibilityLabel = "一键拍照翻译"

        navigationItem.rightBarButtonItems = [settingsItem, translateItem]
    }

    private func updateNavigationModelTitle() {
        let modelName = AppSettings.shared.modelID
        let displayModel = modelName.isEmpty ? "点击抓取选择模型 ▾" : "\(modelName) ▾"
        let titleAttr = NSMutableAttributedString(
            string: "Gemini\n",
            attributes: [
                .font: UIFont.systemFont(ofSize: 11, weight: .regular),
                .foregroundColor: UIColor.secondaryLabel
            ]
        )
        titleAttr.append(
            NSAttributedString(
                string: displayModel,
                attributes: [
                    .font: UIFont.systemFont(ofSize: 14, weight: .semibold),
                    .foregroundColor: modelName.isEmpty ? UIColor.systemBlue : UIColor.label
                ]
            )
        )
        navTitleButton.setAttributedTitle(titleAttr, for: .normal)
        navTitleButton.sizeToFit()
    }

    /// 启动或保存设置后：若已填 API Key 但尚未选定模型（或尚无缓存），自动从接口实时抓取最新模型并选中
    private func bootstrapLiveModelsIfNeeded() {
        let settings = AppSettings.shared
        guard !settings.apiKey.isEmpty else { return }
        guard settings.modelID.isEmpty || settings.cachedModels.isEmpty else { return }

        ModelService.shared.fetchAvailableModels { [weak self] result in
            guard let self = self else { return }
            if case .success(let models) = result {
                if AppSettings.shared.modelID.isEmpty,
                   let best = ModelService.shared.pickBestDefaultModel(from: models) {
                    AppSettings.shared.modelID = best.id
                    self.updateNavigationModelTitle()
                    ToastView.show(message: "已自动抓取并选用：\(best.id)", in: self.view)
                }
            }
        }
    }

    private func setupLayout() {
        view.addSubview(tableView)
        view.addSubview(emptyStateView)
        view.addSubview(inputBackgroundContainer)
        inputBackgroundContainer.addSubview(inputBar)

        inputBarBottomConstraint = inputBar.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: 0)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: inputBackgroundContainer.topAnchor),

            emptyStateView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            emptyStateView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            emptyStateView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            emptyStateView.bottomAnchor.constraint(equalTo: inputBackgroundContainer.topAnchor),

            inputBackgroundContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            inputBackgroundContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            inputBackgroundContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            inputBackgroundContainer.topAnchor.constraint(equalTo: inputBar.topAnchor),

            inputBar.leadingAnchor.constraint(equalTo: inputBackgroundContainer.leadingAnchor),
            inputBar.trailingAnchor.constraint(equalTo: inputBackgroundContainer.trailingAnchor),
            inputBarBottomConstraint
        ])

        let tableTap = UITapGestureRecognizer(target: self, action: #selector(handleTableBackgroundTap))
        tableTap.cancelsTouchesInView = false
        tableView.addGestureRecognizer(tableTap)
    }

    private func bindInputBarActions() {
        inputBar.onAddAttachmentTapped = { [weak self] sourceView in
            self?.presentAttachmentActionSheet(sourceView: sourceView)
        }

        inputBar.onSendTapped = { [weak self] text, pendingImages in
            self?.handleUserSendFromInputBar(text: text, processedImages: pendingImages)
        }

        inputBar.onStopTapped = { [weak self] in
            self?.stopActiveStreaming()
        }
    }

    // MARK: - Session Management

    private func loadInitialSession() {
        sessions = ChatStorage.shared.loadSessions()
        if let first = sessions.first {
            currentSession = first
        } else {
            let fresh = ChatSession()
            sessions = [fresh]
            currentSession = fresh
            ChatStorage.shared.saveSessions(sessions)
        }
        refreshConversationUI(scrollToBottom: false)
    }

    private func syncCurrentSessionToStorage() {
        if let idx = sessions.firstIndex(where: { $0.id == currentSession.id }) {
            sessions[idx] = currentSession
        } else {
            sessions.insert(currentSession, at: 0)
        }
        sessions.sort { $0.updatedAt > $1.updatedAt }
        ChatStorage.shared.saveSessions(sessions)
    }

    private func refreshConversationUI(scrollToBottom: Bool) {
        emptyStateView.isHidden = !currentSession.messages.isEmpty
        tableView.reloadData()
        if scrollToBottom {
            scrollToBottomIfPossible(animated: false)
        }
    }

    private func createAndSwitchToNewSession() {
        stopActiveStreaming()
        // 若当前会话已经是空白新会话，则直接复用
        if currentSession.messages.isEmpty {
            ToastView.show(message: "当前已是新对话", in: view)
            return
        }
        let fresh = ChatSession()
        sessions.insert(fresh, at: 0)
        currentSession = fresh
        ChatStorage.shared.saveSessions(sessions)
        inputBar.clearInputs()
        refreshConversationUI(scrollToBottom: false)
    }

    private func switchToSession(withID sessionID: String) {
        guard sessionID != currentSession.id,
              let target = sessions.first(where: { $0.id == sessionID }) else {
            return
        }
        stopActiveStreaming()
        currentSession = target
        inputBar.clearInputs()
        refreshConversationUI(scrollToBottom: true)
    }

    private func deleteSessionAndResolveActive(sessionID: String) -> ChatSession {
        if sessionID == currentSession.id {
            stopActiveStreaming()
        }
        ChatStorage.shared.deleteSession(withID: sessionID, from: &sessions)
        if sessionID == currentSession.id {
            if let next = sessions.first {
                currentSession = next
            } else {
                let fresh = ChatSession()
                sessions = [fresh]
                currentSession = fresh
                ChatStorage.shared.saveSessions(sessions)
            }
            refreshConversationUI(scrollToBottom: false)
        }
        return currentSession
    }

    // MARK: - Keyboard & iPhone X Bottom Safe Area

    private func registerKeyboardNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardWillChangeFrame(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
    }

    private func updateInputBarBottomOffset() {
        let effectiveInset = max(view.safeAreaInsets.bottom, currentKeyboardOverlap)
        inputBarBottomConstraint.constant = -effectiveInset
    }

    @objc private func handleKeyboardWillChangeFrame(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let endFrame = (userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else {
            return
        }

        let duration = (userInfo[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let curveRaw = (userInfo[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7
        let options = UIView.AnimationOptions(rawValue: curveRaw << 16)

        let frameInView = view.convert(endFrame, from: nil)
        let intersection = view.bounds.intersection(frameInView)
        currentKeyboardOverlap = intersection.isNull ? 0 : max(0, view.bounds.maxY - intersection.minY)
        updateInputBarBottomOffset()

        let shouldAutoScroll = isTableNearBottom()
        UIView.animate(withDuration: duration, delay: 0, options: options, animations: {
            self.view.layoutIfNeeded()
            if shouldAutoScroll {
                self.scrollToBottomIfPossible(animated: false)
            }
        }, completion: nil)
    }

    @objc private func handleTableBackgroundTap() {
        view.endEditing(true)
    }

    // MARK: - Navigation Actions

    @objc private func handleHistoryTapped() {
        view.endEditing(true)
        let listVC = SessionListViewController(sessions: sessions, activeSessionID: currentSession.id)
        listVC.onSelectSession = { [weak self] sessionID in
            self?.switchToSession(withID: sessionID)
        }
        listVC.onCreateNewSession = { [weak self] in
            self?.createAndSwitchToNewSession()
        }
        listVC.onDeleteSession = { [weak self] sessionID in
            guard let self = self else { return ChatSession() }
            return self.deleteSessionAndResolveActive(sessionID: sessionID)
        }
        let nav = UINavigationController(rootViewController: listVC)
        present(nav, animated: true, completion: nil)
    }

    @objc private func handleModelTitleTapped() {
        view.endEditing(true)
        guard ensureAPIKeyConfiguredOrPrompt() else { return }

        let pickerVC = ModelPickerViewController(
            baseURL: AppSettings.shared.baseURL,
            apiKey: AppSettings.shared.apiKey,
            selectedModelID: AppSettings.shared.modelID,
            initialModels: AppSettings.shared.cachedModels,
            autoRefreshOnOpen: AppSettings.shared.cachedModels.isEmpty
        )
        pickerVC.onSelectModel = { [weak self] newModelID in
            guard let self = self else { return }
            AppSettings.shared.modelID = newModelID
            self.updateNavigationModelTitle()
            ToastView.show(message: "已切换模型：\(newModelID)", in: self.view)
        }
        let nav = UINavigationController(rootViewController: pickerVC)
        present(nav, animated: true, completion: nil)
    }

    @objc private func handleSettingsTapped() {
        view.endEditing(true)
        let settingsVC = SettingsViewController()
        settingsVC.onSettingsSaved = { [weak self] in
            guard let self = self else { return }
            self.updateNavigationModelTitle()
            ToastView.show(message: "设置已保存", in: self.view)
            self.bootstrapLiveModelsIfNeeded()
        }
        let nav = UINavigationController(rootViewController: settingsVC)
        present(nav, animated: true, completion: nil)
    }

    /// 核心场景：导航栏右上角「一键拍照翻译」
    @objc private func handleQuickPhotoTranslateTapped() {
        view.endEditing(true)
        guard !streamClient.isStreaming else {
            ToastView.show(message: "当前正在生成回复，请稍候或先停止", in: view)
            return
        }
        guard ensureAPIKeyConfiguredOrPrompt() else { return }

        cameraPurpose = .instantPhotoTranslate
        presentSystemCamera(allowFallbackToLibraryForTranslate: true)
    }

    private func ensureAPIKeyConfiguredOrPrompt() -> Bool {
        let key = AppSettings.shared.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.isEmpty else { return true }

        let alert = UIAlertController(
            title: "请先配置 API Key",
            message: "开始对话或一键拍照翻译前，请在设置页填入您的 Gemini API Key。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "前往设置", style: .default, handler: { [weak self] _ in
            self?.handleSettingsTapped()
        }))
        present(alert, animated: true, completion: nil)
        return false
    }

    // MARK: - Attachment ActionSheet (拍照 / 从相册选择 / 粘贴剪贴板图片)

    private func presentAttachmentActionSheet(sourceView: UIView) {
        view.endEditing(true)
        guard inputBar.remainingImageSlots > 0 else {
            ToastView.show(message: "单条消息最多附带 \(ChatInputBarView.maxImagesCount) 张图片", in: view)
            return
        }

        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)

        sheet.addAction(UIAlertAction(title: "拍照", style: .default, handler: { [weak self] _ in
            guard let self = self else { return }
            self.cameraPurpose = .attachToInputBar
            self.presentSystemCamera(allowFallbackToLibraryForTranslate: false)
        }))

        sheet.addAction(UIAlertAction(title: "从相册选择", style: .default, handler: { [weak self] _ in
            self?.presentPhotoLibraryPicker()
        }))

        sheet.addAction(UIAlertAction(title: "粘贴剪贴板图片", style: .default, handler: { [weak self] _ in
            self?.pasteImagesFromClipboard()
        }))

        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))

        if let popover = sheet.popoverPresentationController {
            popover.sourceView = sourceView
            popover.sourceRect = sourceView.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    // MARK: - Camera & Photo Pickers

    private func presentSystemCamera(allowFallbackToLibraryForTranslate: Bool) {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            if allowFallbackToLibraryForTranslate {
                let alert = UIAlertController(
                    title: "当前设备相机不可用",
                    message: "是否改为从相册选图并立即翻译？",
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
                alert.addAction(UIAlertAction(title: "从相册选图翻译", style: .default, handler: { [weak self] _ in
                    self?.presentSinglePhotoPickerForInstantTranslate()
                }))
                present(alert, animated: true, completion: nil)
            } else {
                ToastView.show(message: "当前设备不支持相机", in: view)
            }
            return
        }

        let authStatus = AVCaptureDevice.authorizationStatus(for: .video)
        switch authStatus {
        case .authorized:
            launchCameraPicker()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if granted {
                        self.launchCameraPicker()
                    } else {
                        self.showCameraPermissionDeniedAlert()
                    }
                }
            }
        case .denied, .restricted:
            showCameraPermissionDeniedAlert()
        @unknown default:
            launchCameraPicker()
        }
    }

    private func launchCameraPicker() {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        if UIImagePickerController.isCameraDeviceAvailable(.rear) {
            picker.cameraDevice = .rear
        }
        picker.allowsEditing = false
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    private func presentSinglePhotoPickerForInstantTranslate() {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = false
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    private func showCameraPermissionDeniedAlert() {
        let alert = UIAlertController(
            title: "未开启相机权限",
            message: "请在系统设置中允许 Gemini 访问相机，以便使用拍照识图与一键拍照翻译。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "打开系统设置", style: .default, handler: { _ in
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }))
        present(alert, animated: true, completion: nil)
    }

    private func presentPhotoLibraryPicker() {
        let remaining = inputBar.remainingImageSlots
        guard remaining > 0 else { return }

        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = remaining

        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    private func pasteImagesFromClipboard() {
        let pasteboard = UIPasteboard.general
        var rawImages: [UIImage] = []
        if let multiple = pasteboard.images, !multiple.isEmpty {
            rawImages = multiple
        } else if let single = pasteboard.image {
            rawImages = [single]
        }

        guard !rawImages.isEmpty else {
            ToastView.show(message: "剪贴板中未检测到图片", in: view)
            return
        }

        let limited = Array(rawImages.prefix(inputBar.remainingImageSlots))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let processed = limited.compactMap { ImageProcessor.process($0) }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if processed.isEmpty {
                    ToastView.show(message: "解析剪贴板图片失败", in: self.view)
                } else {
                    self.inputBar.appendPendingImages(processed)
                    ToastView.show(message: "已粘贴 \(processed.count) 张图片", in: self.view)
                }
            }
        }
    }

    // MARK: - Sending & Streaming Workflow

    private func handleUserSendFromInputBar(text: String, processedImages: [ProcessedImage]) {
        guard ensureAPIKeyConfiguredOrPrompt() else { return }

        var finalPrompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var usedAutoTranslatePrompt = false

        // 若附带了图片但未填文字直接点击发送，自动应用「拍照翻译默认提示词」
        if finalPrompt.isEmpty && !processedImages.isEmpty {
            finalPrompt = AppSettings.shared.photoTranslatePrompt
            usedAutoTranslatePrompt = true
        }

        guard !finalPrompt.isEmpty || !processedImages.isEmpty else { return }

        view.endEditing(true)
        inputBar.clearInputs()

        if usedAutoTranslatePrompt {
            ToastView.show(message: "已自动使用拍照翻译提示词发送", in: view)
        }

        dispatchChatRequest(
            promptText: finalPrompt,
            processedImages: processedImages,
            isQuickPhotoTranslate: usedAutoTranslatePrompt
        )
    }

    private func dispatchChatRequest(
        promptText: String,
        processedImages: [ProcessedImage],
        isQuickPhotoTranslate: Bool
    ) {
        // 若用户刚填好 API Key 尚未选定模型便直接发送/拍照翻译，先自动实时抓取模型再继续发送
        if AppSettings.shared.modelID.isEmpty {
            ToastView.show(message: "正在首次自动抓取可用模型...", in: view)
            ModelService.shared.fetchAvailableModels { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success(let models):
                    if let best = ModelService.shared.pickBestDefaultModel(from: models) {
                        AppSettings.shared.modelID = best.id
                        self.updateNavigationModelTitle()
                        self.executeChatRequestWithSelectedModel(
                            promptText: promptText,
                            processedImages: processedImages,
                            isQuickPhotoTranslate: isQuickPhotoTranslate
                        )
                    } else {
                        ToastView.show(message: "未获取到可用模型，请前往设置手动填写", in: self.view)
                    }
                case .failure(let error):
                    let alert = UIAlertController(
                        title: "自动抓取模型失败",
                        message: error.localizedDescription,
                        preferredStyle: .alert
                    )
                    alert.addAction(UIAlertAction(title: "去设置", style: .default, handler: { [weak self] _ in
                        self?.handleSettingsTapped()
                    }))
                    alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
                    self.present(alert, animated: true, completion: nil)
                }
            }
            return
        }

        executeChatRequestWithSelectedModel(
            promptText: promptText,
            processedImages: processedImages,
            isQuickPhotoTranslate: isQuickPhotoTranslate
        )
    }

    private func executeChatRequestWithSelectedModel(
        promptText: String,
        processedImages: [ProcessedImage],
        isQuickPhotoTranslate: Bool
    ) {
        // 1. 将预处理后的 JPEG 写入 Documents/ChatImages/，JSON 中只存文件名
        var savedFileNames: [String] = []
        for item in processedImages {
            if let fileName = ChatStorage.shared.saveImageJPEG(item.jpegData, previewImage: item.image) {
                savedFileNames.append(fileName)
            }
        }

        // 2. 自动为首条消息生成会话标题
        if currentSession.messages.isEmpty {
            currentSession.title = generateSessionTitle(
                from: promptText,
                hasImages: !savedFileNames.isEmpty,
                isQuickPhotoTranslate: isQuickPhotoTranslate
            )
        }

        let userMessage = ChatMessage(
            role: .user,
            text: promptText,
            imageFileNames: savedFileNames
        )
        let assistantPlaceholder = ChatMessage(
            role: .assistant,
            text: ""
        )

        currentSession.messages.append(userMessage)
        currentSession.messages.append(assistantPlaceholder)
        currentSession.updatedAt = Date()
        syncCurrentSessionToStorage()

        // 3. 启动流式请求（先发起使 isStreaming 立即置为 true，首帧即展示「正在思考...」）
        streamingBufferText = ""
        hasPendingStreamingUIUpdate = false
        inputBar.setStreaming(true)
        startStreamingRefreshTimer()

        let contextMessages = Array(currentSession.messages.dropLast())

        streamClient.startStream(
            messages: contextMessages,
            settings: .shared,
            callbacks: GeminiStreamClient.Callbacks(
                onDelta: { [weak self] delta in
                    guard let self = self else { return }
                    self.streamingBufferText += delta
                    self.hasPendingStreamingUIUpdate = true
                },
                onComplete: { [weak self] in
                    self?.finalizeStreamingSuccess()
                },
                onError: { [weak self] errorMessage in
                    self?.finalizeStreamingError(errorMessage)
                }
            )
        )

        emptyStateView.isHidden = true
        tableView.reloadData()
        scrollToBottomIfPossible(animated: true)
    }

    private func stopActiveStreaming() {
        guard streamClient.isStreaming else { return }
        streamClient.cancelCurrentStream()
        finalizeStreamingSuccess(wasStoppedManually: true)
    }

    private func startStreamingRefreshTimer() {
        streamingRefreshTimer?.invalidate()
        streamingRefreshTimer = Timer.scheduledTimer(
            timeInterval: 0.055,
            target: self,
            selector: #selector(handleStreamingTimerTick),
            userInfo: nil,
            repeats: true
        )
        if let timer = streamingRefreshTimer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    @objc private func handleStreamingTimerTick() {
        guard hasPendingStreamingUIUpdate else { return }
        hasPendingStreamingUIUpdate = false
        applyStreamingTextToLastBubble(text: streamingBufferText)
    }

    private func applyStreamingTextToLastBubble(text: String) {
        guard !currentSession.messages.isEmpty else { return }
        let lastIndex = currentSession.messages.count - 1
        guard currentSession.messages[lastIndex].role == .assistant else { return }

        currentSession.messages[lastIndex].text = text
        let indexPath = IndexPath(row: lastIndex, section: 0)
        let wasNearBottom = isTableNearBottom(threshold: 110)

        if let visibleCell = tableView.cellForRow(at: indexPath) as? MessageBubbleCell {
            UIView.performWithoutAnimation {
                visibleCell.updateStreamingText(text)
                tableView.beginUpdates()
                tableView.endUpdates()
            }
        }

        if wasNearBottom {
            scrollToBottomIfPossible(animated: false)
        }
    }

    private func finalizeStreamingSuccess(wasStoppedManually: Bool = false) {
        streamingRefreshTimer?.invalidate()
        streamingRefreshTimer = nil
        hasPendingStreamingUIUpdate = false
        inputBar.setStreaming(false)

        guard !currentSession.messages.isEmpty else { return }
        let lastIndex = currentSession.messages.count - 1
        guard currentSession.messages[lastIndex].role == .assistant else { return }

        var finalText = streamingBufferText
        if finalText.isEmpty {
            finalText = wasStoppedManually ? "[已停止生成]" : "(模型未返回文本内容)"
        }
        currentSession.messages[lastIndex].text = finalText
        currentSession.updatedAt = Date()
        syncCurrentSessionToStorage()

        tableView.reloadData()
        if isTableNearBottom(threshold: 140) {
            scrollToBottomIfPossible(animated: true)
        }
    }

    private func finalizeStreamingError(_ errorDescription: String) {
        streamingRefreshTimer?.invalidate()
        streamingRefreshTimer = nil
        hasPendingStreamingUIUpdate = false
        inputBar.setStreaming(false)

        guard !currentSession.messages.isEmpty else { return }
        let lastIndex = currentSession.messages.count - 1
        guard currentSession.messages[lastIndex].role == .assistant else { return }

        var displayError = errorDescription
        if errorDescription.contains("404") || errorDescription.contains("NOT_FOUND") {
            displayError += "\n\n💡 提示：当前选中的模型可能不可用或已停用，请点击顶部模型名称重新抓取并切换最新模型。"
        }

        if streamingBufferText.isEmpty {
            currentSession.messages[lastIndex].text = "⚠️ 请求失败\n\(displayError)"
            currentSession.messages[lastIndex].isError = true
        } else {
            currentSession.messages[lastIndex].text = streamingBufferText + "\n\n⚠️ 流中断：\n\(displayError)"
        }
        currentSession.updatedAt = Date()
        syncCurrentSessionToStorage()

        tableView.reloadData()
        scrollToBottomIfPossible(animated: true)
    }

    private func generateSessionTitle(
        from prompt: String,
        hasImages: Bool,
        isQuickPhotoTranslate: Bool
    ) -> String {
        if isQuickPhotoTranslate {
            let formatter = DateFormatter()
            formatter.dateFormat = "MM-dd HH:mm"
            return "拍照翻译 \(formatter.string(from: Date()))"
        }
        let singleLine = prompt
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if singleLine.isEmpty {
            return hasImages ? "图片识图对话" : "新对话"
        }
        if singleLine.count <= 18 {
            return singleLine
        }
        return String(singleLine.prefix(18)) + "..."
    }

    // MARK: - Scroll Helpers

    private func isTableNearBottom(threshold: CGFloat = 90) -> Bool {
        let contentHeight = tableView.contentSize.height
        let visibleHeight = tableView.bounds.height - tableView.adjustedContentInset.top - tableView.adjustedContentInset.bottom
        guard contentHeight > visibleHeight else { return true }
        let maxOffsetY = contentHeight - tableView.bounds.height + tableView.adjustedContentInset.bottom
        return (maxOffsetY - tableView.contentOffset.y) <= threshold
    }

    private func scrollToBottomIfPossible(animated: Bool) {
        let count = currentSession.messages.count
        guard count > 0 else { return }
        let lastIndexPath = IndexPath(row: count - 1, section: 0)
        tableView.scrollToRow(at: lastIndexPath, at: .bottom, animated: animated)
    }

    private func presentFullScreenImagePreview(fileName: String) {
        view.endEditing(true)
        guard let fullImage = ChatStorage.shared.loadFullImage(fileName: fileName) else {
            ToastView.show(message: "原图文件不存在", in: view)
            return
        }
        let previewVC = ImagePreviewViewController(image: fullImage)
        present(previewVC, animated: true, completion: nil)
    }
}

// MARK: - UITableViewDataSource & UITableViewDelegate

extension ChatViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return currentSession.messages.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(
            withIdentifier: MessageBubbleCell.reuseIdentifier,
            for: indexPath
        ) as? MessageBubbleCell else {
            return UITableViewCell()
        }

        let msg = currentSession.messages[indexPath.row]
        let isLastStreamingRow = streamClient.isStreaming
            && (indexPath.row == currentSession.messages.count - 1)
            && (msg.role == .assistant)

        cell.configure(with: msg, isStreamingPlaceholder: isLastStreamingRow)

        cell.onImageTapped = { [weak self] fileName in
            self?.presentFullScreenImagePreview(fileName: fileName)
        }
        cell.onLongPressCopy = { [weak self] _ in
            guard let self = self else { return }
            ToastView.show(message: "已复制文本到剪贴板", in: self.view)
        }

        return cell
    }
}

// MARK: - UIImagePickerControllerDelegate (相机拍照 & 一键拍照翻译直发)

extension ChatViewController: UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
    }

    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        let purpose = self.cameraPurpose
        let pickedImage = (info[.originalImage] as? UIImage) ?? (info[.editedImage] as? UIImage)

        picker.dismiss(animated: true) { [weak self] in
            guard let self = self else { return }
            guard let rawImage = pickedImage else {
                ToastView.show(message: "未能获取拍摄照片", in: self.view)
                return
            }

            // 在后台线程执行 UIGraphicsImageRenderer 去 EXIF 旋转 + 1600px 缩放 + 0.75 JPEG 压缩
            DispatchQueue.global(qos: .userInitiated).async {
                guard let processed = ImageProcessor.process(rawImage) else {
                    DispatchQueue.main.async {
                        ToastView.show(message: "图片预处理失败", in: self.view)
                    }
                    return
                }

                DispatchQueue.main.async {
                    switch purpose {
                    case .instantPhotoTranslate:
                        let translatePrompt = AppSettings.shared.photoTranslatePrompt
                        self.dispatchChatRequest(
                            promptText: translatePrompt,
                            processedImages: [processed],
                            isQuickPhotoTranslate: true
                        )
                    case .attachToInputBar:
                        self.inputBar.appendPendingImages([processed])
                    }
                }
            }
        }
    }
}

// MARK: - PHPickerViewControllerDelegate (iOS 14.0 原生多选相册)

extension ChatViewController: PHPickerViewControllerDelegate {

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true, completion: nil)
        guard !results.isEmpty else { return }

        let maxCount = inputBar.remainingImageSlots
        guard maxCount > 0 else { return }
        let selectedResults = Array(results.prefix(maxCount))

        let group = DispatchGroup()
        let lock = NSLock()
        var orderedImages = [Int: ProcessedImage]()

        for (index, result) in selectedResults.enumerated() {
            let provider = result.itemProvider
            group.enter()

            if provider.canLoadObject(ofClass: UIImage.self) {
                provider.loadObject(ofClass: UIImage.self) { reading, _ in
                    if let uiImage = reading as? UIImage,
                       let processed = ImageProcessor.process(uiImage) {
                        lock.lock()
                        orderedImages[index] = processed
                        lock.unlock()
                        group.leave()
                    } else {
                        // 回退至 public.image 二进制读取，兼容部分 iOS 14 HEIC 照片
                        Self.fallbackLoadImageData(from: provider) { processed in
                            if let processed = processed {
                                lock.lock()
                                orderedImages[index] = processed
                                lock.unlock()
                            }
                            group.leave()
                        }
                    }
                }
            } else {
                Self.fallbackLoadImageData(from: provider) { processed in
                    if let processed = processed {
                        lock.lock()
                        orderedImages[index] = processed
                        lock.unlock()
                    }
                    group.leave()
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            let sorted = (0..<selectedResults.count).compactMap { orderedImages[$0] }
            if sorted.isEmpty {
                ToastView.show(message: "未能读取所选图片", in: self.view)
            } else {
                self.inputBar.appendPendingImages(sorted)
            }
        }
    }

    private static func fallbackLoadImageData(
        from provider: NSItemProvider,
        completion: @escaping (ProcessedImage?) -> Void
    ) {
        guard provider.hasItemConformingToTypeIdentifier("public.image") else {
            completion(nil)
            return
        }
        provider.loadDataRepresentation(forTypeIdentifier: "public.image") { data, _ in
            guard let data = data,
                  let image = UIImage(data: data),
                  let processed = ImageProcessor.process(image) else {
                completion(nil)
                return
            }
            completion(processed)
        }
    }
}
