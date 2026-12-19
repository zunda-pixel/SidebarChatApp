#if DEBUG
import UIKit

/// A fixed backdrop for measuring the production composer, without scroll/AX occlusion.
final class ComposerMaterialFixture: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let backdrop = UIView()
        backdrop.backgroundColor = .systemBlue
        backdrop.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(backdrop)
        let composer = ChatComposerView()
        composer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(composer)
        NSLayoutConstraint.activate([
            composer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            composer.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor,
                constant: -20
            ),
            composer.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -26.5),
            composer.heightAnchor.constraint(equalToConstant: 44),
            backdrop.leadingAnchor.constraint(equalTo: composer.centerXAnchor),
            backdrop.trailingAnchor.constraint(equalTo: composer.trailingAnchor),
            backdrop.topAnchor.constraint(equalTo: composer.topAnchor, constant: -40),
            backdrop.bottomAnchor.constraint(equalTo: composer.bottomAnchor, constant: 40)
        ])
        // Text-sized white strokes make insufficient backdrop blur observable.
        for index in 0..<8 {
            let stroke = UIView()
            stroke.backgroundColor = .white
            stroke.translatesAutoresizingMaskIntoConstraints = false
            backdrop.addSubview(stroke)
            NSLayoutConstraint.activate([
                stroke.leadingAnchor.constraint(
                    equalTo: backdrop.leadingAnchor,
                    constant: CGFloat(index * 16)
                ),
                stroke.widthAnchor.constraint(equalToConstant: 4),
                stroke.topAnchor.constraint(equalTo: backdrop.topAnchor),
                stroke.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor)
            ])
        }
    }
}
#endif
