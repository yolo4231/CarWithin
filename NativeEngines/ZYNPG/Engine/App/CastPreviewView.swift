import UIKit

@MainActor
public final class CastPreviewView: UIStackView {
    public static let surfaceColor = UIColor(red: 0.09, green: 0.13, blue: 0.19, alpha: 1)
    public static let accentColor = UIColor(red: 0.33, green: 0.67, blue: 1, alpha: 1)

    private let model = UILabel()
    private let status = UILabel()
    private let details = UILabel()
    private let frameRate = UILabel()

    public init(previewTitle: String = "CarPlay", previewCaption: String = "仪表画面预览",
                symbol: String = "location.north.line.fill") {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 12
        backgroundColor = Self.surfaceColor
        layer.cornerRadius = 24
        layer.cornerCurve = .continuous
        isLayoutMarginsRelativeArrangement = true
        directionalLayoutMargins = .init(top: 16, leading: 16, bottom: 16, trailing: 16)

        model.font = .preferredFont(forTextStyle: .headline)
        model.textColor = .white
        model.numberOfLines = 0
        status.font = .preferredFont(forTextStyle: .caption1)
        status.textAlignment = .right
        status.setContentCompressionResistancePriority(.required, for: .horizontal)
        let header = UIStackView(arrangedSubviews: [model, status])
        header.spacing = 10
        header.alignment = .center
        addArrangedSubview(header)

        let glass = PreviewMapView()
        glass.backgroundColor = UIColor(red: 0.12, green: 0.18, blue: 0.25, alpha: 1)
        glass.layer.cornerRadius = 15
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.heightAnchor.constraint(greaterThanOrEqualToConstant: 94).isActive = true
        let route = UIImageView(image: UIImage(systemName: symbol) ?? UIImage(systemName: "arrow.up.circle.fill"))
        route.contentMode = .scaleAspectFit
        route.tintColor = Self.accentColor
        route.widthAnchor.constraint(equalToConstant: 54).isActive = true
        let titleLabel = UILabel()
        titleLabel.text = previewTitle
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 0
        titleLabel.font = .preferredFont(forTextStyle: .title2)
        let captionLabel = UILabel()
        captionLabel.text = previewCaption
        captionLabel.textColor = UIColor(white: 0.76, alpha: 1)
        captionLabel.numberOfLines = 0
        captionLabel.font = .preferredFont(forTextStyle: .caption1)
        let copy = UIStackView(arrangedSubviews: [titleLabel, captionLabel])
        copy.axis = .vertical
        copy.spacing = 4
        let graphic = UIStackView(arrangedSubviews: [route, copy, UIView()])
        graphic.alignment = .center
        graphic.spacing = 18
        graphic.translatesAutoresizingMaskIntoConstraints = false
        glass.addSubview(graphic)
        NSLayoutConstraint.activate([
            graphic.leadingAnchor.constraint(equalTo: glass.leadingAnchor, constant: 18),
            graphic.trailingAnchor.constraint(equalTo: glass.trailingAnchor, constant: -18),
            graphic.topAnchor.constraint(greaterThanOrEqualTo: glass.topAnchor, constant: 8),
            graphic.bottomAnchor.constraint(lessThanOrEqualTo: glass.bottomAnchor, constant: -8),
            graphic.centerYAnchor.constraint(equalTo: glass.centerYAnchor)
        ])
        addArrangedSubview(glass)

        for label in [details, frameRate] {
            label.font = .preferredFont(forTextStyle: .caption1)
            label.textColor = UIColor(white: 0.83, alpha: 1)
            label.numberOfLines = 0
        }
        frameRate.textAlignment = .right
        let footer = UIStackView(arrangedSubviews: [details, frameRate])
        footer.distribution = .fillEqually
        footer.spacing = 8
        addArrangedSubview(footer)
        for label in [model, status, details, frameRate, titleLabel, captionLabel] {
            label.adjustsFontForContentSizeCategory = true
        }
    }

    public required init(coder: NSCoder) {
        fatalError("CastPreviewView is created in code")
    }

    public func update(model name: String, state: String, active: Bool, details text: String, fps: String) {
        model.text = name
        status.text = state.isEmpty ? nil : "• \(state)"
        status.textColor = active ? UIColor(red: 0.44, green: 0.91, blue: 0.68, alpha: 1) : UIColor(white: 0.8, alpha: 1)
        details.text = text
        frameRate.text = fps
        frameRate.isHidden = fps.isEmpty
    }
}

@MainActor
public final class CastStepsView: UIStackView {
    private let labels = (0..<3).map { _ in UILabel() }

    public init() {
        super.init(frame: .zero)
        spacing = 6
        distribution = .fillEqually
        for (title, label) in zip(["网络", "本机 CarPlay", "输出"], labels) {
            let caption = UILabel()
            caption.text = title
            caption.font = .preferredFont(forTextStyle: .caption1)
            caption.textAlignment = .center
            caption.adjustsFontForContentSizeCategory = true
            caption.numberOfLines = 0
            label.font = .preferredFont(forTextStyle: .caption2)
            label.textAlignment = .center
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            let item = UIStackView(arrangedSubviews: [caption, label])
            item.axis = .vertical
            item.spacing = 4
            item.isLayoutMarginsRelativeArrangement = true
            item.directionalLayoutMargins = .init(top: 9, leading: 4, bottom: 9, trailing: 4)
            item.backgroundColor = .secondarySystemGroupedBackground
            item.layer.cornerRadius = 11
            addArrangedSubview(item)
        }
    }

    public required init(coder: NSCoder) {
        fatalError("CastStepsView is created in code")
    }

    public func update(network: String, carPlay: String, output: String) {
        for (label, value) in zip(labels, [network, carPlay, output]) {
            label.text = value
            label.textColor = .secondaryLabel
        }
    }
}

@MainActor
private final class PreviewMapView: UIView {
    override func draw(_ rect: CGRect) {
        let roads = UIBezierPath()
        for offset in stride(from: -rect.height, through: rect.width, by: 24) {
            roads.move(to: CGPoint(x: offset, y: rect.maxY))
            roads.addLine(to: CGPoint(x: offset + rect.height * 0.7, y: rect.minY))
        }
        for offset in stride(from: -rect.width * 0.35, through: rect.height, by: 21) {
            roads.move(to: CGPoint(x: rect.minX, y: offset))
            roads.addLine(to: CGPoint(x: rect.maxX, y: offset + rect.width * 0.35))
        }
        roads.lineWidth = 0.8
        UIColor.white.withAlphaComponent(0.10).setStroke()
        roads.stroke()
    }
}
