import UIKit

final class ModelPickerViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {

    var onSelectModel: ((String) -> Void)?
    var onModelsFetched: (([FetchedModelInfo]) -> Void)?

    private let baseURL: String
    private let apiKey: String
    private var selectedModelID: String
    private let autoRefreshOnOpen: Bool

    private var allModels: [FetchedModelInfo] = []
    private var filteredModels: [FetchedModelInfo] = []
    private var isFetching: Bool = false
    private var lastErrorMessage: String?

    private lazy var searchBar: UISearchBar = {
        let sb = UISearchBar()
        sb.placeholder = "搜索模型 ID 或名称..."
        sb.searchBarStyle = .minimal
        sb.autocapitalizationType = .none
        sb.autocorrectionType = .no
        sb.delegate = self
        sb.translatesAutoresizingMaskIntoConstraints = false
        return sb
    }()

    private lazy var filterSegment: UISegmentedControl = {
        let seg = UISegmentedControl(items: ["推荐对话/识图模型", "全部接口模型"])
        seg.selectedSegmentIndex = 0
        seg.addTarget(self, action: #selector(handleFilterSegmentChanged), for: .valueChanged)
        seg.translatesAutoresizingMaskIntoConstraints = false
        return seg
    }()

    private lazy var tableView: UITableView = {
        let tv = UITableView(frame: .zero, style: .plain)
        tv.dataSource = self
        tv.delegate = self
        tv.rowHeight = 58
        tv.keyboardDismissMode = .onDrag
        tv.tableFooterView = UIView()
        tv.translatesAutoresizingMaskIntoConstraints = false
        return tv
    }()

    private let statusContainerView: UIView = {
        let view = UIView()
        return view
    }()

    private let statusSpinner: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.hidesWhenStopped = true
        indicator.translatesAutoresizingMaskIntoConstraints = false
        return indicator
    }()

