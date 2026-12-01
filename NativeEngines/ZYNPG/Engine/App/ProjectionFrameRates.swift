public enum ProjectionFrameRates {
    public static let choices = [0] + Array(stride(from: 15, through: 60, by: 5))
    public static let titles = choices.map { $0 == 0 ? "自动" : "\($0) FPS" }

    public static func index(for fps: Int) -> Int {
        choices.firstIndex(of: fps) ?? 0
    }

    public static func value(at index: Int) -> Int {
        choices.indices.contains(index) ? choices[index] : 0
    }
}
