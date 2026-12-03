import UIKit

final class ChatInputPane: UIViewController {
    private let content: UIViewController
    private let composer: ChatComposerView?
    private let edgeScrollIndicator = ChatEdgeScrollIndicator()
    private var observesScroll = false

    init(content: UIViewController, inputBar: ChatComposerView? = nil) {
        self.content = content
        composer = inputBar
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = conversationPaneBackground
        view.clipsToBounds = true
        addChild(content)
        content.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content.view)
        NSLayoutConstraint.activate([
            content.view.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            content.view.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
        ])
        content.view.topAnchor.constraint(equalTo: view.topAnchor).isActive = true
        if let composer {
            installChatInputBar(
                composer,
                in: view,
                below: content.view,
                horizontalInset: ChatMessagesViewController.horizontalInset
            )
        } else {
            content.view.bottomAnchor.constraint(equalTo: view.bottomAnchor).isActive = true
            let scrollView = (content as? ChatListViewController)?.collectionView ?? content.view as? UIScrollView
            setContentScrollView(scrollView, for: .top)
            setContentScrollView(scrollView, for: .bottom)
        }
        let onScroll: () -> Void = { [weak self] in self?.updateScrollIndicator(show: true) }
        (content as? ChatListViewController)?.onScroll = onScroll
        (content as? ChatMessagesViewController)?.onScroll = onScroll
        content.didMove(toParent: self)
        (content as? ChatListViewController)?.installSelectionControls(in: self)
    }

    override func contentScrollView(for edge: NSDirectionalRectEdge) -> UIScrollView? {
        if edge == .top, content is ChatMessagesViewController {
            return nil
        }
        return super.contentScrollView(for: edge)
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        observesScroll = true
        updateScrollIndicator()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        observesScroll = false
        edgeScrollIndicator.detach()
    }

    private func updateScrollIndicator(show: Bool = false) {
        guard observesScroll else { return }
        let scrollView = (content as? ChatListViewController)?.collectionView
            ?? (content as? ChatMessagesViewController)?.collectionView
        if let scrollView {
            edgeScrollIndicator.update(scrollView, show: show)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateScrollIndicator()
    }

}