    private let statusLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 14)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var retryButton: UIButton = {
        let btn = UIButton(type: .system)
        btn.setTitle("重新抓取模型", for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        btn.setTitleColor(.white, for: .normal)
        btn.backgroundColor = .systemBlue
        btn.layer.cornerRadius = 16
        btn.contentEdgeInsets = UIEdgeInsets(top: 8, left: 18, bottom: 8, right: 18)
        btn.addTarget(self, action: #selector(handleRefreshTapped), for: .touchUpInside)
        btn.isHidden = true
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }()

    init(
        baseURL: String = AppSettings.shared.baseURL,
        apiKey: String = AppSettings.shared.apiKey,
        selectedModelID: String = AppSettings.shared.modelID,
        initialModels: [FetchedModelInfo] = AppSettings.shared.cachedModels,
        autoRefreshOnOpen: Bool = true
    ) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.selectedModelID = selectedModelID
        self.allModels = initialModels
        self.autoRefreshOnOpen = autoRefreshOnOpen
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        updateNavigationTitle()

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "关闭",
            style: .plain,
            target: self,
            action: #selector(handleClose)
        )
        configureRefreshBarButton(loading: false)

        setupLayout()
        applySearchAndFilter()

        if allModels.isEmpty || autoRefreshOnOpen {
            fetchModelsFromServer()
        }
    }

    private func setupLayout() {
        view.addSubview(searchBar)
        view.addSubview(filterSegment)
        view.addSubview(tableView)

        let statusStack = UIStackView(arrangedSubviews: [statusSpinner, statusLabel, retryButton])
        statusStack.axis = .vertical
        statusStack.spacing = 12
        statusStack.alignment = .center
        statusStack.translatesAutoresizingMaskIntoConstraints = false
        statusContainerView.addSubview(statusStack)

        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 2),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),

            filterSegment.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 4),
            filterSegment.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            filterSegment.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            tableView.topAnchor.constraint(equalTo: filterSegment.bottomAnchor, constant: 8),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            statusStack.centerXAnchor.constraint(equalTo: statusContainerView.centerXAnchor),
            statusStack.centerYAnchor.constraint(equalTo: statusContainerView.centerYAnchor, constant: -20),
            statusStack.widthAnchor.constraint(lessThanOrEqualTo: statusContainerView.widthAnchor, constant: -48)
        ])
    }

    private func configureRefreshBarButton(loading: Bool) {
        if loading {
            let navSpinner = UIActivityIndicatorView(style: .medium)
            navSpinner.startAnimating()
            navigationItem.rightBarButtonItem = UIBarButtonItem(customView: navSpinner)
        } else if let icon = UIImage(systemName: "arrow.clockwise") {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                image: icon,
                style: .plain,
                target: self,
                action: #selector(handleRefreshTapped)
            )
        } else {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "刷新",
                style: .plain,
                target: self,
                action: #selector(handleRefreshTapped)
            )
        }
    }

    private func updateNavigationTitle() {
        if filteredModels.isEmpty {
            title = "实时模型列表"
        } else {
            title = "选择模型 (\(filteredModels.count))"
        }
    }

    private func fetchModelsFromServer() {
        guard !isFetching else { return }
        isFetching = true
        lastErrorMessage = nil
        configureRefreshBarButton(loading: true)
        updateEmptyBackgroundState()

        ModelService.shared.fetchAvailableModels(baseURL: baseURL, apiKey: apiKey) { [weak self] result in
            guard let self = self else { return }
            self.isFetching = false
            self.configureRefreshBarButton(loading: false)

            switch result {
            case .success(let models):
                self.allModels = models
                self.onModelsFetched?(models)
                self.applySearchAndFilter()
            case .failure(let error):
                self.lastErrorMessage = error.localizedDescription
                if self.allModels.isEmpty {
                    self.applySearchAndFilter()
                } else {
                    ToastView.show(message: "刷新失败：\(error.localizedDescription)", in: self.view)
                }
            }
        }
    }

    private func applySearchAndFilter() {
        let onlyRecommended = (filterSegment.selectedSegmentIndex == 0)
        let keyword = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var list = allModels
        if onlyRecommended {
            let recommendedOnly = list.filter { $0.isRecommendedChatModel }
            if !recommendedOnly.isEmpty {
                list = recommendedOnly
            }
        }

        if !keyword.isEmpty {
            list = list.filter {
                $0.id.lowercased().contains(keyword) || $0.displayName.lowercased().contains(keyword)
            }
        }

        filteredModels = list
        updateNavigationTitle()
        updateEmptyBackgroundState()
        tableView.reloadData()
    }

    private func updateEmptyBackgroundState() {
        guard filteredModels.isEmpty else {
            tableView.backgroundView = nil
            return
        }

        tableView.backgroundView = statusContainerView
        if isFetching {
            statusSpinner.startAnimating()
            statusLabel.text = "正在从 API 接口实时抓取可用模型列表..."
            retryButton.isHidden = true
        } else if let errorMsg = lastErrorMessage {
            statusSpinner.stopAnimating()
            statusLabel.text = errorMsg
            retryButton.isHidden = false
        } else {
            statusSpinner.stopAnimating()
            statusLabel.text = allModels.isEmpty ? "尚未获取到模型，请点击重新抓取" : "没有匹配当前搜索词的模型"
            retryButton.isHidden = !allModels.isEmpty
        }
    }

    // MARK: - UISearchBarDelegate

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        applySearchAndFilter()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }

    // MARK: - UITableViewDataSource & UITableViewDelegate

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return filteredModels.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let reuseID = "ModelCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: reuseID)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: reuseID)

        let info = filteredModels[indexPath.row]
        let isSelected = (info.id == selectedModelID)

        cell.textLabel?.text = info.id
        cell.textLabel?.font = .systemFont(ofSize: 15, weight: isSelected ? .semibold : .medium)
        cell.textLabel?.textColor = isSelected ? .systemBlue : .label

        if info.displayName.isEmpty || info.displayName == info.id {
            cell.detailTextLabel?.text = info.isRecommendedChatModel ? "支持生成与对话" : "接口原始模型"
        } else {
            cell.detailTextLabel?.text = info.displayName
        }
        cell.detailTextLabel?.font = .systemFont(ofSize: 12)
        cell.detailTextLabel?.textColor = .secondaryLabel

        cell.accessoryType = isSelected ? .checkmark : .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let chosen = filteredModels[indexPath.row]
        selectedModelID = chosen.id
        onSelectModel?(chosen.id)
        dismiss(animated: true, completion: nil)
    }

    // MARK: - Actions

    @objc private func handleFilterSegmentChanged() {
        applySearchAndFilter()
    }

    @objc private func handleRefreshTapped() {
        fetchModelsFromServer()
    }

    @objc private func handleClose() {
        dismiss(animated: true, completion: nil)
    }
}
