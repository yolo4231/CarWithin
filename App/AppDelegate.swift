import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        migrateClassicOutputSelection()
        WiFiPresetStore.importPreviousEnginePresets()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Receiver", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

@MainActor
private func migrateClassicOutputSelection() {
    let defaults = UserDefaults.standard
    guard defaults.string(forKey: "evoplay.projectionEngine") == "zynpg" else { return }
    let legacy = UserDefaults(suiteName: "local.evoplay.zynpg")
    if !defaults.bool(forKey: "evoplay.sharedOutputSelection"),
       let model = legacy?.object(forKey: "enhancedInstrumentModel") as? Int {
        HeadUnitOutput.selected = model == 0 ? .zeehoAE3Pro : .zeeho
    }
    if HeadUnitOutput.selected == .zeehoAE3Pro,
       defaults.object(forKey: "zeehoAE3ProAddress") == nil,
       let address = legacy?.string(forKey: "enhancedAE3Address"), !address.isEmpty {
        defaults.set(address, forKey: "zeehoAE3ProAddress")
    }
    defaults.set(true, forKey: "evoplay.sharedOutputSelection")
    defaults.set("evoplay", forKey: "evoplay.projectionEngine")
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = EvoPlayTabs()
        window.makeKeyAndVisible()
        self.window = window
    }
}

@MainActor
private final class EvoPlayTabs: UITabBarController {
    private var receiver = ReceiverViewController()

    override func viewDidLoad() {
        super.viewDidLoad()
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--preview-tab") {
            UserDefaults.standard.set(6, forKey: "headUnitOutputV2")
        }
        #endif
        tabBar.tintColor = .systemBlue
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        installTabs()
    }

    private func installTabs() {
        let cast = receiver
        let instrument = instrumentPage()
        let settings = settingsPage()
        viewControllers = [
            navigation(cast, "投屏", "display"),
            navigation(instrument, "仪表", "gauge.with.dots.needle.50percent"),
            navigation(settings, "设置", "gearshape")
        ]
        cast.loadViewIfNeeded()
        cast.navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "gearshape"), primaryAction: UIAction { [weak self] _ in
            self?.selectedIndex = 2
        })
        cast.navigationItem.rightBarButtonItem?.accessibilityLabel = "设置"
        #if DEBUG && targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "--preview-tab"), arguments.indices.contains(flag + 1) {
            let screen = arguments[flag + 1]
            selectedIndex = ["cast": 0, "instrument": 1, "settings": 2, "presets": 2][screen] ?? 0
            if let navigation = selectedViewController as? UINavigationController, let root = navigation.topViewController {
                if screen == "presets" { showOutputPresets(from: root) }
            }
        }
        #endif
    }

    private func navigation(_ root: UIViewController, _ name: String, _ icon: String) -> UINavigationController {
        let controller = UINavigationController(rootViewController: root)
        controller.tabBarItem = UITabBarItem(title: name, image: UIImage(systemName: icon), selectedImage: nil)
        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        controller.navigationBar.standardAppearance = appearance
        controller.navigationBar.scrollEdgeAppearance = appearance
        return controller
    }

    private func selectOutput(_ target: HeadUnitOutput, from presenter: UIViewController) {
        guard receiver.canChangeOutput else {
            let alert = UIAlertController(title: "请先停止投屏", message: "结束当前连接后即可修改输出目标。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            presenter.present(alert, animated: true)
            return
        }
        let previousTab = selectedIndex
        HeadUnitOutput.selected = target
        receiver = ReceiverViewController()
        installTabs()
        selectedIndex = previousTab
    }

    private func showOutputPresets(from presenter: UIViewController) {
        let activeTarget = HeadUnitOutput.selected
        let groups = HeadUnitOutput.groups.map { group -> EvoPlayDirectory.Section in
            let (title, targets) = group
            let rows = targets.map { target in
                return EvoPlayDirectory.Row(target.title, target.usesInstrumentWiFi ? "display" : "rectangle.on.rectangle",
                                            selected: target == activeTarget) { [weak self] page in
                    guard let self else { return }
                    if target == HeadUnitOutput.selected {
                        self.editCurrentPreset(from: page)
                    } else {
                        self.selectOutput(target, from: page)
                    }
                }
            }
            return .init(title: title, rows: rows)
        }
        let edit = EvoPlayDirectory.Row("编辑当前预设", "slider.horizontal.3", detail: activeTarget.title) { [weak self] page in
            self?.editCurrentPreset(from: page)
        }
        let page = EvoPlayDirectory(title: "输出预设", featured: edit, overview: { nil }, sections: groups)
        presenter.navigationController?.pushViewController(page, animated: true)
    }

    private func editCurrentPreset(from presenter: UIViewController) {
        receiver.revealSettings(output: true, from: presenter)
    }

    private func instrumentPage() -> EvoPlayDirectory {
        let preview = CastPreviewView(previewTitle: "仪表画面", previewCaption: "当前输出预设", symbol: "gauge.with.dots.needle.67percent")
        var rows: [EvoPlayDirectory.Row] = [
            .init("仪表画面", "display", value: { $0.layout }) { [weak self] page in
                self?.editCurrentPreset(from: page)
            }
        ]
        if HeadUnitOutput.selected == .zeeho {
            rows.append(.init("车把按键", "gamecontroller", detail: "查看与修改全屏模式的按键绑定") { [weak self] page in
                self?.receiver.showKeyMapping(from: page)
            })
        }
        return EvoPlayDirectory(
            title: "仪表", hero: preview, overview: { [weak self] in self?.receiver.projectionOverview },
            updateHero: { overview in
                preview.update(model: overview.target, state: "", active: false, details: overview.layout, fps: overview.frameRate)
            },
            sections: [.init(title: "仪表设置", rows: rows)]
        )
    }

    private func settingsPage() -> EvoPlayDirectory {
        return EvoPlayDirectory(
            title: "设置", overview: { [weak self] in self?.receiver.projectionOverview },
            sections: [
                .init(title: "连接与输出", rows: [
                    .init("Wi-Fi 与预设", "wifi", value: { $0.wifiPreset }) { [weak self] page in
                        self?.receiver.revealSettings(wifi: .presets, from: page)
                    },
                    .init("输出预设", "slider.horizontal.3", value: { "\($0.target) · \($0.frameRate)" }) { [weak self] page in
                        self?.showOutputPresets(from: page)
                    },
                    .init("MFi 认证", "key", value: { $0.identityStatus }) { [weak self] page in
                        self?.receiver.revealSettings(mfi: true, from: page)
                    }
                ]),
                .init(title: "EvoPlay", rows: [
                    .init("高级设置", "gearshape", detail: "音频、浏览器与日志") { [weak self] page in
                        self?.receiver.revealSettings(from: page)
                    },
                    .init("版本记录", "clock.arrow.circlepath") { [weak self] page in
                        self?.receiver.showVersionHistory(from: page)
                    }
                ])
            ]
        )
    }
}

