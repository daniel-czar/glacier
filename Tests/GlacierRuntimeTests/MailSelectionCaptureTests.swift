import ApplicationServices
import Foundation
import Testing
@testable import GlacierWorkspace

private struct AXReply {
    let error: AXError
    let value: CFTypeRef?

    static func value(_ value: CFTypeRef) -> Self { .init(error: .success, value: value) }
    static func error(_ error: AXError) -> Self { .init(error: error, value: nil) }
}

private final class WebKitAXFixture {
    var attributes: [String: AXReply] = [:]
    var parameterized: [String: AXReply] = [:]
    private(set) var calls: [String] = []

    init(role: String = "AXWebArea", subrole: String? = nil) {
        attributes[kAXRoleAttribute] = .value(role as CFString)
        if let subrole {
            attributes[kAXSubroleAttribute] = .value(subrole as CFString)
        }
    }

    var reads: OmniAXSelectionReads {
        OmniAXSelectionReads(
            attribute: { _, name in
                let key = name as String
                self.calls.append(key)
                let reply = self.attributes[key] ?? .error(.attributeUnsupported)
                return (reply.error, reply.value)
            },
            parameterized: { _, name, _ in
                let key = name as String
                self.calls.append(key)
                let reply = self.parameterized[key] ?? .error(.attributeUnsupported)
                return (reply.error, reply.value)
            }
        )
    }

    func read(bundleIdentifier: String? = "com.apple.Safari", maximumTextLength: Int = 16) -> OmniSelectionSourceResult {
        let dummy = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        return SystemOmniSelectionSnapshotProvider.readSelection(
            from: dummy,
            bundleIdentifier: bundleIdentifier,
            maximumTextLength: maximumTextLength,
            reads: reads
        )
    }

    func setMarker(length: CFTypeRef, text: String = "page selection") {
        attributes["AXSelectedTextMarkerRange"] = .value(Self.markerRange())
        parameterized["AXLengthForTextMarkerRange"] = .value(length)
        parameterized["AXStringForTextMarkerRange"] = .value(text as CFString)
    }

    private static func markerRange() -> CFTypeRef {
        let first: [UInt8] = [1]
        let second: [UInt8] = [2]
        let start = first.withUnsafeBufferPointer { AXTextMarkerCreate(nil, $0.baseAddress!, $0.count) }
        let end = second.withUnsafeBufferPointer { AXTextMarkerCreate(nil, $0.baseAddress!, $0.count) }
        return AXTextMarkerRangeCreate(nil, start, end)
    }
}

@Suite struct MailSelectionCaptureTests {
    @Test func mailWebAreaUsesBoundedMarkersWhenOrdinaryAttributesAreUnsupported() {
        let fixture = WebKitAXFixture()
        fixture.setMarker(length: NSNumber(value: 14), text: "page selection")

        #expect(fixture.read(bundleIdentifier: "com.apple.mail") == .selected("page selection"))
        #expect(Array(fixture.calls.suffix(5)) == [
            kAXSelectedTextAttribute,
            kAXSelectedTextRangeAttribute,
            "AXSelectedTextMarkerRange",
            "AXLengthForTextMarkerRange",
            "AXStringForTextMarkerRange"
        ])
        #expect(!fixture.calls.contains(kAXChildrenAttribute))
        #expect(!fixture.calls.contains(kAXParentAttribute))
    }

    @Test func mailWebAreaCanRecoverFromAnEmptyOrdinaryAnswer() {
        let fixture = WebKitAXFixture()
        fixture.attributes[kAXSelectedTextAttribute] = .value("" as CFString)
        fixture.setMarker(length: NSNumber(value: 14), text: "page selection")

        #expect(fixture.read(bundleIdentifier: "com.apple.mail") == .selected("page selection"))
        #expect(!fixture.calls.contains(kAXSelectedTextRangeAttribute))
    }

    @Test func mailNativeTextFieldEmptyAnswerRemainsAuthoritative() {
        let fixture = WebKitAXFixture(role: kAXTextFieldRole as String)
        fixture.attributes[kAXSelectedTextAttribute] = .value("" as CFString)
        fixture.setMarker(length: NSNumber(value: 14), text: "old page selection")

        #expect(fixture.read(bundleIdentifier: "com.apple.mail") == .empty)
        #expect(!fixture.calls.contains("AXSelectedTextMarkerRange"))
    }

    @Test func mailNonWebAreaDoesNotUseMarkerFallback() {
        let fixture = WebKitAXFixture(role: kAXTextFieldRole as String)
        fixture.setMarker(length: NSNumber(value: 14), text: "old page selection")

        #expect(fixture.read(bundleIdentifier: "com.apple.mail") == .unavailable(.sourceUnsupported))
        #expect(!fixture.calls.contains("AXSelectedTextMarkerRange"))
    }

    @Test func mailWebAreaRejectsOversizedMarkerBeforeReadingText() {
        let fixture = WebKitAXFixture()
        fixture.attributes[kAXSelectedTextAttribute] = .value("" as CFString)
        fixture.setMarker(length: NSNumber(value: 17))

        #expect(fixture.read(bundleIdentifier: "com.apple.mail", maximumTextLength: 16) == .unavailable(.selectionTooLong))
        #expect(!fixture.calls.contains("AXStringForTextMarkerRange"))
    }
}
