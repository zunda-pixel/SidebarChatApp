import UIKit

final class MeetingPlaceViewController: UIViewController {
    init() {
        super.init(nibName: nil, bundle: nil)
        title = "Meeting Place"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = conversationPaneBackground
        let location = UILabel()
        location.text = "2 p.m. at the station entrance"
        location.font = .preferredFont(forTextStyle: .body)
        location.adjustsFontForContentSizeCategory = true
        location.numberOfLines = 0
        location.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(location)
        let content = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            location.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            location.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            location.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20)
        ])
    }
}

#Preview("Meeting Place") {
    UINavigationController(rootViewController: MeetingPlaceViewController())
}
