import UIKit
import WebKit

private let kDefaultAddress = "http://192.168.124.9:8787/board"
private let kAddressKey = "phonehub_board_url"
private let kTapArea: CGFloat = 64
private let kTapWindow: TimeInterval = 2.6

class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // 屏幕常亮，看板不会自动熄灭
        UIApplication.shared.isIdleTimerDisabled = true

        let win = UIWindow(frame: UIScreen.main.bounds)
        win.rootViewController = BoardViewController()
        win.makeKeyAndVisible()
        window = win

        // 尽量让打开时直接横屏（iOS 15 有效；失败也不影响横屏限制）
        DispatchQueue.main.async {
            UIDevice.current.setValue(NSNumber(value: UIInterfaceOrientation.landscapeRight.rawValue),
                                      forKey: "orientation")
            UIViewController.attemptRotationToDeviceOrientation()
        }
        return true
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        (window?.rootViewController as? BoardViewController)?.pauseAutoRetry()
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        (window?.rootViewController as? BoardViewController)?.resumeAutoRetry()
    }

    // 第二层横屏限制
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return .landscape
    }
}

final class BoardViewController: UIViewController, WKNavigationDelegate, UITextFieldDelegate, UIGestureRecognizerDelegate {
    private var webView: WKWebView!
    private var loadingView: UIView!
    private var offlineView: UIView!
    private var offlineMessage: UILabel!
    private var addressField: UITextField!
    private var cardCenterY: NSLayoutConstraint?
    private var retryTimer: Timer?

