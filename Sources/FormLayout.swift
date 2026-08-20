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
///
/// ## How many decimal places
///
/// About three significant figures of the slider's *range*, which keeps the
/// finest step the knob can reach at roughly a thousandth of what it covers.
/// A range in the hundreds shows whole numbers, in the tens one place, around
/// one two places, under one three. That is the rule; before it there was none,
/// and Sync jitter showed four places beside Static showing two in the same
/// group of the same window.
///
/// Two settings are deliberately finer than the rule, both because their useful
/// values live in the first hundredth of their range and the rule would round
/// the interesting part away: **Sync jitter** at four places and **Approach
/// speed** at three. The four fade timers go the other way, staying at one
/// place over a range of minutes, because a tenth of a second is finer than
/// anyone needs a fade timed to and whole seconds is coarser than it reads.
///
/// None of it constrains what can be *set*: the box takes any number typed into
/// it, so a value finer than the display is reachable everywhere.
final class ValueSlider: NSObject {

    let slider: NSSlider
    let field: NSTextField
    /// The name at the left of the row, so the whole row can be dimmed as one.
    var rowLabel: NSTextField?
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

    /// Whether this setting is doing anything at the moment.
    ///
    /// Dims the row rather than switching it off. See `FormLayout.dimmed`: the
    /// point of the greying is to say "this is not reaching the picture right
    /// now", and taking the control away as well answers a question nobody
    /// asked — a look is something you assemble and then reveal, so the
    /// controls have to keep working while they are still irrelevant.
    var isInUse: Bool {
        get { slider.alphaValue > FormLayout.dimmed }
        set {
            let alpha = newValue ? 1 : FormLayout.dimmed
            slider.alphaValue = alpha
            field.alphaValue = alpha
            rowLabel?.alphaValue = alpha
        }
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

    /// How far down a row is taken when the setting is not reaching the
    /// picture. Enough to read as inactive at a glance, not so far that the
    /// number in the box cannot be read and changed.
    static let dimmed: CGFloat = 0.4

    /// Which label belongs to which control, so a row dims as one thing.
    ///
    /// Shared between a window's columns — `column(offsetBy:)` hands the same
    /// registry on — because a window dims rows from one `reload()` without
    /// caring which column the control was placed through.
    private final class LabelRegistry {
        var labels: [ObjectIdentifier: NSTextField] = [:]
    }

    let content: NSView
    private(set) var y: CGFloat
    private let target: AnyObject
    private let action: Selector
    private let onSlider: (String, String) -> Void
    private let originX: CGFloat
    private let registry: LabelRegistry

    var labelX: CGFloat { originX + 20 }
    let labelWidth: CGFloat = 150
    var controlX: CGFloat { originX + 180 }
    let controlWidth: CGFloat = 340

    init(width: CGFloat, height: CGFloat, target: AnyObject, action: Selector,
         onSlider: @escaping (String, String) -> Void) {
        content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        y = height - 40
        originX = 0
        registry = LabelRegistry()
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
        FormLayout(sharing: content, originX: originX + dx, registry: registry,
                   target: target, action: action, onSlider: onSlider)
    }

    private init(sharing view: NSView, originX: CGFloat, registry: LabelRegistry,
                 target: AnyObject,
                 action: Selector, onSlider: @escaping (String, String) -> Void) {
        content = view
        y = view.frame.height - 40
        self.originX = originX
        self.registry = registry
        self.target = target
        self.action = action
        self.onSlider = onSlider
    }

    /// Marks a row as doing nothing at the moment.
    ///
    /// Dims it — the control, its label, and the box beside it if it has one —
    /// and leaves every one of them working. See `ValueSlider.isInUse` for why
    /// the two are separate.
    func inUse(_ control: NSControl, _ inUse: Bool) {
        let alpha = inUse ? 1 : FormLayout.dimmed
        control.alphaValue = alpha
        registry.labels[ObjectIdentifier(control)]?.alphaValue = alpha
    }

    func inUse(_ controls: [NSControl], _ inUse: Bool) {
        for control in controls { self.inUse(control, inUse) }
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

    @discardableResult
    func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.alignment = .right
        field.frame = NSRect(x: labelX, y: y, width: labelWidth, height: 20)
        content.addSubview(field)
        return field
    }

    /// Ties a label to the control it names, so `inUse` can dim both.
    private func remember(_ label: NSTextField, for control: NSControl) {
        registry.labels[ObjectIdentifier(control)] = label
    }

    func gap(_ amount: CGFloat = 8) { y -= amount }

    func popup(_ title: String, _ items: [String], _ identifier: String) -> NSPopUpButton {
        let name = label(title)
        let p = NSPopUpButton(frame: NSRect(x: controlX, y: y - 3, width: 180, height: 26))
        remember(name, for: p)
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
        let name = label(title)
        let s = ValueSlider(key: key, min: min, max: max, decimals: decimals,
                            reversed: reversed, onChange: onSlider)
        s.rowLabel = name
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

    /// A word of grey beside a control, on the control's own row.
    ///
    /// Positioned from the control's frame rather than from the cursor, which
    /// has already moved on by the time this is called — the alternative was
    /// making every builder return its row, to say one thing about one field.
    @discardableResult
    func trailingNote(_ text: String, after control: NSControl) -> NSTextField {
        let note = NSTextField(labelWithString: text)
        note.font = .systemFont(ofSize: 11)
        note.textColor = .tertiaryLabelColor
        note.sizeToFit()
        note.frame = NSRect(x: control.frame.maxX + 8,
                            y: control.frame.minY + 3,
                            width: max(note.frame.width, 120), height: 16)
        content.addSubview(note)
        return note
    }

    func numberField(_ title: String, _ identifier: String) -> NSTextField {
        let name = label(title)
        let field = NSTextField(frame: NSRect(x: controlX, y: y - 3, width: 80, height: 24))
        remember(name, for: field)
        field.identifier = .init(identifier)
        field.target = target
        field.action = action
        content.addSubview(field)
        y -= 30
        return field
    }
}
