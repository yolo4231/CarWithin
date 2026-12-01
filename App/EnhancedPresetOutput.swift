import AVKit
import UIKit
import ZYNPGEngine

/// The enhanced compositor supplies Annex-B frames; these are the same adapters the classic receiver uses.
private final class EnhancedPresetTransport: InstrumentVideoTransport, @unchecked Sendable {
    private let target: HeadUnitOutput
    private let source: String
    private let destination: String?
    private let size: (width: Int, height: Int)
    private let fps: Int
    private let phone: TailingPhoneInfo
    private let present: (Data) -> Void
    private let touch: (String, [TouchPoint]) -> Void
    private let control: (CarPlayControl) -> Void
    private let state: (String) -> Void
    private let airPlay: (URL) -> Void
    private let finish: () -> Void
    private let lock = NSLock()
    private var closed = false
    private var browser: VideoOutputServer?
    private var carLife: CarLifeOutput?
    private var ninebot: NinebotOutput?
    private var tailing: TailingOutput?

    init(target: HeadUnitOutput, source: String, destination: String?, size: (width: Int, height: Int), fps: Int,
         phone: TailingPhoneInfo, present: @escaping (Data) -> Void, touch: @escaping (String, [TouchPoint]) -> Void,
         control: @escaping (CarPlayControl) -> Void, state: @escaping (String) -> Void,
         airPlay: @escaping (URL) -> Void, finish: @escaping () -> Void) {
        self.target = target
        self.source = source
        self.destination = destination
        self.size = size
        self.fps = fps
        self.phone = phone
        self.present = present
        self.touch = touch
        self.control = control
        self.state = state
        self.airPlay = airPlay
        self.finish = finish
    }

    func start() throws {
        try lock.withLock {
            guard !closed else { throw ConfigurationError("输出已停止") }
            switch target {
            case .browser, .airPlay: try startBrowser()
            case .carLife:
                let output = CarLifeOutput()
                output.onState = state
                output.onTouches = { [touch] points in touch("carlife", points) }
                output.onControl = control
                carLife = output
                output.start(targetAddress: destination, width: size.width, height: size.height, fps: fps)
            case .ninebot:
                guard let destination else { throw ConfigurationError("请填写九号仪表 IP 地址") }
                let output = NinebotOutput()
                ninebot = output
                output.start(localAddress: source, targetAddress: destination, fps: fps,
                             onState: state, onLog: state, requestKeyframe: {})
            case .tailing:
                guard let destination else { throw ConfigurationError("请填写台铃仪表 IP 地址") }
                let output = TailingOutput()
                output.onState = state
                output.onKeyframeRequest = {}
                tailing = output
                output.start(localAddress: source, targetAddress: destination, phone: phone, fps: fps)
            case .local:
                state("等待本机画面")
            case .zeeho, .zeehoAE3Pro:
                throw ConfigurationError("极核预设使用专用输出连接")
            }
        }
    }

    private func startBrowser() throws {
        let settings = UserDefaults.standard
        if target == .browser, settings.object(forKey: "videoOutputEnabled") as? Bool == false {
            throw ConfigurationError("请在输出预设中启用浏览器接收页")
        }
        let portValue = settings.object(forKey: "videoOutputPort") as? Int ?? 9888
        guard let port = UInt16(exactly: portValue), port > 0 else { throw ConfigurationError("输出端口无效") }
        let server = VideoOutputServer()
        server.onTouches = touch
        server.onControl = control
        browser = server
        if target == .airPlay {
            let id = UUID()
            guard let url = URL(string: "http://\(source):\(port)/airplay/\(id.uuidString)/index.m3u8") else {
                throw ConfigurationError("无法创建 AirPlay 播放地址")
            }
            server.onAirPlayReady = { [airPlay] ready in if id == ready { airPlay(url) } }
            state("等待 AirPlay 画面")
            server.start(port: port, width: size.width, height: size.height, fps: fps, airPlayStreamID: id)
        } else {
            let secureValue = settings.object(forKey: "secureVideoOutputPort") as? Int ?? (port == UInt16.max ? 9889 : portValue + 1)
            guard let secure = UInt16(exactly: secureValue), secure > 0, secure != port else {
                throw ConfigurationError("请检查浏览器 HTTPS 端口")
            }
            let performance = BrowserPerformance(rawValue: settings.string(forKey: "browserPerformance") ?? "") ?? .auto
            state("http://\(source):\(port)/")
            server.start(port: port, securePort: secure, width: size.width, height: size.height, fps: fps,
                         performance: performance, showTouches: settings.bool(forKey: "showTouches"))
        }
    }

