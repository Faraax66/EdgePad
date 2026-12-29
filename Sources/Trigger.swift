import CoreGraphics
import Foundation

enum Trigger: String, CaseIterable, Identifiable {
    case control, option, rightCommand, rightOption, fn, rightCommandOption, controlOption
    var id: Self { self }

    static var flags: CGEventFlags = []   // latest modifier state from the event tap
    static var numpad: Trigger { saved("numpadTrigger", .control) }
    static var sliders: Trigger { saved("sliderTrigger", .option) }

    private static func saved(_ key: String, _ fallback: Trigger) -> Trigger {
        Trigger(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? fallback
    }

    var name: String {
        switch self {
        case .control: "Control"
        case .option: "Option"
        case .rightCommand: "Right ⌘"
        case .rightOption: "Right Option"
        case .fn: "Fn"
        case .rightCommandOption: "Right ⌘ + Right Option"
        case .controlOption: "Control + Option"
        }
    }

    private var uses: CGEventFlags {
        switch self {
        case .control: .maskControl
        case .option, .rightOption: .maskAlternate
        case .rightCommand: .maskCommand
        case .fn: .maskSecondaryFn
        case .rightCommandOption: [.maskCommand, .maskAlternate]
        case .controlOption: [.maskControl, .maskAlternate]
        }
    }

    // Hardware bits for the right-hand keys (and their left-hand twins).
    private var right: UInt64 {
        switch self {
        case .rightCommand: 0x10
        case .rightOption: 0x40
        case .rightCommandOption: 0x50
        default: 0
        }
    }

    func overlaps(_ other: Trigger) -> Bool { !uses.intersection(other.uses).isEmpty }

    func isHeld(_ f: CGEventFlags) -> Bool {
        f.contains(uses) && f.rawValue & right == right
    }

    /// Is any other modifier down as well?
    func hasExtras(_ f: CGEventFlags, allowShift: Bool = false) -> Bool {
        var others: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]
        if !allowShift { others.insert(.maskShift) }
        let left = (right & 0x10 != 0 ? 0x08 : 0) | (right & 0x40 != 0 ? 0x20 : 0) as UInt64
        return !f.intersection(others).subtracting(uses).isEmpty || f.rawValue & left != 0
    }
}