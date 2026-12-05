import AppKit
import ApplicationServices
import Carbon.HIToolbox

// Read the current text selection from the frontmost macOS application.
// AX-first (clipboard-silent), with a ⌘C fallback only when Accessibility is blind.
// The host process must be Accessibility-trusted (AXIsProcessTrusted()) for either path.
//
// Library has no stdout/stderr I/O. Callers handle presentation.

public enum GrabSelect {

    public static let version = "1.0.0"

    public enum FocusedSelection: Equatable, Sendable {
        case text(String)
        case empty
        case unsupported
    }

    public enum Source: String, Equatable, Sendable {
        case selection
        case clipboard
        case none
    }

    public enum Method: String, Equatable, Sendable {
        case ax
        case cmdC = "cmd-c"
        case clipboard
        case none
    }

    public struct Result: Equatable, Sendable {
        public var text: String
        public var source: Source
        public var method: Method
        public var app: String
        public var bundleID: String
        public var isTrusted: Bool

        public init(
            text: String,
            source: Source,
            method: Method,
            app: String,
            bundleID: String,
            isTrusted: Bool
        ) {
            self.text = text
            self.source = source
            self.method = method
            self.app = app
            self.bundleID = bundleID
            self.isTrusted = isTrusted
        }

        public var jsonObject: [String: String] {
            [
                "text": text,
                "source": source.rawValue,
                "method": method.rawValue,
                "app": app,
                "bundle_id": bundleID,
            ]
        }
    }

    /// The user's current selection, or nil if nothing is selected / it can't be read.
    /// Strict semantics: never returns the existing clipboard. Call BEFORE activating your own app.
    @MainActor
    public static func current() -> String? {
        let r = grab(strict: true, axOnly: false)
        return r.source == .selection ? r.text : nil
    }

    /// AX-first, then optional ⌘C fallback, then optional clipboard fallback.
    /// Snapshots the frontmost application before any synthesized ⌘C. Does not print.
    @MainActor
    public static func grab(strict: Bool, axOnly: Bool) -> Result {
        let front = NSWorkspace.shared.frontmostApplication
        let app = front?.localizedName ?? ""
        let bundleID = front?.bundleIdentifier ?? ""
        let trusted = AXIsProcessTrusted()
        let clipboard = NSPasteboard.general.string(forType: .string)

        var fresh: String?
        var freshMethod = Method.none
        switch focusedSelection() {
        case .text(let s):
            fresh = s
            freshMethod = .ax
        case .empty:
            break
        case .unsupported:
            if !axOnly, let s = copiedSelection() {
                fresh = s
                freshMethod = .cmdC
            }
        }

        let picked = resolve(fresh: fresh, clipboard: clipboard, strict: strict)
        let method: Method
        switch picked.source {
        case .selection: method = freshMethod
        case .clipboard: method = .clipboard
        case .none: method = .none
        }
        return Result(
            text: picked.text,
            source: picked.source,
            method: method,
            app: app,
            bundleID: bundleID,
            isTrusted: trusted
        )
    }

    /// Strict/non-strict resolution. `fresh` is a just-grabbed selection (AX or ⌘C); nil means none.
    public static func resolve(
        fresh: String?,
        clipboard: String?,
        strict: Bool
    ) -> (text: String, source: Source) {
        if let fresh, !fresh.isEmpty {
            return (fresh, .selection)
        }
        if !strict, let clipboard, !clipboard.isEmpty {
            return (clipboard, .clipboard)
        }
        return ("", .none)
    }

    // MARK: AX path — instant, never touches the clipboard

    // Lying-empty: Electron and terminal apps sometimes return kAXSelectedText=""
    // with .success on a focused element that is not a text field — which looks
    // like .empty, causing the ⌘C probe to be skipped and a real selection to be
    // missed. Trust AX-empty only when the element looks like a real text widget:
    // a text role (AXTextArea / AXTextField / AXComboBox / AXSearchField / AXWebArea)
    // AND it exposes kAXSelectedTextRange. Native NSTextView has both; a generic
    // Electron AXGroup usually has neither. Do not ⌘C-probe on every empty — that
    // pollutes clipboard-manager history on native summons.

