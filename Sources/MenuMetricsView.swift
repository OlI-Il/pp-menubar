import AppKit

/// Minimalist, layer-backed CPU & storage metrics panel embedded in NSMenuItem.
@MainActor
final class MenuMetricsView: NSView {
    private static let panelWidth: CGFloat = 204
    private static let panelHeight: CGFloat = 68
    private static let horizontalPadding: CGFloat = 14
    private static let rowHeight: CGFloat = 24

    private let cpuRow = MetricRowView(title: "CPU")
    private let storageRow = MetricRowView(title: "存储")

    private var lastCPUPercent: Int = -1
    private var lastStorage: StorageReading?

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.panelWidth, height: Self.panelHeight)
    }

    override init(frame frameRect: NSRect) {
        let initialFrame = frameRect.size == .zero
            ? NSRect(x: 0, y: 0, width: Self.panelWidth, height: Self.panelHeight)
            : frameRect
        super.init(frame: initialFrame)
        wantsLayer = true
        addSubview(cpuRow)
        addSubview(storageRow)
        layoutRows()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        layoutRows()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        cpuRow.refreshColors()
        storageRow.refreshColors()
    }

    func updateCPU(_ cpuUsage: Double, animated: Bool) {
        let clampedCPU = cpuUsage.unitClamped
        let cpuPercent = Int((clampedCPU * 100).rounded())
        if cpuPercent != lastCPUPercent || !animated {
            lastCPUPercent = cpuPercent
            cpuRow.update(
                ratio: clampedCPU,
                primaryText: "\(cpuPercent)%",
                secondaryText: nil,
                fillColor: Self.cpuColor(for: clampedCPU),
                animated: animated
            )
        }
    }

    func updateStorage(_ reading: StorageReading, animated: Bool) {
        guard reading != lastStorage || !animated else { return }
        lastStorage = reading
        switch reading {
        case .available(let storage):
            storageRow.update(
                ratio: storage.usedRatio,
                primaryText: storage.primaryText,
                secondaryText: storage.secondaryText,
                fillColor: Self.storageColor(for: storage.usedRatio),
                animated: animated
            )
        case .loading, .unavailable:
            storageRow.update(
                ratio: 0,
                primaryText: reading == .loading ? "读取中…" : "无法读取",
                secondaryText: nil,
                fillColor: .clear,
                animated: false
            )
        }
    }

    private func layoutRows() {
        let rowWidth = max(0, bounds.width - Self.horizontalPadding * 2)
        let spacing: CGFloat = 8
        let totalContentHeight = Self.rowHeight * 2 + spacing
        let bottomY = (bounds.height - totalContentHeight) / 2
        storageRow.frame = NSRect(x: Self.horizontalPadding, y: bottomY, width: rowWidth, height: Self.rowHeight)
        cpuRow.frame = NSRect(x: Self.horizontalPadding, y: bottomY + Self.rowHeight + spacing, width: rowWidth, height: Self.rowHeight)
    }

    private static func cpuColor(for ratio: Double) -> NSColor {
        if ratio >= 0.80 { return .systemRed }
        if ratio >= 0.50 { return .systemOrange }
        return .systemGreen
    }

    private static func storageColor(for ratio: Double) -> NSColor {
        if ratio >= 0.92 { return .systemRed }
        if ratio >= 0.80 { return .systemOrange }
        return .systemGreen
    }
}

@MainActor
private final class MetricRowView: NSView {
    private let titleLabel: NSTextField
    private let valueLabel: NSTextField
    private let trackView = NSView()
    private let fillLayer = CALayer()

    private var currentRatio: Double = 0
    private var currentFillColor: NSColor = .systemGreen

    init(title: String) {
        self.titleLabel = Self.makeLabel(title, alignment: .left, font: .systemFont(ofSize: 12, weight: .medium))
        self.valueLabel = Self.makeLabel("—", alignment: .right, font: .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular))
        super.init(frame: .zero)

        trackView.wantsLayer = true
        trackView.layer?.cornerRadius = 2
        trackView.layer?.masksToBounds = true

        fillLayer.cornerRadius = 2
        fillLayer.anchorPoint = CGPoint(x: 0, y: 0.5)
        trackView.layer?.addSublayer(fillLayer)

        addSubview(titleLabel)
        addSubview(trackView)
        addSubview(valueLabel)
        refreshColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let barHeight: CGFloat = 4
        let textHeight: CGFloat = 16
        let labelWidth: CGFloat = 40
        let textY = bounds.height - textHeight

        titleLabel.frame = NSRect(x: 0, y: textY, width: labelWidth, height: textHeight)
        valueLabel.frame = NSRect(x: labelWidth + 8, y: textY, width: max(0, bounds.width - labelWidth - 8), height: textHeight)

        let barWidth = max(0, bounds.width)
        trackView.frame = NSRect(x: 0, y: 0, width: barWidth, height: barHeight)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fillLayer.position = CGPoint(x: 0, y: barHeight / 2)
        fillLayer.bounds = CGRect(x: 0, y: 0, width: barWidth * currentRatio, height: barHeight)
        CATransaction.commit()
    }

    func update(ratio: Double, primaryText: String, secondaryText: String?, fillColor: NSColor, animated: Bool) {
        let clamped = ratio.unitClamped
        currentRatio = clamped
        currentFillColor = fillColor

        valueLabel.attributedStringValue = makeValueAttributedText(
            primaryText: primaryText,
            secondaryText: secondaryText
        )
        applyFill(ratio: clamped, fillColor: fillColor, animated: animated)
    }

    private func makeValueAttributedText(primaryText: String, secondaryText: String?) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .right
        let text = NSMutableAttributedString(
            string: primaryText,
            attributes: [
                .font: font,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraphStyle
            ]
        )
        if let secondaryText {
            text.append(NSAttributedString(
                string: secondaryText,
                attributes: [
                    .font: font,
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: paragraphStyle
                ]
            ))
        }
        return text
    }

    private func applyFill(ratio: Double, fillColor: NSColor, animated: Bool) {
        let targetWidth = trackView.bounds.width * ratio
        let barHeight = trackView.bounds.height

        effectiveAppearance.performAsCurrentDrawingAppearance {
            let cgColor = fillColor.cgColor
            CATransaction.begin()
            if animated {
                CATransaction.setAnimationDuration(0.32)
                CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            } else {
                CATransaction.setDisableActions(true)
            }
            fillLayer.backgroundColor = cgColor
            fillLayer.bounds = CGRect(x: 0, y: 0, width: targetWidth, height: barHeight)
            CATransaction.commit()
        }
    }

    func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            trackView.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
            fillLayer.backgroundColor = currentFillColor.cgColor
        }
    }

    private static func makeLabel(_ text: String, alignment: NSTextAlignment, font: NSFont) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.alignment = alignment
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        return label
    }
}