struct ProjectionOverview: Equatable {
    let target: String
    let layout: String
    let frameRate: String
    let wifiPreset: String
    let identityStatus: String
}

@MainActor
private final class EvoPlayDirectory: UIViewController {
    struct Row {
        let title: String
        let icon: String
        let detail: String?
        let selected: Bool
        let value: ((ProjectionOverview) -> String)?
        let action: (UIViewController) -> Void

        init(_ title: String, _ icon: String, detail: String? = nil, value: ((ProjectionOverview) -> String)? = nil, selected: Bool = false,
             action: @escaping (UIViewController) -> Void) {
            self.title = title
            self.icon = icon
            self.detail = detail
            self.selected = selected
            self.value = value
            self.action = action
        }
    }

    struct Section {
        let title: String
        let rows: [Row]
    }

    private let heading: String
    private let hero: UIView?
    private let featured: Row?
    private let overview: () -> ProjectionOverview?
    private let updateHero: ((ProjectionOverview) -> Void)?
    private let sections: [Section]
    private var updates: [(UIButton, UILabel, (ProjectionOverview) -> String)] = []
    private var refreshTimer: Timer?
    private var previousOverview: ProjectionOverview?

    init(title: String, hero: UIView? = nil, featured: Row? = nil, overview: @escaping () -> ProjectionOverview?,
         updateHero: ((ProjectionOverview) -> Void)? = nil, sections: [Section]) {
        heading = title
        self.hero = hero
        self.featured = featured
        self.overview = overview
        self.updateHero = updateHero
        self.sections = sections
        super.init(nibName: nil, bundle: nil)
        self.title = "EvoPlay"
    }

