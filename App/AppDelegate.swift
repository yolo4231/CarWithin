import UIKit
import ZYNPGEngine

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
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
            let address = UserDefaults.standard.string(forKey: "zeehoAE3ProAddress")?.trimmingCharacters(in: .whitespacesAndNewlines)
            let session = ZYNPGSession(ae3Address: address.flatMap { $0.isEmpty ? nil : $0 } ?? "192.168.0.1") {
                local, instrument, phone, log in
                let device = TailingPhoneInfo(package: phone.package, versionCode: phone.versionCode, model: phone.model,
                                              systemVersion: phone.systemVersion, width: phone.width,
                                              height: phone.height, rotation: phone.rotation)
                return TailingConnection(localIP: local, targetIP: instrument, profile: .zeehoAE3Pro, phone: device, log: log)
            }
            enhanced = session
            cast = session.controller
        }
        let instrument = instrumentPage()
        let apps = appsPage()
        let settings = settingsPage()
        viewControllers = [
            navigation(cast, "投屏", "display"),
            navigation(instrument, "仪表", "gauge.with.dots.needle.50percent"),
            navigation(apps, "应用", "square.grid.2x2"),
            navigation(settings, "设置", "gearshape")
        ]
        cast.loadViewIfNeeded()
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

    private func switchEngine(_ next: ProjectionEngine, from presenter: UIViewController) {
        guard next != engine else { return }
        guard evoplay?.canChangeEngine ?? enhanced?.canChangeEngine ?? false else {
            let alert = UIAlertController(title: "请先停止投屏", message: "结束当前连接后即可切换投屏方案。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            presenter.present(alert, animated: true)
            return
        }
        enhanced?.deactivate()
        evoplay = nil
        enhanced = nil
        engine = next
        ProjectionEngine.selected = next
        installTabs()
        selectedIndex = 0
    }

    private func showEnginePicker(from presenter: UIViewController) {
        let alert = UIAlertController(title: "投屏方案", message: "AE3 Pro 5 寸可选经典投屏或增强仪表。增强仪表提供融合显示、副屏地图、OBD 和蓝牙自动启停。", preferredStyle: .alert)
        for option in ProjectionEngine.allCases {
            let title = option.name + (engine == option ? " ✓" : "")
            alert.addAction(UIAlertAction(title: title, style: .default) { [weak self, weak presenter] _ in
                guard let presenter else { return }
                self?.switchEngine(option, from: presenter)
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        presenter.present(alert, animated: true)
    }

    private func instrumentPage() -> EvoPlayDirectory {
        EvoPlayDirectory(title: "仪表", sections: [
            .init(title: "显示与遥测", rows: [
                .init("仪表画面", "display", "CarPlay、融合地图、全屏仪表或悬浮条") { [weak self] page in
                    if let enhanced = self?.enhanced { enhanced.show(.display, from: page) }
                    else { self?.evoplay?.revealSettings(output: true, from: page) }
                },
                .init("副屏地图", "map", "Apple 地图副屏和连接状态") { [weak self] in self?.showEnhanced(.navigation, from: $0) },
                .init("OBD 遥测", "dot.radiowaves.left.and.right", "绑定 OBD 蓝牙设备并查看车况") { [weak self] in self?.showEnhanced(.telemetry, from: $0) },
                .init("车把按键", "gamecontroller", "编辑按键和旋钮动作") { [weak self] page in
                    if let enhanced = self?.enhanced { enhanced.show(.controls, from: page) }
                    else { self?.evoplay?.showKeyMapping(from: page) }
                }
            ])
        ])
    }

    private func appsPage() -> EvoPlayDirectory {
        let entries = ZYNPGSession.marketItems.map { entry in
            EvoPlayDirectory.Row(entry.title, entry.icon, entry.detail) { [weak self] in
                self?.showEnhanced(.marketEntry(entry.id), from: $0)
            }
        }
        return EvoPlayDirectory(title: "仪表应用", sections: [
            .init(title: "应用市场", rows: [
                .init("投屏到仪表", "square.grid.2x2", "通过车把按键选择和退出应用") { [weak self] in self?.showEnhanced(.market, from: $0) }
            ]),
            .init(title: "应用目录", rows: entries)
        ])
    }

    private func settingsPage() -> EvoPlayDirectory {
        EvoPlayDirectory(title: "设置", sections: [
            .init(title: "连接与输出", rows: [
                .init("投屏方案", "point.3.connected.trianglepath.dotted", engine.name) { [weak self] in self?.showEnginePicker(from: $0) },
                .init("Wi-Fi 与预设", "wifi", nil) { [weak self] page in
                    if let enhanced = self?.enhanced { enhanced.show(.wifi, from: page) }
                    else { self?.evoplay?.revealSettings(wifi: true, from: page) }
                },
                .init("输出预设", "slider.horizontal.3", nil) { [weak self] page in
                    if let enhanced = self?.enhanced { enhanced.show(.display, from: page) }
                    else { self?.evoplay?.revealSettings(output: true, from: page) }
                },
                .init("蓝牙自动启停", "bolt.horizontal.circle", "蓝牙连接启动，蓝牙或 Wi-Fi 断开停止") { [weak self] in self?.showEnhanced(.automation, from: $0) }
            ]),
            .init(title: "应用", rows: [
                .init("高级设置", "gearshape", "音频、认证与日志") { [weak self] page in
                    if let enhanced = self?.enhanced { enhanced.show(.settings, from: page) }
                    else { self?.evoplay?.revealSettings(from: page) }
                },
                .init("版本记录", "clock.arrow.circlepath", nil) { [weak self] page in
                    if let receiver = self?.evoplay {
                        receiver.showVersionHistory(from: page)
                    } else {
                        ReceiverViewController().showVersionHistory(from: page)
                    }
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
private final class EvoPlayDirectory: UITableViewController {
    struct Row {
        let title: String
        let icon: String
        let detail: String?
        let action: (UIViewController) -> Void

        init(_ title: String, _ icon: String, _ detail: String?, action: @escaping (UIViewController) -> Void) {
            self.title = title
            self.icon = icon
            self.detail = detail
            self.action = action
        }
    }

    struct Section {
        let title: String
        let rows: [Row]
    }

    private let sections: [Section]

    init(title: String, sections: [Section]) {
        self.sections = sections
        super.init(style: .insetGrouped)
        self.title = title
    }

    required init?(coder: NSCoder) { fatalError("EvoPlayDirectory is created in code") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationController?.navigationBar.prefersLargeTitles = true
        navigationItem.largeTitleDisplayMode = .always
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Row")
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].rows.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].title
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sections[indexPath.section].rows[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "Row", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = row.title
        content.secondaryText = row.detail
        content.image = UIImage(systemName: row.icon)
        content.imageProperties.tintColor = .systemBlue
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        sections[indexPath.section].rows[indexPath.row].action(self)
    }
}
