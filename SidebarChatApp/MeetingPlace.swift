import UIKit

func makeMeetingPlace() -> UIViewController {
    let destination = UIViewController()
    destination.title = "待ち合わせ場所"
    destination.view.backgroundColor = conversationPaneBackground
    let location = UILabel()
    location.text = "14時に駅の改札前"
    location.font = .preferredFont(forTextStyle: .body)
    location.adjustsFontForContentSizeCategory = true
    location.numberOfLines = 0
    location.translatesAutoresizingMaskIntoConstraints = false
    destination.view.addSubview(location)
    let content = destination.view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
        location.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
        location.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
        location.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20)
    ])
    return destination
}

#Preview("待ち合わせ場所") {
    UINavigationController(rootViewController: makeMeetingPlace())
}
