import Foundation
import XCTest
@testable import ChatGPTTranslation

final class AssistantLifecycleDiagnosticTests: XCTestCase {
    func testLifecycleEventsUseOnlyClosedFields() {
        let log = SIWCDiagnostics()
        log.record(.assistantOpen)
        log.record(.assistantViewReady, assistantState: .visible)
        log.record(.assistantMenuOpen, assistantMenu: .tools, assistantState: .visible)
        log.record(.assistantMenuDismiss, assistantMenu: .tools, assistantState: .cancelled)
        log.record(.assistantReadonlyToolStart, assistantTool: .diagnostics)
        log.record(.assistantReadonlyToolFinish, assistantTool: .diagnostics)
        log.record(.assistantReadonlyToolCancel, assistantTool: .app, assistantState: .background)
        log.record(.assistantReadonlyToolError, assistantTool: .account, assistantState: .busy)
        let snapshot = log.snapshot()
        for event in ["assistant_open", "assistant_view_ready", "assistant_menu_open", "assistant_menu_dismiss", "assistant_readonly_tool_start", "assistant_readonly_tool_finish", "assistant_readonly_tool_cancel", "assistant_readonly_tool_error"] {
            XCTAssertTrue(snapshot.contains(event), event)
        }
        XCTAssertTrue(snapshot.contains("assistant_menu=tools assistant_state=cancelled"))
        XCTAssertTrue(snapshot.contains("assistant_tool=account assistant_state=busy level=error"))
        XCTAssertFalse(snapshot.contains("No events in this app session."))
        log.clear()
        XCTAssertTrue(log.snapshot().contains("No events in this app session."))
    }
    func testConcurrentSnapshotsAndEventsStayBounded() {
        let log = SIWCDiagnostics()
        DispatchQueue.concurrentPerform(iterations: 80) { _ in
            log.record(.assistantReadonlyToolStart, assistantTool: .app)
            _ = log.snapshot()
            log.record(.assistantReadonlyToolFinish, assistantTool: .app)
        }
        let snapshot = log.snapshot()
        XCTAssertEqual(snapshot.components(separatedBy: "assistant_readonly_tool_start").count - 1, 80)
        XCTAssertEqual(snapshot.components(separatedBy: "assistant_readonly_tool_finish").count - 1, 80)
        XCTAssertTrue(snapshot.contains("Earlier events overwritten: 0."))
    }
}

final class DiagnosticTests: SIWCTestCase {
    func testUntrustedErrorsCannotExportSecrets() {
        let log = SIWCDiagnostics()
        let marker = "SENSITIVE-code-token-cookie-key-chat-body"
        log.record(.authorizationFailed, error: NSError(domain: marker, code: 123,
                   userInfo: [NSLocalizedDescriptionKey: marker, NSURLErrorFailingURLErrorKey: marker]))
        log.record(.modelsFailed, error: NSError(domain: NSURLErrorDomain, code: -1202,
                   userInfo: [NSLocalizedDescriptionKey: marker]))
        XCTAssertFalse(log.snapshot().contains(marker))
        XCTAssertTrue(log.snapshot().contains("unclassified_failure"))
        XCTAssertTrue(log.snapshot().contains("tls_security_failed"))
    }
    func testBoundedMemoryAndClear() {
        let log = SIWCDiagnostics()
        for _ in 0..<200 { log.record(.modelsStart) }
        XCTAssertEqual(log.snapshot().components(separatedBy: "modelsStart").count - 1, 160)
        log.clear()
        XCTAssertFalse(log.snapshot().contains("modelsStart"))
        log.record(.groupBatch, processed: 200, total: 300, skipped: 0, batches: 2)
        XCTAssertTrue(log.snapshot().contains("batches=2"))
    }
    func testCancellationAndSafeStatusClasses() {
        XCTAssertEqual(SIWCDiagnostics.safeError(SIWCError.backgroundCancelled), "background_cancelled")
        XCTAssertEqual(SIWCDiagnostics.safeError(SIWCError.authorizationUserCancelled), "authorization_user_cancelled")
        XCTAssertEqual(SIWCDiagnostics.safeError(SIWCError.http(403)), "permission_or_eligibility_denied")
        XCTAssertEqual(SIWCDiagnostics.safeError(SIWCError.http(404)), "endpoint_unsupported")
        XCTAssertEqual(SIWCDiagnostics.safeError(SIWCError.http(429)), "rate_or_usage_limit")
    }
    func testModelsHTTPFailureDoesNotExportServerBody() async throws {
        let storage = MemoryStorage(); try seeded(storage)
        let auth = ChatGPTAuthorization(transport: MockTransport { _ in
            (Data("SENSITIVE-server-error-body".utf8), 403)
        }, storage: storage)
        await expect(.http(403)) { _ = try await ChatGPTTranslator(authorization: auth).models() }
        let text = auth.diagnostics.snapshot()
        XCTAssertTrue(text.contains("modelsHTTP http=403"))
        XCTAssertTrue(text.contains("permission_or_eligibility_denied"))
        XCTAssertFalse(text.contains("SENSITIVE-server-error-body"))
        XCTAssertFalse(text.contains("old-access"))
    }
    func testAPIKeyModelSchemaIsNotPlanEligibility() async throws {
        let storage = MemoryStorage(); try seeded(storage)
        let auth = ChatGPTAuthorization(transport: MockTransport { _ in
            (try json(["data": [["id": "not-proof-of-plan-access"]]]), 200)
        }, storage: storage)
        await expect(.protocolViolation) { _ = try await ChatGPTTranslator(authorization: auth).models() }
        XCTAssertTrue(auth.diagnostics.snapshot().contains("modelsUnsupportedSchema"))
    }
    func testCountsWithoutModelOrAccountNames() async throws {
        let storage = MemoryStorage(); try seeded(storage)
        let auth = ChatGPTAuthorization(transport: MockTransport { _ in
            (try json(["models": [["slug": "private-model", "display_name": "private-name", "visibility": "list"],
                                   ["visibility": "hidden"]]]), 200)
        }, storage: storage)
        let models = try await ChatGPTTranslator(authorization: auth).models()
        XCTAssertEqual(models.count, 1)
        let text = auth.diagnostics.snapshot()
        XCTAssertTrue(text.contains("modelsParsed received=2 accepted=1"))
        XCTAssertFalse(text.contains("private-model")); XCTAssertFalse(text.contains("private-name"))
        XCTAssertFalse(text.contains("subject")); XCTAssertFalse(text.contains("oaiapp_test"))
    }
    func testMissingPermissionStopsBeforeHTTP() async throws {
        let storage = MemoryStorage(); try seeded(storage, scopes: ["openid"])
        let auth = ChatGPTAuthorization(transport: MockTransport { _ in XCTFail("must not send"); throw SIWCError.network }, storage: storage)
        await expect(.planPermissionRequired) { _ = try await ChatGPTTranslator(authorization: auth).models() }
        XCTAssertTrue(auth.diagnostics.snapshot().contains("permissionMissing"))
        XCTAssertFalse(auth.diagnostics.snapshot().contains("modelsHTTP"))
    }
}
