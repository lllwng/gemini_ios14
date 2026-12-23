import UIKit

final class SessionListViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    var onSelectSession: ((String) -> Void)?
    var onCreateNewSession: (() -> Void)?
    var onDeleteSession: ((String) -> ChatSession)?

    private var sessions: [ChatSession]
    private var activeSessionID: String

    private lazy var tableView: UITableView = {
        let tv = UITableView(frame: .zero, style: .plain)
        tv.dataSource = self
        tv.delegate = self
        tv.rowHeight = 68
        tv.tableFooterView = UIView()
        tv.translatesAutoresizingMaskIntoConstraints = false
        return tv
    }()

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df
    }()

    init(sessions: [ChatSession], activeSessionID: String) {
        self.sessions = sessions
        self.activeSessionID = activeSessionID
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "历史会话"
        view.backgroundColor = .systemBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "关闭",
            style: .plain,
            target: self,
            action: #selector(handleClose)
        )

        let newIcon = UIImage(systemName: "square.and.pencil")
        if let icon = newIcon {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                image: icon,
                style: .plain,
                target: self,
                action: #selector(handleCreateNew)
            )
        } else {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "新建",
                style: .plain,
                target: self,
                action: #selector(handleCreateNew)
            )
        }

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    // MARK: - UITableViewDataSource

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return sessions.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let reuseID = "SessionCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: reuseID)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: reuseID)

        let session = sessions[indexPath.row]
        let isCurrent = (session.id == activeSessionID)

        let prefix = session.containsImages ? "📷 " : ""
        cell.textLabel?.text = prefix + session.title
        cell.textLabel?.font = .systemFont(ofSize: 16, weight: isCurrent ? .semibold : .regular)
        cell.textLabel?.textColor = isCurrent ? .systemBlue : .label

        let timeStr = Self.dateFormatter.string(from: session.updatedAt)
        cell.detailTextLabel?.text = "\(timeStr) · \(session.messages.count) 条 · \(session.previewText)"
        cell.detailTextLabel?.font = .systemFont(ofSize: 13)
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.lineBreakMode = .byTruncatingTail

        cell.accessoryType = isCurrent ? .checkmark : .none
        return cell
    }

    // MARK: - UITableViewDelegate

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let selected = sessions[indexPath.row]
        onSelectSession?(selected.id)
        dismiss(animated: true, completion: nil)
    }

    func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        let targetID = sessions[indexPath.row].id
        let deleteAction = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, completion in
            guard let self = self else {
                completion(false)
                return
            }
            if let currentAfterDelete = self.onDeleteSession?(targetID) {
                self.activeSessionID = currentAfterDelete.id
                self.sessions = ChatStorage.shared.loadSessions()
                if !self.sessions.contains(where: { $0.id == currentAfterDelete.id }) {
                    self.sessions.insert(currentAfterDelete, at: 0)
                }
                self.tableView.reloadData()
            }
            completion(true)
        }
        let config = UISwipeActionsConfiguration(actions: [deleteAction])
        config.performsFirstActionWithFullSwipe = true
        return config
    }

    // MARK: - Actions

    @objc private func handleClose() {
        dismiss(animated: true, completion: nil)
    }

    @objc private func handleCreateNew() {
        onCreateNewSession?()
        dismiss(animated: true, completion: nil)
    }
}
