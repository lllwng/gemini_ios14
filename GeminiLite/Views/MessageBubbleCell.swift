import UIKit

final class MessageBubbleCell: UITableViewCell {

    static let reuseIdentifier = "MessageBubbleCell"

    var onImageTapped: ((String) -> Void)?
    var onLongPressCopy: ((String) -> Void)?

    private let bubbleView: UIView = {
        let view = UIView()
        view.layer.cornerRadius = 16
        view.clipsToBounds = true
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let contentStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        stack.alignment = .fill
        stack.distribution = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private let imagesGridStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 6
        stack.alignment = .leading
        stack.distribution = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private let messageLabel: UILabel = {
        let label = UILabel()
        label.numberOfLines = 0
        label.font = .systemFont(ofSize: 16)
        label.lineBreakMode = .byWordWrapping
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private var leadingConstraint: NSLayoutConstraint!
    private var trailingConstraint: NSLayoutConstraint!

    private var currentMessageText: String = ""
    private var renderedImageFileNames: [String] = []

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        contentView.addSubview(bubbleView)
        bubbleView.addSubview(contentStack)
        contentStack.addArrangedSubview(imagesGridStack)
        contentStack.addArrangedSubview(messageLabel)

        leadingConstraint = bubbleView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14)
        trailingConstraint = bubbleView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14)