    required init?(coder: NSCoder) { fatalError("EvoPlayDirectory is created in code") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemGroupedBackground

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        let content = UIStackView()
        content.translatesAutoresizingMaskIntoConstraints = false
        content.axis = .vertical
        content.spacing = 20
        view.addSubview(scroll)
        scroll.addSubview(content)
        let preferredWidth = content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -36)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            preferredWidth,
            content.widthAnchor.constraint(lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -36),
            content.widthAnchor.constraint(lessThanOrEqualToConstant: 720),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24)
        ])

        let title = label(heading, style: .largeTitle, color: .label)
        title.accessibilityTraits.insert(.header)
        content.addArrangedSubview(title)
        content.setCustomSpacing(14, after: title)
        if let hero { content.addArrangedSubview(hero) }
        if let featured { content.addArrangedSubview(makeRow(featured, prominent: true)) }

        for section in sections {
            let caption = label(section.title, style: .headline, color: .label)
            caption.accessibilityTraits.insert(.header)
            let card = UIStackView()
            card.axis = .vertical
            card.backgroundColor = .secondarySystemGroupedBackground
            card.layer.cornerRadius = 16
            card.layer.cornerCurve = .continuous
            card.clipsToBounds = true
            for (index, row) in section.rows.enumerated() {
                if index != 0 {
                    let rule = UIView()
                    rule.backgroundColor = .separator
                    rule.heightAnchor.constraint(equalToConstant: 1 / (view.window?.screen.scale ?? UIScreen.main.scale)).isActive = true
                    let inset = UIStackView(arrangedSubviews: [rule])
                    inset.isLayoutMarginsRelativeArrangement = true
                    inset.directionalLayoutMargins = .init(top: 0, leading: 60, bottom: 0, trailing: 16)
                    card.addArrangedSubview(inset)
                }
                card.addArrangedSubview(makeRow(row))
            }
            let group = UIStackView(arrangedSubviews: [caption, card])
            group.axis = .vertical
            group.spacing = 8
            content.addArrangedSubview(group)
        }
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func refresh() {
        guard let snapshot = overview(), previousOverview != snapshot else { return }
        previousOverview = snapshot
        updateHero?(snapshot)
        for (button, label, value) in updates {
            label.text = value(snapshot)
            button.accessibilityValue = label.text
        }
    }

    private func label(_ text: String?, style: UIFont.TextStyle, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    private func makeRow(_ row: Row, prominent: Bool = false) -> UIButton {
        let button = UIButton(type: .system)
        let foreground: UIColor = prominent ? .white : .label
        let metadata: UIColor = prominent ? UIColor(white: 0.81, alpha: 1) : .secondaryLabel
        let accent: UIColor = prominent ? CastPreviewView.accentColor : .systemBlue
        let base: UIColor = prominent ? CastPreviewView.surfaceColor : .clear
        var configuration = UIButton.Configuration.plain()
        configuration.background.backgroundColor = base
        configuration.background.cornerRadius = prominent ? 24 : 0
        configuration.cornerStyle = .fixed
        button.configuration = configuration
        button.configurationUpdateHandler = { button in
            button.configuration?.background.backgroundColor = button.isHighlighted
                ? (prominent ? UIColor(red: 0.16, green: 0.22, blue: 0.31, alpha: 1) : UIColor.systemBlue.withAlphaComponent(0.09))
                : base
        }
        button.accessibilityLabel = row.title
        button.accessibilityValue = row.detail
        if row.selected { button.accessibilityTraits.insert(.selected) }
        button.addAction(UIAction { [weak self] _ in
            if let self { row.action(self) }
        }, for: .touchUpInside)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: prominent ? 76 : 56).isActive = true

        let tile = UIView()
        tile.backgroundColor = accent.withAlphaComponent(prominent ? 0.18 : 0.12)
        tile.layer.cornerRadius = 10
        tile.layer.cornerCurve = .continuous
        tile.widthAnchor.constraint(equalToConstant: 34).isActive = true
        tile.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let glyph = UIImageView(image: UIImage(systemName: row.icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)))
        glyph.tintColor = accent
        glyph.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(glyph)
        NSLayoutConstraint.activate([
            glyph.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
        ])

        let name = label(row.title, style: prominent ? .caption1 : .body, color: prominent ? metadata : foreground)
        let detail = label(row.detail, style: prominent ? .title2 : .footnote, color: prominent ? foreground : metadata)
        if let value = row.value { updates.append((button, detail, value)) }
        detail.isHidden = row.detail == nil && row.value == nil
        let copy = UIStackView(arrangedSubviews: [name, detail])
        copy.axis = .vertical
        copy.spacing = 3
        let arrow = UIImageView(image: UIImage(systemName: row.selected ? "checkmark.circle.fill" : "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
        arrow.tintColor = row.selected ? accent : (prominent ? metadata : .tertiaryLabel)
        arrow.setContentHuggingPriority(.required, for: .horizontal)
        arrow.setContentCompressionResistancePriority(.required, for: .horizontal)

        let inner = UIStackView(arrangedSubviews: [tile, copy, arrow])
        inner.alignment = .center
        inner.spacing = 12
        inner.isUserInteractionEnabled = false
        inner.accessibilityElementsHidden = true
        inner.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(inner)
        let padding: CGFloat = prominent ? 16 : 14
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: padding),
            inner.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -padding),
            inner.topAnchor.constraint(equalTo: button.topAnchor, constant: 10),
            inner.bottomAnchor.constraint(equalTo: button.bottomAnchor, constant: -10)
        ])
        return button
    }
}
