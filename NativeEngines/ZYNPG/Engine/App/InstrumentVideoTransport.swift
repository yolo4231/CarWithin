import Foundation

/// One pull-based H.264 session negotiated by the connected instrument.
public protocol InstrumentVideoTransport: AnyObject, Sendable {
    func start() throws
    func checkHealth() throws
    func negotiatedVideoSize() throws -> (width: Int, height: Int)
    func waitForH264Request() throws
    func sendH264(_ accessUnit: Data) throws
    func close()
}

public typealias InstrumentTransportFactory = @Sendable (
    _ localAddress: String, _ targetAddress: String, _ phone: ZeehoPhoneInfo,
    _ log: @escaping (String) -> Void
) -> any InstrumentVideoTransport

public struct ExternalProjectionPreset: Sendable {
    public enum WebMode: Sendable { case browser, airPlay }

    public typealias Factory = @Sendable (String, String?, Int, ZeehoPhoneInfo, @escaping (String) -> Void) -> any InstrumentVideoTransport

    public let width: Int
    public let height: Int
    public let defaultFPS: Int
    public let addressKey: String?
    public let defaultAddress: String
    public let frameRateKey: String
    public let requiresInstrumentWiFi: Bool
    let webMode: WebMode?
    let touchDescriptor: Data?
    let factory: Factory

    public init(width: Int, height: Int, defaultFPS: Int, addressKey: String?, defaultAddress: String = "",
                frameRateKey: String, requiresInstrumentWiFi: Bool, webMode: WebMode? = nil, touchDescriptor: Data? = nil, factory: @escaping Factory) {
        self.width = width
        self.height = height
        self.defaultFPS = defaultFPS
        self.addressKey = addressKey
        self.defaultAddress = defaultAddress
        self.frameRateKey = frameRateKey
        self.requiresInstrumentWiFi = requiresInstrumentWiFi
        self.webMode = webMode
        self.touchDescriptor = touchDescriptor
        self.factory = factory
    }
}
