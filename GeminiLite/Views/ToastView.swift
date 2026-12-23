import UIKit

enum ToastView {

    static func show(message: String, in hostView: UIView, duration: TimeInterval = 1.8) {
        DispatchQueue.main.async {
            let container = UIView()
            container.backgroundColor = UIColor.black.withAlphaComponent(0.82)
            container.layer.cornerRadius = 18
            container.clipsToBounds = true
            container.alpha = 0
            container.translatesAutoresizingMaskIntoConstraints = false

            let label = UILabel()
            label.text = message
            label.textColor = .white
            label.font = .systemFont(ofSize: 14, weight: .medium)
            label.numberOfLines = 2
            label.textAlignment = .center
            label.translatesAutoresizingMaskIntoConstraints = false

            container.addSubview(label)
            hostView.addSubview(container)

            NSLayoutConstraint.activate([
                label.topAnchor.constraint(equalTo: container.topAnchor, constant: 9),
                label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -9),
                label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
                label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),

                container.centerXAnchor.constraint(equalTo: hostView.centerXAnchor),
                container.topAnchor.constraint(equalTo: hostView.safeAreaLayoutGuide.topAnchor, constant: 12),
                container.widthAnchor.constraint(lessThanOrEqualTo: hostView.widthAnchor, constant: -40)
            ])

            container.transform = CGAffineTransform(translationX: 0, y: -12)
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut], animations: {
                container.alpha = 1
                container.transform = .identity
            }) { _ in
                UIView.animate(withDuration: 0.22, delay: duration, options: [.curveEaseIn], animations: {
                    container.alpha = 0
                    container.transform = CGAffineTransform(translationX: 0, y: -8)
                }) { _ in
                    container.removeFromSuperview()
                }
            }
        }
    }
}