    func checkHealth() throws {
        try lock.withLock { if closed { throw ConfigurationError("输出已停止") } }
    }

    func negotiatedVideoSize() throws -> (width: Int, height: Int) {
        try checkHealth()
        return size
    }

    func waitForH264Request() throws { try checkHealth() }

    func sendH264(_ accessUnit: Data) throws {
        try lock.withLock {
            guard !closed else { throw ConfigurationError("输出已停止") }
            browser?.append(accessUnit, codec: .h264)
            carLife?.append(accessUnit, codec: .h264)
            tailing?.append(accessUnit, codec: .h264)
            if let ninebot {
                let units = try AnnexB.units(in: accessUnit)
                ninebot.append(accessUnit, codec: .h264, keyframe: units.contains { VideoCodec.h264.isRandomAccess($0) })
            }
            if target == .local { present(accessUnit) }
        }
    }

    func close() {
        lock.withLock {
            guard !closed else { return }
            closed = true
            browser?.stop()
            carLife?.stop()
            ninebot?.stop()
            tailing?.stop()
            finish()
        }
    }
}

@MainActor
private final class EnhancedPresetPanel: UIStackView {
    private let label = UILabel()
    private let surface: H264Surface?
    private var player: AVPlayer?
    private let openBrowserButton = UIButton(type: .system)
    private var openURL: URL? { didSet { openBrowserButton.isEnabled = openURL != nil } }
    private weak var session: ZYNPGSession?
    private var slots = TouchSlots(count: CarPlayInfo.touchContacts)
    private var activeGeneration: UUID?
    private let size: (width: Int, height: Int)

    init(target: HeadUnitOutput, size: (width: Int, height: Int), session: ZYNPGSession) {
        self.session = session
        self.size = size
        surface = target == .local ? H264Surface(frame: .zero) : nil
        super.init(frame: .zero)
        axis = .vertical
        spacing = 12
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        backgroundColor = .secondarySystemGroupedBackground
        isLayoutMarginsRelativeArrangement = true
        directionalLayoutMargins = .init(top: 14, leading: 14, bottom: 14, trailing: 14)
        label.text = "\(target.title) · 待启动"
        label.numberOfLines = 0
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        addArrangedSubview(label)
        if let surface {
            let aspect = surface.heightAnchor.constraint(equalTo: surface.widthAnchor,
                                                         multiplier: CGFloat(size.height) / CGFloat(size.width))
            aspect.priority = .defaultHigh
            aspect.isActive = true
            surface.onTouches = { [weak self] points in self?.sendTouches("local", points) }
            surface.isHidden = true
            addArrangedSubview(surface)
        }
        if target == .airPlay {
            let picker = AVRoutePickerView()
            picker.prioritizesVideoDevices = true
            picker.heightAnchor.constraint(equalToConstant: 44).isActive = true
            picker.accessibilityLabel = "选择 AirPlay 设备"
            addArrangedSubview(picker)
        }
        if target == .browser {
            openBrowserButton.configuration = .tinted()
            openBrowserButton.configuration?.title = "打开浏览器接收页"
            openBrowserButton.isEnabled = false
            openBrowserButton.addAction(UIAction { [weak self] _ in
                if let url = self?.openURL { UIApplication.shared.open(url) }
            }, for: .touchUpInside)
            addArrangedSubview(openBrowserButton)
        }
    }

    required init(coder: NSCoder) { fatalError("EnhancedPresetPanel is created in code") }

    func render(_ data: Data, generation: UUID) {
        guard activeGeneration == generation, let surface else { return }
        do {
            try surface.enqueue(accessUnit: data, codec: .h264)
            surface.isHidden = false
            label.text = "正在本机显示"
        } catch { label.text = error.localizedDescription }
    }

    func begin(generation: UUID) {
        activeGeneration = generation
        label.text = "正在准备输出…"
        openURL = nil
    }

    func activate(_ generation: UUID, status: String) {
        guard activeGeneration == generation else { return }
        label.text = status
        openURL = status.hasPrefix("http://") ? URL(string: status) : nil
    }

    func play(_ url: URL, generation: UUID) {
        guard activeGeneration == generation else { return }
        let player = AVPlayer(url: url)
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        player.play()
        self.player = player
        label.text = "画面已就绪 · 选择 AirPlay 设备"
    }