        let bottomConstraint = bubbleView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6)
        bottomConstraint.priority = UILayoutPriority(999)

        NSLayoutConstraint.activate([
            bubbleView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            bottomConstraint,
            bubbleView.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.82),

            contentStack.topAnchor.constraint(equalTo: bubbleView.topAnchor, constant: 10),
            contentStack.bottomAnchor.constraint(equalTo: bubbleView.bottomAnchor, constant: -10),
            contentStack.leadingAnchor.constraint(equalTo: bubbleView.leadingAnchor, constant: 13),
            contentStack.trailingAnchor.constraint(equalTo: bubbleView.trailingAnchor, constant: -13)
        ])

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.45
        bubbleView.addGestureRecognizer(longPress)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        currentMessageText = ""
        onImageTapped = nil
        onLongPressCopy = nil
    }

    func configure(with message: ChatMessage, isStreamingPlaceholder: Bool = false) {
        currentMessageText = message.text

        // 左右气泡约束切换（先失效再激活，避免任何约束冲突）
        if message.role == .user {
            leadingConstraint.isActive = false
            trailingConstraint.isActive = true

            bubbleView.backgroundColor = .systemBlue
            bubbleView.layer.maskedCorners = [
                .layerMinXMinYCorner,
                .layerMaxXMinYCorner,
                .layerMinXMaxYCorner
            ]
            bubbleView.layer.borderWidth = 0
            messageLabel.textColor = .white
        } else {
            trailingConstraint.isActive = false
            leadingConstraint.isActive = true

            bubbleView.layer.maskedCorners = [
                .layerMinXMinYCorner,
                .layerMaxXMinYCorner,
                .layerMaxXMaxYCorner
            ]

            if message.isError {
                bubbleView.backgroundColor = UIColor.systemRed.withAlphaComponent(0.12)
                bubbleView.layer.borderWidth = 0.8
                bubbleView.layer.borderColor = UIColor.systemRed.withAlphaComponent(0.35).cgColor
                messageLabel.textColor = .systemRed
            } else {
                bubbleView.backgroundColor = .secondarySystemBackground
                bubbleView.layer.borderWidth = 0
                messageLabel.textColor = .label
            }
        }

        // 缩略图区域渲染（仅在图片文件名列表变化时重建子视图，确保流式打字机刷新零闪烁）
        if renderedImageFileNames != message.imageFileNames {
            renderedImageFileNames = message.imageFileNames
            rebuildImageThumbnails(fileNames: message.imageFileNames)
        }
        imagesGridStack.isHidden = message.imageFileNames.isEmpty

        // 文本区域渲染
        if message.text.isEmpty && isStreamingPlaceholder {
            messageLabel.isHidden = false
            messageLabel.text = "正在思考..."
            messageLabel.textColor = .secondaryLabel
        } else if message.text.isEmpty && !message.imageFileNames.isEmpty {
            messageLabel.isHidden = true
            messageLabel.text = nil
        } else {
            messageLabel.isHidden = false
            messageLabel.text = message.text
        }
    }

    /// 流式输出期间仅更新文本，避免重建缩略图
    func updateStreamingText(_ text: String) {
        currentMessageText = text
        messageLabel.isHidden = false
        if text.isEmpty {
            messageLabel.text = "正在思考..."
            messageLabel.textColor = .secondaryLabel
        } else {
            messageLabel.text = text
            messageLabel.textColor = .label
        }
    }

    private func rebuildImageThumbnails(fileNames: [String]) {
        imagesGridStack.arrangedSubviews.forEach { subview in
            imagesGridStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        guard !fileNames.isEmpty else { return }

        if fileNames.count == 1 {
            let thumbView = makeThumbnailImageView(fileName: fileNames[0], sideLength: 188)
            imagesGridStack.addArrangedSubview(thumbView)
        } else {
            // 2~4 张图采用双列圆角网格
            let side: CGFloat = 110
            var index = 0
            while index < fileNames.count {
                let rowStack = UIStackView()
                rowStack.axis = .horizontal
                rowStack.spacing = 6
                rowStack.alignment = .center
                rowStack.distribution = .fill

                let firstView = makeThumbnailImageView(fileName: fileNames[index], sideLength: side)
                rowStack.addArrangedSubview(firstView)

                if index + 1 < fileNames.count {
                    let secondView = makeThumbnailImageView(fileName: fileNames[index + 1], sideLength: side)
                    rowStack.addArrangedSubview(secondView)
                }

                imagesGridStack.addArrangedSubview(rowStack)
                index += 2
            }
        }
    }

    private func makeThumbnailImageView(fileName: String, sideLength: CGFloat) -> UIView {
        let container = ThumbnailTapView(fileName: fileName)
        container.backgroundColor = .tertiarySystemBackground
        container.layer.cornerRadius = 10
        container.clipsToBounds = true
        container.translatesAutoresizingMaskIntoConstraints = false

        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.image = ChatStorage.shared.loadThumbnail(fileName: fileName, maxPixelSize: sideLength * 2.5)

        container.addSubview(imageView)

        let widthConstraint = container.widthAnchor.constraint(equalToConstant: sideLength)
        let heightConstraint = container.heightAnchor.constraint(equalToConstant: sideLength)
        heightConstraint.priority = UILayoutPriority(999)

        NSLayoutConstraint.activate([
            widthConstraint,
            heightConstraint,
            imageView.topAnchor.constraint(equalTo: container.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleThumbnailTap(_:)))
        container.addGestureRecognizer(tap)
        return container
    }

    @objc private func handleThumbnailTap(_ recognizer: UITapGestureRecognizer) {
        guard let tapView = recognizer.view as? ThumbnailTapView else { return }
        onImageTapped?(tapView.fileName)
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        let text = currentMessageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        UIPasteboard.general.string = currentMessageText
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()

        UIView.animate(withDuration: 0.12, animations: {
            self.bubbleView.transform = CGAffineTransform(scaleX: 0.97, y: 0.97)
            self.bubbleView.alpha = 0.85
        }) { _ in
            UIView.animate(withDuration: 0.15) {
                self.bubbleView.transform = .identity
                self.bubbleView.alpha = 1.0
            }
        }

        onLongPressCopy?(currentMessageText)
    }
}

private final class ThumbnailTapView: UIView {
    let fileName: String

    init(fileName: String) {
        self.fileName = fileName
        super.init(frame: .zero)
        isUserInteractionEnabled = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
