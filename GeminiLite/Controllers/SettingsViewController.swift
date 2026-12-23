import UIKit

final class SettingsViewController: UIViewController {

    var onSettingsSaved: (() -> Void)?

    private let scrollView: UIScrollView = {
        let sv = UIScrollView()
        sv.alwaysBounceVertical = true
        sv.keyboardDismissMode = .interactive
        sv.translatesAutoresizingMaskIntoConstraints = false
        return sv
    }()

    private let contentStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 16
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private let baseURLField = UITextField()
    private let apiKeyField = UITextField()
    private let toggleKeyVisibilityButton = UIButton(type: .system)
    private let modelIDField = UITextField()
    private var modelTagButtons: [UIButton] = []

    private let temperatureValueLabel = UILabel()
    private let temperatureSlider = UISlider()

    private let photoTranslatePromptTextView = UITextView()
    private let systemPromptTextView = UITextView()
    private let storageInfoLabel = UILabel()

    private var isAPIKeyVisible = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "设置"
        view.backgroundColor = .systemGroupedBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "取消",
            style: .plain,
            target: self,
            action: #selector(handleCancel)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "保存",
            style: .done,
            target: self,
            action: #selector(handleSave)
        )

        setupLayout()
        loadCurrentSettings()
        registerKeyboardNotifications()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupLayout() {
        view.addSubview(scrollView)
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -28),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -16),
            contentStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -32)
        ])

        let tapDismiss = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tapDismiss.cancelsTouchesInView = false
        scrollView.addGestureRecognizer(tapDismiss)

        // 1. 接口与密钥卡片
        contentStack.addArrangedSubview(buildAPISectionCard())

        // 2. 模型与温度卡片
        contentStack.addArrangedSubview(buildModelSectionCard())

        // 3. 拍照翻译提示词卡片
        contentStack.addArrangedSubview(buildPhotoTranslateSectionCard())

        // 4. 全局 System Prompt 卡片
        contentStack.addArrangedSubview(buildSystemPromptSectionCard())

        // 5. 本地图片存储统计
        storageInfoLabel.font = .systemFont(ofSize: 12)
        storageInfoLabel.textColor = .secondaryLabel
        storageInfoLabel.textAlignment = .center
        storageInfoLabel.numberOfLines = 0
        contentStack.addArrangedSubview(storageInfoLabel)
    }

    private func makeCardContainer() -> UIStackView {
        let card = UIStackView()
        card.axis = .vertical
        card.spacing = 10
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 12
        card.isLayoutMarginsRelativeArrangement = true
        card.layoutMargins = UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        return card
    }

    private func makeSectionHeader(title: String, actionTitle: String? = nil, action: Selector? = nil) -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .center
        row.distribution = .equalSpacing

        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .label
        row.addArrangedSubview(label)

        if let actionTitle = actionTitle, let action = action {
            let btn = UIButton(type: .system)
            btn.setTitle(actionTitle, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 13)
            btn.addTarget(self, action: action, for: .touchUpInside)
            row.addArrangedSubview(btn)
        }
        return row
    }

    private func styleTextField(_ tf: UITextField, placeholder: String) {
        tf.placeholder = placeholder
        tf.font = .systemFont(ofSize: 14)
        tf.textColor = .label
        tf.backgroundColor = .tertiarySystemGroupedBackground
        tf.layer.cornerRadius = 8
        tf.layer.borderWidth = 0.5
        tf.layer.borderColor = UIColor.separator.cgColor
        tf.autocapitalizationType = .none
        tf.autocorrectionType = .no
        tf.clearButtonMode = .whileEditing
        tf.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1))
        tf.leftViewMode = .always
        tf.heightAnchor.constraint(equalToConstant: 40).isActive = true
    }

    private func styleTextView(_ tv: UITextView, height: CGFloat) {
        tv.font = .systemFont(ofSize: 14)
        tv.textColor = .label
        tv.backgroundColor = .tertiarySystemGroupedBackground
        tv.layer.cornerRadius = 8
        tv.layer.borderWidth = 0.5
        tv.layer.borderColor = UIColor.separator.cgColor
        tv.textContainerInset = UIEdgeInsets(top: 8, left: 6, bottom: 8, right: 6)
        tv.heightAnchor.constraint(equalToConstant: height).isActive = true
    }

    private func buildAPISectionCard() -> UIView {
        let card = makeCardContainer()

        card.addArrangedSubview(
            makeSectionHeader(
                title: "Base URL (OpenAI 兼容接口)",
                actionTitle: "恢复默认",
                action: #selector(handleResetBaseURL)
            )
        )
        styleTextField(baseURLField, placeholder: AppSettings.defaultBaseURL)
        baseURLField.keyboardType = .URL
        card.addArrangedSubview(baseURLField)

        card.addArrangedSubview(makeSectionHeader(title: "API Key"))
        let keyRow = UIStackView()
        keyRow.axis = .horizontal
        keyRow.spacing = 8
        keyRow.alignment = .center

        styleTextField(apiKeyField, placeholder: "输入 Gemini / OpenAI 兼容 API Key")
        apiKeyField.isSecureTextEntry = true
        apiKeyField.keyboardType = .asciiCapable
        keyRow.addArrangedSubview(apiKeyField)

        toggleKeyVisibilityButton.tintColor = .secondaryLabel
        toggleKeyVisibilityButton.widthAnchor.constraint(equalToConstant: 38).isActive = true
        toggleKeyVisibilityButton.heightAnchor.constraint(equalToConstant: 38).isActive = true
        toggleKeyVisibilityButton.addTarget(self, action: #selector(handleToggleKeyVisibility), for: .touchUpInside)
        updateEyeButtonIcon()
        keyRow.addArrangedSubview(toggleKeyVisibilityButton)

        card.addArrangedSubview(keyRow)

        let tipLabel = UILabel()
        tipLabel.text = "密钥仅保存在本机 UserDefaults 中，绝不会硬编码或上传至第三方。"
        tipLabel.font = .systemFont(ofSize: 12)
        tipLabel.textColor = .secondaryLabel
        tipLabel.numberOfLines = 0
        card.addArrangedSubview(tipLabel)

        return card
    }

    private func buildModelSectionCard() -> UIView {
        let card = makeCardContainer()

        card.addArrangedSubview(makeSectionHeader(title: "Model ID (可自由输入或点击快捷标签)"))
        styleTextField(modelIDField, placeholder: AppSettings.defaultModelID)
        modelIDField.keyboardType = .asciiCapable
        modelIDField.addTarget(self, action: #selector(handleModelFieldEditingChanged), for: .editingChanged)
        card.addArrangedSubview(modelIDField)

        // 快捷模型切换标签（双列胶囊网格，适配 iPhone X 375pt 宽度）
        let presets = AppSettings.presetModels
        modelTagButtons.removeAll()
        var index = 0
        while index < presets.count {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = 8
            row.distribution = .fillEqually

            let firstBtn = makeModelTagButton(modelName: presets[index])
            row.addArrangedSubview(firstBtn)
            modelTagButtons.append(firstBtn)

            if index + 1 < presets.count {
                let secondBtn = makeModelTagButton(modelName: presets[index + 1])
                row.addArrangedSubview(secondBtn)
                modelTagButtons.append(secondBtn)
            } else {
                let spacer = UIView()
                row.addArrangedSubview(spacer)
            }

            card.addArrangedSubview(row)
            index += 2
        }

        // Temperature 滑块 (0.0 ~ 2.0)
        let tempHeader = UIStackView()
        tempHeader.axis = .horizontal
        tempHeader.distribution = .equalSpacing
        let tempTitle = UILabel()
        tempTitle.text = "Temperature (采样温度)"
        tempTitle.font = .systemFont(ofSize: 14, weight: .semibold)
        tempHeader.addArrangedSubview(tempTitle)

        temperatureValueLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        temperatureValueLabel.textColor = .systemBlue
        tempHeader.addArrangedSubview(temperatureValueLabel)
        card.addArrangedSubview(tempHeader)

        temperatureSlider.minimumValue = 0.0
        temperatureSlider.maximumValue = 2.0
        temperatureSlider.addTarget(self, action: #selector(handleTemperatureChanged(_:)), for: .valueChanged)
        card.addArrangedSubview(temperatureSlider)

        return card
    }

    private func makeModelTagButton(modelName: String) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(modelName, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        btn.titleLabel?.lineBreakMode = .byTruncatingMiddle
        btn.layer.cornerRadius = 8
        btn.layer.borderWidth = 0.8
        btn.contentEdgeInsets = UIEdgeInsets(top: 7, left: 8, bottom: 7, right: 8)
        btn.addTarget(self, action: #selector(handlePresetModelTapped(_:)), for: .touchUpInside)
        return btn
    }

    private func buildPhotoTranslateSectionCard() -> UIView {
        let card = makeCardContainer()
        card.addArrangedSubview(
            makeSectionHeader(
                title: "拍照翻译默认提示词",
                actionTitle: "恢复默认",
                action: #selector(handleResetTranslatePrompt)
            )
        )
        styleTextView(photoTranslatePromptTextView, height: 104)
        card.addArrangedSubview(photoTranslatePromptTextView)

        let hint = UILabel()
        hint.text = "点击顶部相机「一键拍照翻译」，或选图后未填文字直接点发送时自动使用该提示词。"
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabel
        hint.numberOfLines = 0
        card.addArrangedSubview(hint)
        return card
    }

    private func buildSystemPromptSectionCard() -> UIView {
        let card = makeCardContainer()
        card.addArrangedSubview(makeSectionHeader(title: "System Prompt (全局系统提示词，可选)"))
        styleTextView(systemPromptTextView, height: 84)
        card.addArrangedSubview(systemPromptTextView)
        return card
    }

    private func loadCurrentSettings() {
        let s = AppSettings.shared
        baseURLField.text = s.baseURL
        apiKeyField.text = s.apiKey
        modelIDField.text = s.modelID
        temperatureSlider.value = s.temperature
        updateTemperatureLabel(s.temperature)
        photoTranslatePromptTextView.text = s.photoTranslatePrompt
        systemPromptTextView.text = s.systemPrompt
        refreshModelTagSelection()
        refreshStorageStatsLabel()
    }

    private func refreshStorageStatsLabel() {
        let stats = ChatStorage.shared.imageStorageStats()
        let mb = Double(stats.totalBytes) / (1024.0 * 1024.0)
        storageInfoLabel.text = String(
            format: "本地已缓存图片：%d 张（占用 %.2f MB，删除历史会话时自动清理）",
            stats.fileCount,
            mb
        )
    }

    private func updateEyeButtonIcon() {
        let symbolName = isAPIKeyVisible ? "eye.slash" : "eye"
        let icon = UIImage(systemName: symbolName)
        toggleKeyVisibilityButton.setImage(icon, for: .normal)
        if icon == nil {
            toggleKeyVisibilityButton.setTitle(isAPIKeyVisible ? "隐藏" : "显示", for: .normal)
        }
    }

    private func updateTemperatureLabel(_ value: Float) {
        let snapped = (value * 10.0).rounded() / 10.0
        temperatureValueLabel.text = String(format: "%.1f", snapped)
    }

    private func refreshModelTagSelection() {
        let current = (modelIDField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        for btn in modelTagButtons {
            let title = btn.title(for: .normal) ?? ""
            let isSelected = (title == current)
            if isSelected {
                btn.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.14)
                btn.setTitleColor(.systemBlue, for: .normal)
                btn.layer.borderColor = UIColor.systemBlue.cgColor
            } else {
                btn.backgroundColor = .tertiarySystemGroupedBackground
                btn.setTitleColor(.label, for: .normal)
                btn.layer.borderColor = UIColor.separator.cgColor
            }
        }
    }

    // MARK: - Keyboard Handling

    private func registerKeyboardNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardWillChangeFrame(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
    }

    @objc private func handleKeyboardWillChangeFrame(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let endFrame = (userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else {
            return
        }
        let frameInView = view.convert(endFrame, from: nil)
        let intersection = view.bounds.intersection(frameInView)
        let bottomInset = intersection.isNull ? 0 : max(0, view.bounds.maxY - intersection.minY)
        scrollView.contentInset.bottom = bottomInset
        scrollView.verticalScrollIndicatorInsets.bottom = bottomInset
    }

    // MARK: - Actions

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    @objc private func handleResetBaseURL() {
        baseURLField.text = AppSettings.defaultBaseURL
    }

    @objc private func handleResetTranslatePrompt() {
        photoTranslatePromptTextView.text = AppSettings.defaultPhotoTranslatePrompt
    }

    @objc private func handleToggleKeyVisibility() {
        isAPIKeyVisible.toggle()
        let existingText = apiKeyField.text
        apiKeyField.isSecureTextEntry = !isAPIKeyVisible
        apiKeyField.text = existingText
        updateEyeButtonIcon()
    }

    @objc private func handlePresetModelTapped(_ sender: UIButton) {
        guard let modelName = sender.title(for: .normal) else { return }
        modelIDField.text = modelName
        refreshModelTagSelection()
    }

    @objc private func handleModelFieldEditingChanged() {
        refreshModelTagSelection()
    }

    @objc private func handleTemperatureChanged(_ sender: UISlider) {
        let snapped = (sender.value * 10.0).rounded() / 10.0
        sender.value = snapped
        updateTemperatureLabel(snapped)
    }

    @objc private func handleCancel() {
        view.endEditing(true)
        dismiss(animated: true, completion: nil)
    }

    @objc private func handleSave() {
        view.endEditing(true)
        let settings = AppSettings.shared
        settings.baseURL = baseURLField.text ?? AppSettings.defaultBaseURL
        settings.apiKey = apiKeyField.text ?? ""
        settings.modelID = modelIDField.text ?? AppSettings.defaultModelID
        settings.temperature = (temperatureSlider.value * 10.0).rounded() / 10.0
        settings.photoTranslatePrompt = photoTranslatePromptTextView.text ?? AppSettings.defaultPhotoTranslatePrompt
        settings.systemPrompt = systemPromptTextView.text ?? ""

        onSettingsSaved?()
        dismiss(animated: true, completion: nil)
    }
}