    // AXSearchField is an SDK subrole of AXTextField; some apps still report it as role.
    // AXWebArea has no HIServices constant; browsers report the string anyway.
    private static let textRoles: Set<String> = [
        kAXTextAreaRole as String,
        kAXTextFieldRole as String,
        kAXComboBoxRole as String,
        "AXSearchField",
        "AXWebArea",
    ]

    /// Three-way classification given the AX selected-text outcome plus lying-empty discriminators.
    /// `axStatus` is the AXError from copying kAXSelectedText; `value` is that copy's string.
    public static func classify(
        axStatus: AXError,
        value: String?,
        hasSelectedTextRange: Bool,
        role: String?
    ) -> FocusedSelection {
        guard axStatus == .success, let value else { return .unsupported }
        if !value.isEmpty { return .text(value) }
        let genuine = hasSelectedTextRange && role.map { textRoles.contains($0) } == true
        return genuine ? .empty : .unsupported
    }

    @MainActor
    private static func focusedSelection() -> FocusedSelection {
        guard AXIsProcessTrusted() else { return .unsupported }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.5)   // don't hang on a wedged foreground app
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString,
                                            &focused) == .success,
              let raw = focused, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return .unsupported }
        let element = raw as! AXUIElement   // safe: type verified above; a CF `as!` reinterprets, never crashes
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &value)
        return classify(
            axStatus: status,
            value: value as? String,
            hasSelectedTextRange: hasSelectedTextRange(element),
            role: role(element)
        )
    }

    private static func hasSelectedTextRange(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(
            element, kAXSelectedTextRangeAttribute as CFString, &value)
        return err == .success && value != nil
    }

    private static func role(_ element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    // MARK: ⌘C fallback — clipboard round-trip, only when AX is blind

    @MainActor
    private static func copiedSelection() -> String? {
        guard AXIsProcessTrusted() else { return nil }   // CGEvent ⌘C delivery needs AX trust too
        let pb = NSPasteboard.general
        // Snapshot ALL pasteboard types so a copied image/file survives the round-trip.
        // (Lazy/promised providers — file promises — aren't preserved; rare enough to accept.)
        let saved: [NSPasteboardItem] = pb.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let d = item.data(forType: type) { copy.setData(d, forType: type) } }
            return copy
        } ?? []
        defer { pb.clearContents(); if !saved.isEmpty { _ = pb.writeObjects(saved) } }

        let sentinel = "__SEL_\(UUID().uuidString)__"
        pb.clearContents()
        pb.setString(sentinel, forType: .string)
        let baseline = pb.changeCount
        postCommandC()
        // Poll for the copy to actually land (changeCount moves) rather than a fixed sleep:
        // fast apps return in tens of ms, slow ones get up to ~250ms, and we read only after
        // the copy lands so a late copy can't clobber the clipboard we restore.
        var copied: String?
        for _ in 0..<16 {
            if pb.changeCount != baseline { copied = pb.string(forType: .string); break }
            Thread.sleep(forTimeInterval: 0.016)
        }
        guard let copied, copied != sentinel,
              !copied.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return copied
    }

    private static func postCommandC() {
        // .privateState, NOT .combinedSessionState: the trigger is usually a ⌘-modified hotkey
        // (e.g. ⌥⌘B) whose ⌥ is still physically held when this fires; a combined-state source
        // would fold that ⌥ in and the app would see ⌥⌘C. A private state carries only our flags.
        guard let src = CGEventSource(stateID: .privateState) else { return }
        let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true)
        down?.flags = .maskCommand; down?.post(tap: .cghidEventTap)
        let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false)
        up?.flags = .maskCommand; up?.post(tap: .cghidEventTap)
    }
}
