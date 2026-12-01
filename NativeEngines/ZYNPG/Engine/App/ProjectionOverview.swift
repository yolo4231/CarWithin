public struct ProjectionOverview: Equatable {
    public let target: String
    public let layout: String
    public let frameRate: String
    public let wifiPreset: String
    public let secondaryMap: String
    public let telemetry: String
    public let automation: String

    public init(target: String, layout: String, frameRate: String, wifiPreset: String,
                secondaryMap: String, telemetry: String, automation: String) {
        self.target = target
        self.layout = layout
        self.frameRate = frameRate
        self.wifiPreset = wifiPreset
        self.secondaryMap = secondaryMap
        self.telemetry = telemetry
        self.automation = automation
    }
}