    private var isPageLoaded = false
    private var isShowingOffline = false
    private var isEditingAddress = false
    private var cornerTaps = 0
    private var lastCornerTapAt: TimeInterval = 0

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    // 第三层横屏限制
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .landscapeRight }
    override var shouldAutorotate: Bool { true }

    deinit {
        retryTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 11 / 255, green: 16 / 255, blue: 38 / 255, alpha: 1)

        let config = WKWebViewConfiguration()
        config.preferences.javaScriptEnabled = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = []

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.isOpaque = true
        wv.backgroundColor = UIColor(red: 11 / 255, green: 16 / 255, blue: 38 / 255, alpha: 1)
        // 不允许滚动、回弹；本 VC 没有导航栏，也就没有手势返回
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.scrollView.alwaysBounceVertical = false
        wv.scrollView.alwaysBounceHorizontal = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.showsVerticalScrollIndicator = false
        wv.scrollView.showsHorizontalScrollIndicator = false
        wv.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(wv)
        webView = wv
        NSLayoutConstraint.activate([
            wv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            wv.topAnchor.constraint(equalTo: view.topAnchor),
            wv.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        loadingView = buildLoadingView()
        view.addSubview(loadingView)
        NSLayoutConstraint.activate([
            loadingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            loadingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            loadingView.topAnchor.constraint(equalTo: view.topAnchor),
            loadingView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        offlineView = buildOfflineView()
        offlineView.isHidden = true
        view.addSubview(offlineView)
        NSLayoutConstraint.activate([
            offlineView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            offlineView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            offlineView.topAnchor.constraint(equalTo: view.topAnchor),
            offlineView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        // 左上角连点 5 下改地址（不拦截网页点击）
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleCornerTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        view.addGestureRecognizer(tap)

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(keyboardWillChange(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(keyboardWillHide(_:)),
                                               name: UIResponder.keyboardWillHideNotification,
                                               object: nil)

        setNeedsStatusBarAppearanceUpdate()
        loadAddress()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
    }

    private func buildLoadingView() -> UIView {
        let v = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.backgroundColor = UIColor(red: 11 / 255, green: 16 / 255, blue: 38 / 255, alpha: 1)
        let label = UILabel()
        label.text = "正在连接电脑看板…"
        label.textColor = UIColor(red: 184 / 255, green: 192 / 255, blue: 221 / 255, alpha: 1)
        label.font = UIFont.systemFont(ofSize: 16)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: v.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: v.centerYAnchor)
        ])
        return v
    }

    private func makeButton(title: String, isPrimary: Bool) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.titleLabel?.font = UIFont.boldSystemFont(ofSize: 15)
        b.backgroundColor = isPrimary
            ? UIColor(red: 79 / 255, green: 124 / 255, blue: 255 / 255, alpha: 1)
            : UIColor(red: 38 / 255, green: 47 / 255, blue: 82 / 255, alpha: 1)
        b.layer.cornerRadius = 11
        return b
    }

    private func buildOfflineView() -> UIView {
        let bg = UIView()
        bg.translatesAutoresizingMaskIntoConstraints = false
        bg.backgroundColor = UIColor(red: 11 / 255, green: 16 / 255, blue: 38 / 255, alpha: 0.97)

        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = UIColor(red: 20 / 255, green: 27 / 255, blue: 56 / 255, alpha: 1)
        card.layer.cornerRadius = 18
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        bg.addSubview(card)

        let title = UILabel()
        title.text = "电脑看板"
        title.textColor = .white
        title.font = UIFont.boldSystemFont(ofSize: 22)
        title.textAlignment = .center

        offlineMessage = UILabel()
        offlineMessage.text = "连不上电脑上的 PhoneHub。\n请确认电脑开着、PhoneHub 在运行，手机和电脑连着同一个 Wi-Fi。"
        offlineMessage.textColor = UIColor(red: 184 / 255, green: 192 / 255, blue: 221 / 255, alpha: 1)
        offlineMessage.font = UIFont.systemFont(ofSize: 13)
        offlineMessage.numberOfLines = 0
        offlineMessage.textAlignment = .center

        addressField = UITextField()
        addressField.borderStyle = .roundedRect
        addressField.backgroundColor = UIColor(red: 11 / 255, green: 16 / 255, blue: 38 / 255, alpha: 1)
        addressField.textColor = .white
        addressField.tintColor = .white
        addressField.placeholder = kDefaultAddress
        addressField.font = UIFont.systemFont(ofSize: 15)
        addressField.keyboardType = .URL
        addressField.autocapitalizationType = .none
        addressField.autocorrectionType = .no
        addressField.returnKeyType = .done
        addressField.delegate = self
        addressField.addTarget(self, action: #selector(addressDidBegin), for: .editingDidBegin)
        addressField.addTarget(self, action: #selector(addressDidEnd), for: .editingDidEnd)

        let retryButton = makeButton(title: "重试", isPrimary: true)
        retryButton.addTarget(self, action: #selector(tapRetry(_:)), for: .touchUpInside)
        let defaultButton = makeButton(title: "用默认地址", isPrimary: false)
        defaultButton.addTarget(self, action: #selector(tapUseDefault(_:)), for: .touchUpInside)
        let row = UIStackView(arrangedSubviews: [retryButton, defaultButton])
        row.axis = .horizontal
        row.spacing = 12
        row.distribution = .fillEqually

        let hint = UILabel()
        hint.text = "每 4 秒自动重试；连上后点屏幕左上角 5 下也能改地址"
        hint.textColor = UIColor(red: 126 / 255, green: 136 / 255, blue: 173 / 255, alpha: 1)
        hint.font = UIFont.systemFont(ofSize: 11)
        hint.textAlignment = .center
        hint.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [title, offlineMessage, addressField, row, hint])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
            addressField.heightAnchor.constraint(equalToConstant: 42),
            retryButton.heightAnchor.constraint(equalToConstant: 42)
        ])

        card.centerXAnchor.constraint(equalTo: bg.centerXAnchor).isActive = true
        let cy = card.centerYAnchor.constraint(equalTo: bg.centerYAnchor)
        cy.isActive = true
        cardCenterY = cy
        card.widthAnchor.constraint(equalTo: bg.widthAnchor, constant: -48).isActive = true
        card.widthAnchor.constraint(lessThanOrEqualToConstant: 560).isActive = true
        card.topAnchor.constraint(greaterThanOrEqualTo: bg.safeAreaLayoutGuide.topAnchor, constant: 12).isActive = true

        return bg
    }

    private func currentAddress() -> String {
        if let saved = UserDefaults.standard.string(forKey: kAddressKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !saved.isEmpty {
            return saved
        }
        return kDefaultAddress
    }

    private func normalized(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return kDefaultAddress }
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") {
            s = "http://" + s
        }
        return s
    }

    private func saveAddress(_ raw: String) -> String {
        let s = normalized(raw)
        UserDefaults.standard.set(s, forKey: kAddressKey)
        return s
    }

    private func loadAddress() {
        let address = currentAddress()
        guard let url = URL(string: address) else {
            showOffline("地址格式不对，请重新输入电脑地址")
            return
        }
        loadingView.isHidden = false
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        webView.load(request)
    }

    private func showOffline(_ message: String) {
        let firstTime = !isShowingOffline
        isShowingOffline = true
        isPageLoaded = false
        offlineMessage.text = message
        if firstTime {
            addressField.text = currentAddress()
        }
        loadingView.isHidden = true
        offlineView.isHidden = false
        startAutoRetry()
    }

    private func hideOffline() {
        isShowingOffline = false
        isPageLoaded = true
        retryTimer?.invalidate()
        retryTimer = nil
        loadingView.isHidden = true
        offlineView.isHidden = true
        addressField.resignFirstResponder()
        cornerTaps = 0
    }

    private func startAutoRetry() {
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            guard let self = self,
                  self.isShowingOffline,
                  !self.isEditingAddress,
                  self.presentedViewController == nil else { return }
            self.loadAddress()
        }
    }

    func pauseAutoRetry() {
        retryTimer?.invalidate()
        retryTimer = nil
    }

    func resumeAutoRetry() {
        if isShowingOffline { startAutoRetry() }
    }

    private func handleLoadFailure(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        showOffline("连不上电脑上的 PhoneHub。\n请确认电脑开着、PhoneHub 在运行，手机和电脑连着同一个 Wi-Fi。\n（每 4 秒自动重试）")
    }

    // 普通导航（含点顶部「AI 开关」跳到 /switch）一律放行
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let scheme = navigationAction.request.url?.scheme?.lowercased(),
           (scheme == "http" || scheme == "https") {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hideOffline()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadFailure(error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        handleLoadFailure(error)
    }

    @objc private func addressDidBegin() { isEditingAddress = true }
    @objc private func addressDidEnd() { isEditingAddress = false }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        _ = saveAddress(textField.text ?? "")
        loadAddress()
        return true
    }

    @objc private func tapRetry(_ sender: UIButton) {
        addressField.resignFirstResponder()
        _ = saveAddress(addressField.text ?? "")
        loadAddress()
    }

    @objc private func tapUseDefault(_ sender: UIButton) {
        addressField.resignFirstResponder()
        UserDefaults.standard.removeObject(forKey: kAddressKey)
        loadAddress()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }

    @objc private func handleCornerTap(_ gesture: UITapGestureRecognizer) {
        guard isPageLoaded, !isShowingOffline, presentedViewController == nil else { return }
        let point = gesture.location(in: view)
        guard point.x <= kTapArea, point.y <= kTapArea else { return }
        let now = Date().timeIntervalSince1970
        if now - lastCornerTapAt > kTapWindow { cornerTaps = 0 }
        lastCornerTapAt = now
        cornerTaps += 1
        if cornerTaps >= 5 {
            cornerTaps = 0
            showAddressDialog()
        }
    }

    private func showAddressDialog() {
        let alert = UIAlertController(title: "修改电脑地址",
                                      message: "输入电脑上 PhoneHub 的地址，例如\nhttp://192.168.124.9:8787/board",
                                      preferredStyle: .alert)
        var field: UITextField?
        alert.addTextField { [weak self] tf in
            tf.text = self?.currentAddress() ?? kDefaultAddress
            tf.placeholder = kDefaultAddress
            tf.keyboardType = .URL
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
            field = tf
        }
        alert.addAction(UIAlertAction(title: "保存并连接", style: .default) { [weak self] _ in
            guard let self = self else { return }
            _ = self.saveAddress(field?.text ?? "")
            self.loadAddress()
        })
        alert.addAction(UIAlertAction(title: "用默认地址", style: .default) { [weak self] _ in
            guard let self = self else { return }
            UserDefaults.standard.removeObject(forKey: kAddressKey)
            self.loadAddress()
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        present(alert, animated: true)
    }

    @objc private func keyboardWillChange(_ note: Notification) {
        guard let value = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else { return }
        let overlap = max(0, view.bounds.maxY - value.cgRectValue.minY)
        cardCenterY?.constant = -overlap / 2
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }

    @objc private func keyboardWillHide(_ note: Notification) {
        cardCenterY?.constant = 0
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }
}

// 程序入口必须放在文件最后：以上顶层常量都初始化完成后，再进入 App 主循环。
// （此前把 UIApplicationMain 放在文件开头，导致 kDefaultAddress/kAddressKey 等常量来不及初始化，
//   默认地址变空，App 一直提示"地址格式不对"。）
UIApplicationMain(
    CommandLine.argc,
    CommandLine.unsafeArgv,
    nil,
    NSStringFromClass(AppDelegate.self)
)