    func sendTouches(_ source: String, _ points: [TouchPoint], generation: UUID? = nil) {
        if let generation, activeGeneration != generation { return }
        let contacts = slots.update(source: source, points: points).map { entry in
            CarPlayInfo.TouchContact(slot: entry.slot,
                x: UInt16(clamping: Int((min(max(entry.x, 0), 1) * Double(size.width - 1)).rounded())),
                y: UInt16(clamping: Int((min(max(entry.y, 0), 1) * Double(size.height - 1)).rounded())),
                down: entry.down)
        }
        if !contacts.isEmpty { session?.sendProjectionTouch(CarPlayInfo.touchReport(contacts)) }
    }

    func sendControl(_ control: CarPlayControl, generation: UUID) {
        guard activeGeneration == generation else { return }
        session?.sendProjectionControl(control.rawValue)
    }

    func stop(generation: UUID) {
        guard activeGeneration == generation else { return }
        activeGeneration = nil
        slots.reset()
        surface?.reset()
        surface?.isHidden = true
        player?.pause()
        player = nil
        openURL = nil
        label.text = "已停止输出"
    }

}

extension HeadUnitOutput {
    @MainActor
    func attachEnhancedOutput(to session: ZYNPGSession) {
        guard zeehoProfile == nil else { return }
        let size: (width: Int, height: Int)
        let addressKey: String?
        let defaultAddress: String
        let defaultFPS: Int
        let touchEnabled: Bool
        switch self {
        case .ninebot:
            size = (NinebotOutput.width, NinebotOutput.height)
            addressKey = "ninebotAddress"; defaultAddress = "192.168.1.1"; defaultFPS = 30; touchEnabled = false
        case .tailing:
            size = (960, 544)
            addressKey = "tailingAddress"; defaultAddress = "192.168.1.1"; defaultFPS = 20; touchEnabled = false
        case .browser, .carLife, .airPlay, .local:
            let options = ReceiverConfiguration.resolutions
            let index = UserDefaults.standard.integer(forKey: "displayResolutionIndex")
            let preferred = options.indices.contains(index) ? options[index] : options[0]
            let scale = min(1, 1920.0 / Double(preferred.width), 1080.0 / Double(preferred.height))
            size = (max(320, Int(Double(preferred.width) * scale) / 2 * 2),
                    max(320, Int(Double(preferred.height) * scale) / 2 * 2))
            addressKey = self == .carLife ? "carLifeAddress" : nil
            defaultAddress = ""; defaultFPS = self == .browser ? 60 : 30
            touchEnabled = self != .airPlay
        case .zeeho, .zeehoAE3Pro:
            return
        }
        let target = self
        let panel = EnhancedPresetPanel(target: target, size: size, session: session)
        let descriptor = touchEnabled ? CarPlayInfo.touchDescriptor(width: size.width, height: size.height) : nil
        session.setExternalOutput(
            ExternalProjectionPreset(width: size.width, height: size.height, defaultFPS: defaultFPS,
                                     addressKey: addressKey, defaultAddress: defaultAddress,
                                     frameRateKey: usesInstrumentWiFi ? "instrumentFPS.\(rawValue)" : "displayMaxFPS",
                                     requiresInstrumentWiFi: usesInstrumentWiFi, webMode: target == .browser ? .browser : target == .airPlay ? .airPlay : nil,
                                     touchDescriptor: descriptor) { [weak panel] source, destination, fps, phone, log in
                let generation = UUID()
                DispatchQueue.main.async { [weak panel] in panel?.begin(generation: generation) }
                let device = TailingPhoneInfo(package: phone.package, versionCode: phone.versionCode, model: phone.model,
                                              systemVersion: phone.systemVersion, width: phone.width,
                                              height: phone.height, rotation: phone.rotation)
                return EnhancedPresetTransport(
                    target: target, source: source, destination: destination, size: size, fps: fps, phone: device,
                    present: { [weak panel] data in
                        DispatchQueue.main.async { [weak panel] in panel?.render(data, generation: generation) }
                    },
                    touch: { [weak panel] id, points in
                        DispatchQueue.main.async { [weak panel] in panel?.sendTouches(id, points, generation: generation) }
                    },
                    control: { [weak panel] control in
                        DispatchQueue.main.async { [weak panel] in panel?.sendControl(control, generation: generation) }
                    },
                    state: { [weak panel] status in
                        log(status)
                        DispatchQueue.main.async { [weak panel] in panel?.activate(generation, status: status) }
                    },
                    airPlay: { [weak panel] url in
                        DispatchQueue.main.async { [weak panel] in panel?.play(url, generation: generation) }
                    },
                    finish: { [weak panel] in
                        DispatchQueue.main.async { [weak panel] in panel?.stop(generation: generation) }
                    }
                )
            },
            panel: panel
        )
    }
}
