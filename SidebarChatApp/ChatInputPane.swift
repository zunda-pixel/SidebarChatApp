import UIKit

final class ChatInputPane: UIViewController {
    enum Placement {
        case top
        case bottom
    }

    private let content: UIViewController
    private let inputBar: UIView
    private let placement: Placement
    private let edgeScrollIndicator = ChatEdgeScrollIndicator()
    private var observesScroll = false

    init(content: UIViewController, inputBar: UIView, placement: Placement = .bottom) {
        self.content = content
        self.inputBar = inputBar
        self.placement = placement
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = conversationPaneBackground
        addChild(content)
        content.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content.view)
        NSLayoutConstraint.activate([
            content.view.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            content.view.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
        ])
        switch placement {
        case .top:
            view.keyboardLayoutGuide.usesBottomSafeArea = false
            setContentScrollView(content.view as? UIScrollView, for: .bottom)
            addChatInputBar(inputBar, to: view)
            NSLayoutConstraint.activate([
                inputBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
                content.view.topAnchor.constraint(equalTo: view.topAnchor),
                content.view.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
            ])
        case .bottom:
            content.view.topAnchor.constraint(equalTo: view.topAnchor).isActive = true
            installChatInputBar(
                inputBar,
                in: view,
                below: content.view,
                horizontalInset: ChatMessagesViewController.horizontalInset
            )
        }
        let onScroll: () -> Void = { [weak self] in self?.updateScrollIndicator(show: true) }
        (content as? ChatListViewController)?.onScroll = onScroll
        (content as? ChatMessagesViewController)?.onScroll = onScroll
        content.didMove(toParent: self)
        (content as? ChatListViewController)?.installSelectionControls(in: self)
        if placement == .top {
            setContentScrollView(content.view as? UIScrollView, for: .top)
        }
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
        guard placement == .top else { return }
        let topInset = inputBar.isHidden ? 0 : inputBar.frame.maxY + 8 - view.safeAreaLayoutGuide.layoutFrame.minY
        if content.additionalSafeAreaInsets.top != topInset {
            content.additionalSafeAreaInsets.top = topInset
        }
    }

}
