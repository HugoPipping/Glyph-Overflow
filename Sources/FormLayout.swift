import AppKit

/// A slider with its value in a box beside it, which can also be typed into.
///
/// The box is editable rather than a read-out, and deliberately accepts values
/// outside the slider's range: the slider is a convenience for finding a value
/// by feel, not a statement about what is allowed. Type 40 into a control that
/// only slides to 8 and the 40 is kept — the knob simply pins itself.
///
/// The two halves are one control as far as the rest of the panel is concerned:
/// whichever the user touches, `onChange` gets the same number and the other
/// half catches up.
final class ValueSlider: NSObject {

    let slider: NSSlider
    let field: NSTextField
    let key: String
    let decimals: Int
    private let onChange: (String, String) -> Void
    private let lo: Double
    private let hi: Double
    /// Knob to the left is the *high* value.
    ///
    /// For a distance, low and high are near and far, and which of those
    /// belongs on the left is a question about the thing being described, not
    /// about the number. The stored value is untouched either way: only where
    /// the knob sits changes, so links and presets are unaffected.
    private let reversed: Bool

    init(key: String, min: Double, max: Double, decimals: Int = 2,
         reversed: Bool = false,
         onChange: @escaping (String, String) -> Void) {
        self.key = key
        self.decimals = decimals
        self.onChange = onChange
        self.lo = min
        self.hi = max
        self.reversed = reversed
        slider = NSSlider(value: min, minValue: min, maxValue: max,
                          target: nil, action: nil)
        slider.identifier = .init(key)
        // So the panel's tests can tell which way a knob reads. They drag every
        // slider in the app and check that what comes back is what was asked
        // for, and without this a reversed one would be checked against the
        // wrong number — loosely enough to pass while being quite wrong.
        slider.tag = reversed ? ValueSlider.reversedTag : 0
        field = NSTextField(string: "")
        field.identifier = .init("value-\(key)")
        field.alignment = .right
        field.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        field.isEditable = true
        field.isBordered = true
        field.bezelStyle = .roundedBezel
        field.toolTip = "Type an exact value. Values outside the slider's range are allowed."
        super.init()
        slider.target = self
        slider.action = #selector(slid(_:))
        field.target = self
        field.action = #selector(typed(_:))
    }

    /// Places both halves on one row and returns the height used.
    @discardableResult
    func place(in view: NSView, x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        slider.frame = NSRect(x: x, y: y - 2, width: width - 78, height: 22)
        field.frame = NSRect(x: x + width - 68, y: y - 3, width: 62, height: 22)
        view.addSubview(slider)
        view.addSubview(field)
        return 30
    }

    /// The knob's position for a value, and back again. Its own inverse.
    private func flipped(_ value: Double) -> Double {
        reversed ? lo + hi - value : value
    }

    var value: Double {
        get { flipped(slider.doubleValue) }
        set {
            slider.doubleValue = flipped(newValue)
            field.stringValue = ValueSlider.format(newValue, decimals: decimals)
        }
    }

    var isEnabled: Bool {
        get { slider.isEnabled }
        set { slider.isEnabled = newValue; field.isEnabled = newValue }
    }

    var toolTip: String? {
        get { slider.toolTip }
        set { slider.toolTip = newValue }
    }

    @objc private func slid(_ sender: NSSlider) {
        field.stringValue = ValueSlider.format(flipped(sender.doubleValue), decimals: decimals)
        onChange(key, field.stringValue)
    }

    @objc private func typed(_ sender: NSTextField) {
        guard let asked = ConfigParams.jsParseFloat(sender.stringValue) else {
            // Unparseable: put the current value back rather than storing junk.
            sender.stringValue = ValueSlider.format(slider.doubleValue, decimals: decimals)
            return
        }
        slider.doubleValue = flipped(asked)   // NSSlider pins to its own range
        sender.stringValue = ValueSlider.format(asked, decimals: decimals)
        // What was typed, not what the knob could reach: the box is allowed to
        // hold values outside the slider's range, and rounding it back to the
        // knob's position would throw away exactly what was being asked for.
        onChange(key, ValueSlider.format(asked, decimals: decimals))
    }

    /// Marks a slider whose left end is its high value. See `reversed`.
    static let reversedTag = 7

    static func format(_ value: Double, decimals: Int) -> String {
        decimals <= 0 ? String(Int(value.rounded()))
                      : String(format: "%.\(decimals)f", value)
    }
}

/// Lays a settings window out top to bottom.
///
/// Every one of these windows is the same shape — a right-aligned label, a
/// control, one row after another — so the arithmetic lives here rather than
/// four times over. It keeps a cursor and moves it down; nothing else.
final class FormLayout {

    let content: NSView
    private(set) var y: CGFloat
    private let target: AnyObject
    private let action: Selector
    private let onSlider: (String, String) -> Void
    private let originX: CGFloat

