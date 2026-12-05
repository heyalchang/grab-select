import ApplicationServices
import GrabSelectCore
import Testing

struct ClassifyTests {

    @Test func nonEmptyIsTextRegardlessOfRoleOrRange() {
        #expect(c(.success, "hello", false, "AXGroup") == .text("hello"))
        #expect(c(.success, "hello", true, "AXTextArea") == .text("hello"))
        #expect(c(.success, "  ", true, "AXTextArea") == .text("  "))
    }

    @Test func emptyGenuineTextElementIsAuthoritative() {
        for role in ["AXTextArea", "AXTextField", "AXComboBox", "AXSearchField", "AXWebArea"] {
            #expect(c(.success, "", true, role) == .empty, "role \(role)")
        }
    }

    @Test func lyingEmptyWithoutRangeOrTextRoleIsUnsupported() {
        #expect(c(.success, "", false, "AXGroup") == .unsupported)
        #expect(c(.success, "", false, "AXUnknown") == .unsupported)
        #expect(c(.success, "", false, nil) == .unsupported)
        #expect(c(.success, "", true, "AXGroup") == .unsupported)
        #expect(c(.success, "", true, nil) == .unsupported)
        #expect(c(.success, "", false, "AXTextArea") == .unsupported)
        #expect(c(.success, "", false, "AXWebArea") == .unsupported)
    }

    @Test func axFailureIsUnsupported() {
        #expect(c(.attributeUnsupported, nil, false, nil) == .unsupported)
        #expect(c(.cannotComplete, "", true, "AXTextArea") == .unsupported)
        #expect(c(.success, nil, true, "AXTextArea") == .unsupported)
        #expect(c(.failure, "hello", true, "AXTextArea") == .unsupported)
    }
}

struct ResolveTests {

    @Test func freshWinsBothModes() {
        #expect(r("sel", "clip", strict: false) == ("sel", .selection))
        #expect(r("sel", "clip", strict: true) == ("sel", .selection))
    }

    @Test func nonStrictFallsBackToClipboard() {
        #expect(r(nil, "clip", strict: false) == ("clip", .clipboard))
        #expect(r("", "clip", strict: false) == ("clip", .clipboard))
    }

    @Test func strictNeverUsesClipboard() {
        #expect(r(nil, "clip", strict: true) == ("", .none))
        #expect(r("", "clip", strict: true) == ("", .none))
    }

    @Test func nothingAtAll() {
        #expect(r(nil, nil, strict: false) == ("", .none))
        #expect(r(nil, "", strict: false) == ("", .none))
        #expect(r(nil, nil, strict: true) == ("", .none))
    }
}

struct JsonObjectTests {
    @Test func keysAndValues() {
        let r = GrabSelect.Result(
            text: "hi",
            source: .selection,
            method: .cmdC,
            app: "Terminal",
            bundleID: "com.apple.Terminal",
            isTrusted: true
        )
        #expect(r.jsonObject == [
            "text": "hi",
            "source": "selection",
            "method": "cmd-c",
            "app": "Terminal",
            "bundle_id": "com.apple.Terminal",
        ])
    }
}

private func c(
    _ status: AXError, _ value: String?, _ range: Bool, _ role: String?
) -> GrabSelect.FocusedSelection {
    GrabSelect.classify(
        axStatus: status, value: value, hasSelectedTextRange: range, role: role)
}

private func r(
    _ fresh: String?, _ clipboard: String?, strict: Bool
) -> (String, GrabSelect.Source) {
    let o = GrabSelect.resolve(fresh: fresh, clipboard: clipboard, strict: strict)
    return (o.text, o.source)
}
