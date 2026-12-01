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
