import AppKit

/// A chip above a tool's field: a quiet prefix and a value. Tip's anchors
/// read `Near Antazida ×`; a surface opened from a selection in another tool
/// reads `↩ Tip · medicine de name magen` (the origin, no ×). The × appears
/// only when `onRemove` is set; a click elsewhere calls `onPress`.
@MainActor
public final class OmniLabelledChip: NSView {
    public static let height: CGFloat = 26
    private static let font = NSFont.systemFont(ofSize: 13)
    private static let leading: CGFloat = 10
    private static let iconSize: CGFloat = 14
    private static let removeSize: CGFloat = 20

    public var prefix: String { didSet { changed() } }
    public var value: String { didSet { changed() } }
    /// Between prefix and value: a space for `Near Antazida`, ` · ` for an origin.
    public var separator: String { didSet { changed() } }
    public var symbolName: String? { didSet { changed() } }
    public var onRemove: (() -> Void)? { didSet { changed() } }
    public var onPress: (() -> Void)?
    public var removeLabel = "Remove"

    public init(prefix: String = "", value: String = "", symbolName: String? = nil, separator: String = " ") {
        self.prefix = prefix
        self.value = value
        self.separator = separator
        self.symbolName = symbolName
        super.init(frame: NSRect(x: 0, y: 0, width: 1, height: Self.height))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        changed()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override var allowsVibrancy: Bool { false }

    /// The chip's text as drawn: the prefix quieter than the value.
    public var attributedLabel: NSAttributedString {
        let text = NSMutableAttributedString()
        if !prefix.isEmpty {
            text.append(NSAttributedString(string: prefix + separator, attributes: [
                .font: Self.font, .foregroundColor: OmniFrostedStyle.ink.withAlphaComponent(0.55)]))
        }
        text.append(NSAttributedString(string: value, attributes: [
            .font: Self.font, .foregroundColor: OmniFrostedStyle.ink.withAlphaComponent(0.85)]))
        return text
    }

    private var iconWidth: CGFloat { symbolName == nil ? 0 : Self.iconSize + 6 }
    private var trailing: CGFloat { onRemove == nil ? Self.leading : 6 + Self.removeSize + 4 }

    public var fittingWidth: CGFloat {
        Self.leading + iconWidth + ceil(attributedLabel.size().width) + trailing
    }

    var removeFrame: NSRect? {
        guard onRemove != nil else { return nil }
        return NSRect(x: bounds.maxX - 6 - Self.removeSize, y: (bounds.height - Self.removeSize) / 2,
                      width: Self.removeSize, height: Self.removeSize)
    }

    private func changed() {
        needsDisplay = true
        let label = [prefix, value].filter { !$0.isEmpty }.joined(separator: separator)
        setAccessibilityLabel(onRemove == nil ? label : "\(label). \(removeLabel)")
        toolTip = onRemove == nil ? nil : removeLabel
    }

    public override func draw(_ dirtyRect: NSRect) {
        let pill = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        OmniFrostedStyle.controlFill.setFill()
        pill.fill()
        var x = Self.leading
        if let symbolName, let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
                .applying(.init(paletteColors: [OmniFrostedStyle.ink.withAlphaComponent(0.85)]))) {
            let size = symbol.size
            symbol.draw(in: NSRect(x: x + (Self.iconSize - size.width) / 2, y: (bounds.height - size.height) / 2,
                                   width: size.width, height: size.height))
            x += iconWidth
        }
        let label = attributedLabel
        let size = label.size()
        label.draw(with: NSRect(x: x, y: (bounds.height - size.height) / 2, width: max(0, bounds.width - x - trailing), height: size.height),
                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        if let removeFrame {
            let cross = NSBezierPath()
            let inset = removeFrame.insetBy(dx: 6.5, dy: 6.5)
            cross.move(to: NSPoint(x: inset.minX, y: inset.minY))
            cross.line(to: NSPoint(x: inset.maxX, y: inset.maxY))
            cross.move(to: NSPoint(x: inset.minX, y: inset.maxY))
            cross.line(to: NSPoint(x: inset.maxX, y: inset.minY))
            cross.lineWidth = 1.6
            cross.lineCapStyle = .round
            OmniFrostedStyle.ink.withAlphaComponent(0.6).setStroke()
            cross.stroke()
        }
    }

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let removeFrame, removeFrame.insetBy(dx: -4, dy: -4).contains(point) {
            onRemove?()
        } else {
            onPress?()
        }
    }

    public override func accessibilityPerformPress() -> Bool {
        if let onRemove { onRemove(); return true }
        if let onPress { onPress(); return true }
        return false
    }
}