    var labelX: CGFloat { originX + 20 }
    let labelWidth: CGFloat = 150
    var controlX: CGFloat { originX + 180 }
    let controlWidth: CGFloat = 340

    init(width: CGFloat, height: CGFloat, target: AnyObject, action: Selector,
         onSlider: @escaping (String, String) -> Void) {
        content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        y = height - 40
        originX = 0
        self.target = target
        self.action = action
        self.onSlider = onSlider
    }

    /// A second column in the same window, starting again from the top.
    ///
    /// One window had grown past the height of the screen it was meant to be
    /// configured on. Everything here is measured from `originX`, so a column
    /// is the same arithmetic shifted sideways and sharing the content view —
    /// controls placed through either one land in the same window and are found
    /// by the same checks.
    func column(offsetBy dx: CGFloat) -> FormLayout {
        FormLayout(sharing: content, originX: originX + dx,
                   target: target, action: action, onSlider: onSlider)
    }

    private init(sharing view: NSView, originX: CGFloat, target: AnyObject,
                 action: Selector, onSlider: @escaping (String, String) -> Void) {
        content = view
        y = view.frame.height - 40
        self.originX = originX
        self.target = target
        self.action = action
        self.onSlider = onSlider
    }

    func heading(_ text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 13)
        label.frame = NSRect(x: labelX, y: y, width: 400, height: 20)
        content.addSubview(label)
        y -= 28
    }

    /// A heading with its own switch on the same row.
    ///
    /// On the heading's row rather than below it because a group switch that
    /// costs a row of its own is a row the window does not have, and because
    /// the thing it turns off is exactly the thing the heading names.
    func heading(_ text: String, check title: String, _ identifier: String) -> NSButton {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 13)
        label.frame = NSRect(x: labelX, y: y, width: 300, height: 20)
        content.addSubview(label)

        let button = NSButton(checkboxWithTitle: title, target: target, action: action)
        button.identifier = .init(identifier)
        button.frame = NSRect(x: controlX + 160, y: y - 2, width: 180, height: 22)
        content.addSubview(button)
        y -= 28
        return button
    }

    /// A line of small grey explanation. Returned so it can be one that changes
    /// — several notes say something only in a particular mode.
    @discardableResult
    func note(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 10)
        label.textColor = .tertiaryLabelColor
        label.frame = NSRect(x: labelX, y: y, width: 500, height: 14)
        content.addSubview(label)
        y -= 20
        return label
    }

    func label(_ text: String) {
        let field = NSTextField(labelWithString: text)
        field.alignment = .right
        field.frame = NSRect(x: labelX, y: y, width: labelWidth, height: 20)
        content.addSubview(field)
    }

    func gap(_ amount: CGFloat = 8) { y -= amount }

    func popup(_ title: String, _ items: [String], _ identifier: String) -> NSPopUpButton {
        label(title)
        let p = NSPopUpButton(frame: NSRect(x: controlX, y: y - 3, width: 180, height: 26))
        p.addItems(withTitles: items)
        p.target = target
        p.action = action
        p.identifier = .init(identifier)
        content.addSubview(p)
        y -= 32
        return p
    }

    func check(_ title: String, _ identifier: String, width: CGFloat = 180,
               sameRow: Bool = false, offset: CGFloat = 0) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: target, action: action)
        button.identifier = .init(identifier)
        button.frame = NSRect(x: controlX + offset, y: y, width: width, height: 22)
        content.addSubview(button)
        if !sameRow { y -= 26 }
        return button
    }

    func slider(_ title: String, _ key: String,
                min: Double, max: Double, decimals: Int = 2,
                reversed: Bool = false) -> ValueSlider {
        label(title)
        let s = ValueSlider(key: key, min: min, max: max, decimals: decimals,
                            reversed: reversed, onChange: onSlider)
        y -= s.place(in: content, x: controlX, y: y, width: controlWidth)
        return s
    }

    /// Push buttons on one row, in the control column.
    func buttons(_ titles: [(title: String, identifier: String)]) -> [NSButton] {
        let width = (controlWidth - CGFloat(titles.count - 1) * 8) / CGFloat(titles.count)
        let made = titles.enumerated().map { index, each -> NSButton in
            let button = NSButton(title: each.title, target: target, action: action)
            button.frame = NSRect(x: controlX + CGFloat(index) * (width + 8), y: y - 4,
                                  width: width, height: 26)
            button.bezelStyle = .rounded
            button.identifier = .init(each.identifier)
            content.addSubview(button)
            return button
        }
        y -= 32
        return made
    }

    func numberField(_ title: String, _ identifier: String) -> NSTextField {
        label(title)
        let field = NSTextField(frame: NSRect(x: controlX, y: y - 3, width: 80, height: 24))
        field.identifier = .init(identifier)
        field.target = target
        field.action = action
        content.addSubview(field)
        y -= 30
        return field
    }
}
