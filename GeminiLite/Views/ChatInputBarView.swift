import UIKit

final class ChatInputBarView: UIView, UITextViewDelegate {

    static let maxImagesCount = 4

    var onAddAttachmentTapped: ((UIView) -> Void)?
    var onSendTapped: ((String, [ProcessedImage]) -> Void)?
    var onStopTapped: (() -> Void)?

    private(set) var pendingImages: [ProcessedImage] = []
    private(set) var isStreaming: Bool = false

    private let topSeparator: UIView = {
        let view = UIView()
        view.backgroundColor = .separator
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let mainVerticalStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 6
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private let previewScrollView: UIScrollView = {
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.isHidden = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        return scroll
    }()

    private let previewStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 10
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private let inputRowView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private lazy var attachButton: UIButton = {
        let button = UIButton(type: .system)
        let config = UIImage.SymbolConfiguration(pointSize: 24, weight: .regular)
        let icon = UIImage(systemName: "plus.circle.fill", withConfiguration: config)
        button.setImage(icon, for: .normal)
        if icon == nil {
            button.setTitle("+", for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 24, weight: .bold)
        }
        button.tintColor = .systemBlue
        button.addTarget(self, action: #selector(handleAttachTapped), for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }()

    private let textContainerView: UIView = {
        let view = UIView()
        view.backgroundColor = .secondarySystemBackground
        view.layer.cornerRadius = 18
        view.layer.borderWidth = 0.5
        view.layer.borderColor = UIColor.separator.cgColor
        view.clipsToBounds = true
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    lazy var textView: UITextView = {
        let tv = UITextView()
        tv.font = .systemFont(ofSize: 16)
        tv.textColor = .label
        tv.backgroundColor = .clear
        tv.isScrollEnabled = false
        tv.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        tv.returnKeyType = .default
        tv.delegate = self
        tv.translatesAutoresizingMaskIntoConstraints = false
        return tv
    }()

    private let placeholderLabel: UILabel = {
        let label = UILabel()
        label.text = "输入消息，或附图识别/翻译..."
        label.font = .systemFont(ofSize: 15)
        label.textColor = .placeholderText
        label.isUserInteractionEnabled = false
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var actionButton: UIButton = {
        let button = UIButton(type: .system)
        button.addTarget(self, action: #selector(handleActionTapped), for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }()

    private var textViewHeightConstraint: NSLayoutConstraint!
    private let minTextViewHeight: CGFloat = 36
    private let maxTextViewHeight: CGFloat = 116

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
        updateActionButtonState()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        textContainerView.layer.borderColor = UIColor.separator.cgColor
    }

    private func setupUI() {
        backgroundColor = .systemBackground

        addSubview(topSeparator)
        addSubview(mainVerticalStack)

        previewScrollView.addSubview(previewStack)
        mainVerticalStack.addArrangedSubview(previewScrollView)
        mainVerticalStack.addArrangedSubview(inputRowView)

        inputRowView.addSubview(attachButton)
        inputRowView.addSubview(textContainerView)
        inputRowView.addSubview(actionButton)

        textContainerView.addSubview(textView)
        textContainerView.addSubview(placeholderLabel)

        textViewHeightConstraint = textView.heightAnchor.constraint(equalToConstant: minTextViewHeight)

        NSLayoutConstraint.activate([
            topSeparator.topAnchor.constraint(equalTo: topAnchor),
            topSeparator.leadingAnchor.constraint(equalTo: leadingAnchor),
            topSeparator.trailingAnchor.constraint(equalTo: trailingAnchor),
            topSeparator.heightAnchor.constraint(equalToConstant: 0.5),

            mainVerticalStack.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            mainVerticalStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            mainVerticalStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            mainVerticalStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            previewScrollView.heightAnchor.constraint(equalToConstant: 74),
            previewStack.topAnchor.constraint(equalTo: previewScrollView.topAnchor, constant: 4),
            previewStack.bottomAnchor.constraint(equalTo: previewScrollView.bottomAnchor, constant: -4),
            previewStack.leadingAnchor.constraint(equalTo: previewScrollView.leadingAnchor, constant: 2),
            previewStack.trailingAnchor.constraint(equalTo: previewScrollView.trailingAnchor, constant: -2),
            previewStack.heightAnchor.constraint(equalToConstant: 66),

            attachButton.leadingAnchor.constraint(equalTo: inputRowView.leadingAnchor),
            attachButton.bottomAnchor.constraint(equalTo: inputRowView.bottomAnchor, constant: -1),
            attachButton.widthAnchor.constraint(equalToConstant: 36),
            attachButton.heightAnchor.constraint(equalToConstant: 36),

            actionButton.trailingAnchor.constraint(equalTo: inputRowView.trailingAnchor),
            actionButton.bottomAnchor.constraint(equalTo: inputRowView.bottomAnchor, constant: -1),
            actionButton.widthAnchor.constraint(equalToConstant: 36),
            actionButton.heightAnchor.constraint(equalToConstant: 36),

            textContainerView.topAnchor.constraint(equalTo: inputRowView.topAnchor),
            textContainerView.bottomAnchor.constraint(equalTo: inputRowView.bottomAnchor),
            textContainerView.leadingAnchor.constraint(equalTo: attachButton.trailingAnchor, constant: 8),
            textContainerView.trailingAnchor.constraint(equalTo: actionButton.leadingAnchor, constant: -8),

            textView.topAnchor.constraint(equalTo: textContainerView.topAnchor),
            textView.bottomAnchor.constraint(equalTo: textContainerView.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: textContainerView.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: textContainerView.trailingAnchor),
            textViewHeightConstraint,

            placeholderLabel.leadingAnchor.constraint(equalTo: textContainerView.leadingAnchor, constant: 13),
            placeholderLabel.trailingAnchor.constraint(equalTo: textContainerView.trailingAnchor, constant: -13),
            placeholderLabel.centerYAnchor.constraint(equalTo: textContainerView.centerYAnchor)
        ])
    }

    // MARK: - Public API

    var remainingImageSlots: Int {
        return max(0, Self.maxImagesCount - pendingImages.count)
    }

    func appendPendingImages(_ images: [ProcessedImage]) {
        guard !images.isEmpty else { return }
        let slots = remainingImageSlots
        guard slots > 0 else { return }
        let accepted = Array(images.prefix(slots))
        pendingImages.append(contentsOf: accepted)
        refreshPendingImagesStrip()
        updatePlaceholderAndSendState()
    }

    func setStreaming(_ streaming: Bool) {
        isStreaming = streaming
        attachButton.isEnabled = !streaming
        updateActionButtonState()
    }

    func clearInputs() {
        textView.text = ""
        pendingImages.removeAll()
        refreshPendingImagesStrip()
        recalculateTextViewHeight()
        updatePlaceholderAndSendState()
    }

    // MARK: - UITextViewDelegate

    func textViewDidChange(_ textView: UITextView) {
        recalculateTextViewHeight()
        updatePlaceholderAndSendState()
    }

    private func recalculateTextViewHeight() {
        let fittingWidth = textView.bounds.width > 0 ? textView.bounds.width : (UIScreen.main.bounds.width - 116)
        let targetSize = textView.sizeThatFits(CGSize(width: fittingWidth, height: .greatestFiniteMagnitude))
        let clampedHeight = min(max(targetSize.height, minTextViewHeight), maxTextViewHeight)
        textView.isScrollEnabled = targetSize.height > maxTextViewHeight
        if abs(textViewHeightConstraint.constant - clampedHeight) > 0.5 {
            textViewHeightConstraint.constant = clampedHeight
            UIView.animate(withDuration: 0.12) {
                self.superview?.layoutIfNeeded()
            }
        }
    }

    private func updatePlaceholderAndSendState() {
        placeholderLabel.isHidden = !textView.text.isEmpty
        if pendingImages.isEmpty {
            placeholderLabel.text = "输入消息，或附图识别/翻译..."
        } else {
            placeholderLabel.text = "输入问题，或留空直接按拍照翻译发送..."
        }
        updateActionButtonState()
    }

    private func updateActionButtonState() {
        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 26, weight: .medium)
        if isStreaming {
            let stopIcon = UIImage(systemName: "stop.circle.fill", withConfiguration: symbolConfig)
            actionButton.setImage(stopIcon, for: .normal)
            if stopIcon == nil {
                actionButton.setTitle("停止", for: .normal)
            }
            actionButton.tintColor = .systemRed
            actionButton.isEnabled = true
        } else {
            let sendIcon = UIImage(systemName: "arrow.up.circle.fill", withConfiguration: symbolConfig)
            actionButton.setImage(sendIcon, for: .normal)
            if sendIcon == nil {
                actionButton.setTitle("发送", for: .normal)
            }
            let hasText = !textView.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let canSend = hasText || !pendingImages.isEmpty
            actionButton.isEnabled = canSend
            actionButton.tintColor = canSend ? .systemBlue : .systemGray3
        }
    }

    private func refreshPendingImagesStrip() {
        previewStack.arrangedSubviews.forEach { view in
            previewStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        previewScrollView.isHidden = pendingImages.isEmpty
        guard !pendingImages.isEmpty else { return }

        for (index, item) in pendingImages.enumerated() {
            let itemContainer = UIView()
            itemContainer.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                itemContainer.widthAnchor.constraint(equalToConstant: 64),
                itemContainer.heightAnchor.constraint(equalToConstant: 64)
            ])

            let imageView = UIImageView(image: item.image)
            imageView.contentMode = .scaleAspectFill
            imageView.layer.cornerRadius = 10
            imageView.clipsToBounds = true
            imageView.layer.borderWidth = 0.5
            imageView.layer.borderColor = UIColor.separator.cgColor
            imageView.translatesAutoresizingMaskIntoConstraints = false
            itemContainer.addSubview(imageView)

            let removeBtn = UIButton(type: .custom)
            removeBtn.tag = index
            removeBtn.backgroundColor = UIColor.black.withAlphaComponent(0.68)
            removeBtn.layer.cornerRadius = 10
            let xConfig = UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)
            let xIcon = UIImage(systemName: "xmark", withConfiguration: xConfig)
            removeBtn.setImage(xIcon, for: .normal)
            removeBtn.tintColor = .white
            if xIcon == nil {
                removeBtn.setTitle("×", for: .normal)
                removeBtn.setTitleColor(.white, for: .normal)
            }
            removeBtn.addTarget(self, action: #selector(handleRemovePendingImage(_:)), for: .touchUpInside)
            removeBtn.translatesAutoresizingMaskIntoConstraints = false
            itemContainer.addSubview(removeBtn)

            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: itemContainer.leadingAnchor),
                imageView.bottomAnchor.constraint(equalTo: itemContainer.bottomAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 58),
                imageView.heightAnchor.constraint(equalToConstant: 58),

                removeBtn.topAnchor.constraint(equalTo: itemContainer.topAnchor),
                removeBtn.trailingAnchor.constraint(equalTo: itemContainer.trailingAnchor),
                removeBtn.widthAnchor.constraint(equalToConstant: 20),
                removeBtn.heightAnchor.constraint(equalToConstant: 20)
            ])

            previewStack.addArrangedSubview(itemContainer)
        }

        let countLabel = UILabel()
        countLabel.text = "\(pendingImages.count)/\(Self.maxImagesCount)"
        countLabel.font = .systemFont(ofSize: 12, weight: .medium)
        countLabel.textColor = .secondaryLabel
        previewStack.addArrangedSubview(countLabel)
    }

    // MARK: - Actions

    @objc private func handleAttachTapped() {
        onAddAttachmentTapped?(attachButton)
    }

    @objc private func handleRemovePendingImage(_ sender: UIButton) {
        let index = sender.tag
        guard index >= 0 && index < pendingImages.count else { return }
        pendingImages.remove(at: index)
        refreshPendingImagesStrip()
        updatePlaceholderAndSendState()
    }

    @objc private func handleActionTapped() {
        if isStreaming {
            onStopTapped?()
            return
        }
        let text = textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pendingImages.isEmpty else { return }
        let imagesToSend = pendingImages
        onSendTapped?(text, imagesToSend)
    }
}
