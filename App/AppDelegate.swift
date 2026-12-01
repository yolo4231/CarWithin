import UIKit
import ZYNPGEngine

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        ProjectionEngine.migrateOutputSelection()
        if ProjectionEngine.selected == .zynpg { ZYNPGSession.activate() }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Receiver", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

private enum ProjectionEngine: String, CaseIterable {
    case evoplay, zynpg

    private static let key = "evoplay.projectionEngine"

    static var selected: Self {
        get { UserDefaults.standard.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .evoplay }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }

    @MainActor
    static func migrateOutputSelection() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "evoplay.sharedOutputSelection") else {
            if selected == .zynpg && !HeadUnitOutput.selected.supportsEnhanced { selected = .evoplay }
            return
        }
        if selected == .zynpg {
            if let wasAE3 = ZYNPGSession.previouslySelectedAE3 {
                HeadUnitOutput.selected = wasAE3 ? .zeehoAE3Pro : .zeeho
            } else if !HeadUnitOutput.selected.supportsEnhanced {
                HeadUnitOutput.selected = .zeehoAE3Pro
            }
            ZYNPGSession.migrateOutputPreset(useAE3Preset: HeadUnitOutput.selected == .zeehoAE3Pro)
        }
        defaults.set(true, forKey: "evoplay.sharedOutputSelection")
    }

    var name: String {
        switch self {
        case .evoplay: return "经典投屏"
        case .zynpg: return "增强仪表"
        }
    }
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
    private var engine = ProjectionEngine.selected
    private var evoplay: ReceiverViewController?
    private var enhanced: ZYNPGSession?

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
        let cast: UIViewController
        switch engine {
        case .evoplay:
            let receiver = ReceiverViewController()
            evoplay = receiver
            cast = receiver
        case .zynpg:
            if let preset = WiFiPresetStore.selected() {
                ZYNPGSession.importWiFiIfNeeded(ssid: preset.ssid, password: try? WiFiCredentials.password(for: preset.ssid),
                                                 channel: preset.channel, isOpen: preset.isOpen)
            }
            ZYNPGSession.activate()
            let target = HeadUnitOutput.selected
            ZYNPGSession.migrateOutputPreset(useAE3Preset: target == .zeehoAE3Pro)
            let session = ZYNPGSession(target: target.title, isAE3Preset: target == .zeehoAE3Pro) {
                local, instrument, phone, log in
                let device = TailingPhoneInfo(package: phone.package, versionCode: phone.versionCode, model: phone.model,
                                              systemVersion: phone.systemVersion, width: phone.width,
                                              height: phone.height, rotation: phone.rotation)
                return TailingConnection(localIP: local, targetIP: instrument, profile: .zeehoAE3Pro, phone: device, log: log)
            }
            session.onOutputPresetsRequested = { [weak self] presenter in
                self?.showOutputPresets(from: presenter)
            }
            enhanced = session
            cast = session.controller
        }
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
            selectedIndex = ["cast": 0, "instrument": 1, "settings": 2, "scheme": 2, "presets": 2][screen] ?? 0
            if let navigation = selectedViewController as? UINavigationController, let root = navigation.topViewController {
                if screen == "scheme" { showEnginePicker(from: root) }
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

    private var canChangeProjection: Bool { evoplay?.canChangeEngine ?? enhanced?.canChangeEngine ?? false }

    private func applyProjection(_ next: ProjectionEngine, target: HeadUnitOutput, from presenter: UIViewController) {
        guard canChangeProjection else {
            let alert = UIAlertController(title: "请先停止投屏", message: "结束当前连接后即可修改投屏方案或输出目标。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            presenter.present(alert, animated: true)
            return
        }
        guard next != engine || target != HeadUnitOutput.selected else {
            presenter.navigationController?.popViewController(animated: true)
            return
        }
        let previousTab = selectedIndex
        enhanced?.deactivate()
        evoplay = nil
        enhanced = nil
        HeadUnitOutput.selected = target
        engine = next
        ProjectionEngine.selected = next
        installTabs()
        selectedIndex = previousTab
    }

    private func showEnginePicker(from presenter: UIViewController) {
        let target = HeadUnitOutput.selected
        let current = CastPreviewView(previewTitle: engine.name, previewCaption: "当前投屏方案", symbol: "arrow.triangle.branch")
        current.update(model: target.title, state: "", active: false, details: "输出目标", fps: overview?.frameRate ?? "")
        let page = EvoPlayDirectory(title: "投屏方案", hero: current, overview: { nil }, sections: [
            .init(title: "选择方案", rows: [
                .init("经典投屏", "display", detail: "适用于所有输出预设", selected: engine == .evoplay) { [weak self] page in
                    self?.applyProjection(.evoplay, target: target, from: page)
                },
                .init("增强仪表", "gauge.with.dots.needle.67percent", detail: "极核 AE3 Pro 5 寸和 6.2 寸 · 融合仪表、副屏地图、OBD", selected: engine == .zynpg) { [weak self] page in
                    guard let self else { return }
                    if target.supportsEnhanced {
                        self.applyProjection(.zynpg, target: target, from: page)
                    } else {
                        self.showOutputPresets(from: page, forEnhanced: true)
                    }
                }
            ])
        ])
        presenter.navigationController?.pushViewController(page, animated: true)
    }

    private func showOutputPresets(from presenter: UIViewController, forEnhanced: Bool = false) {
        let activeTarget = HeadUnitOutput.selected
        let groups = HeadUnitOutput.groups.compactMap { group -> EvoPlayDirectory.Section? in
            let (title, targets) = group
            let compatible = forEnhanced ? targets.filter(\.supportsEnhanced) : targets
            guard !compatible.isEmpty else { return nil }
            let rows = compatible.map { target in
                let willSwitchToClassic = self.engine == .zynpg && !target.supportsEnhanced
                let detail = willSwitchToClassic ? "选择后使用经典投屏"
                    : target.supportsEnhanced ? "支持经典投屏与增强仪表" : nil
                return EvoPlayDirectory.Row(target.title, target.usesInstrumentWiFi ? "display" : "rectangle.on.rectangle",
                                            detail: detail, selected: target == activeTarget) { [weak self] page in
                    guard let self else { return }
                    let mode: ProjectionEngine = forEnhanced ? .zynpg : willSwitchToClassic ? .evoplay : self.engine
                    if target == HeadUnitOutput.selected && mode == self.engine && !forEnhanced {
                        self.editCurrentPreset(from: page)
                    } else {
                        self.applyProjection(mode, target: target, from: page)
                    }
                }
            }
            return .init(title: title, rows: rows)
        }
        let edit: EvoPlayDirectory.Row? = forEnhanced ? nil : .init("编辑当前预设", "slider.horizontal.3", detail: activeTarget.title) { [weak self] page in
            self?.editCurrentPreset(from: page)
        }
        let page = EvoPlayDirectory(title: forEnhanced ? "选择增强仪表" : "输出预设", featured: edit, overview: { nil }, sections: groups)
        presenter.navigationController?.pushViewController(page, animated: true)
    }

    private func editCurrentPreset(from presenter: UIViewController) {
        if let enhanced { enhanced.show(.display, from: presenter) }
        else { evoplay?.revealSettings(output: true, from: presenter) }
    }

    private var overview: ProjectionOverview? { evoplay?.projectionOverview ?? enhanced?.overview }

    private func instrumentPage() -> EvoPlayDirectory {
        let preview = CastPreviewView(previewTitle: "仪表画面", previewCaption: "当前输出预设", symbol: "gauge.with.dots.needle.67percent")
        return EvoPlayDirectory(
            title: "仪表", hero: preview, overview: { [weak self] in self?.overview },
            updateHero: { overview in
                preview.update(model: overview.target, state: "", active: false, details: overview.layout, fps: overview.frameRate)
            },
            sections: [
                .init(title: "画面与导航", rows: [
                    .init("仪表画面", "display", value: { $0.layout }) { [weak self] page in
                        if let enhanced = self?.enhanced { enhanced.show(.display, from: page) }
                        else { self?.evoplay?.revealSettings(output: true, from: page) }
                    },
                    .init("副屏地图", "map", value: { $0.secondaryMap }) { [weak self] in self?.showEnhanced(.navigation, from: $0) }
                ]),
                .init(title: "车况与控制", rows: [
                    .init("OBD 遥测", "dot.radiowaves.left.and.right", value: { $0.telemetry }) { [weak self] in self?.showEnhanced(.telemetry, from: $0) },
                    .init("车把按键", "gamecontroller", detail: "查看与修改按键绑定") { [weak self] page in
                        if let enhanced = self?.enhanced { enhanced.show(.controls, from: page) }
                        else { self?.evoplay?.showKeyMapping(from: page) }
                    }
                ])
            ])
    }

    private func settingsPage() -> EvoPlayDirectory {
        let scheme = EvoPlayDirectory.Row("投屏方案", "arrow.triangle.branch", detail: engine.name) { [weak self] in
            self?.showEnginePicker(from: $0)
        }
        return EvoPlayDirectory(
            title: "设置", featured: scheme, overview: { [weak self] in self?.overview },
            sections: [
                .init(title: "连接与输出", rows: [
                    .init("Wi-Fi 与预设", "wifi", value: { $0.wifiPreset }) { [weak self] page in
                        if let enhanced = self?.enhanced { enhanced.show(.wifi, from: page) }
                        else { self?.evoplay?.revealSettings(wifi: true, from: page) }
                    },
                    .init("输出预设", "slider.horizontal.3", value: { "\($0.target) · \($0.frameRate)" }) { [weak self] page in
                        self?.showOutputPresets(from: page)
                    }
                ]),
                .init(title: "自动连接", rows: [
                    .init("蓝牙自动启停", "bolt.horizontal.circle", value: { $0.automation }) { [weak self] in self?.showEnhanced(.automation, from: $0) }
                ]),
                .init(title: "EvoPlay", rows: [
                    .init("高级设置", "gearshape", detail: "音频、认证与日志") { [weak self] page in
                        if let enhanced = self?.enhanced { enhanced.show(.settings, from: page) }
                        else { self?.evoplay?.revealSettings(from: page) }
                    },
                    .init("版本记录", "clock.arrow.circlepath") { [weak self] page in
                        let receiver = self?.evoplay ?? ReceiverViewController()
                        receiver.showVersionHistory(from: page)
                    }
                ])
            ])
    }

    private func showEnhanced(_ page: ZYNPGSession.Page, from presenter: UIViewController) {
        if let enhanced {
            enhanced.show(page, from: presenter)
            return
        }
        let alert = UIAlertController(title: "切换到增强仪表", message: "在增强仪表方案中可为 AE3 Pro 5 寸使用这项功能。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "选择投屏方案", style: .default) { [weak self, weak presenter] _ in
            if let presenter { self?.showEnginePicker(from: presenter) }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        presenter.present(alert, animated: true)
    }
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
