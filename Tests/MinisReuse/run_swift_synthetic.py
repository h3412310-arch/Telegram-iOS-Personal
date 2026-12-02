import json, pathlib, urllib.request, hashlib, sys
# Explicit opt-in: only public source and synthetic fixtures are sent externally.
if '--remote' not in sys.argv and '--assemble-only' not in sys.argv:
    raise SystemExit('Pass --assemble-only for offline harness assembly, or --remote for explicit external execution.')
root=pathlib.Path(__file__).resolve().parents[2]
src=root/'PersonalTranslation/Sources/ManualAITranslation'
tests=root/'PersonalTranslation/Tests/ManualAITranslationTests/MinisAssistantStreamCoalescerTests.swift'
stubs='''
import Foundation
import FoundationNetworking
// Isolated harness stubs only: no Keychain, credentials, requests or live network.
enum AssistantFailure: Error, Equatable { case consent, input, contextLimit, protocolViolation, incomplete, tooLarge, busy }
enum ImportedProtocol { case codex, responses, chatCompletions }
struct ImportedProvider { let wire: ImportedProtocol }
struct AssistantTurn {}
enum AssistantReadTool: String, CaseIterable {
 case getAccountSummary = "get_account_summary", getAppInfo = "get_app_info", getSafeDiagnostics = "get_safe_diagnostics"
 var displayName: String { rawValue }
}
enum TranslationFailure: Error, Equatable {
 case unauthorized, credentialExpired, forbidden, rateLimited, missingKey
 static func checkHTTP(_ status: Int) throws {
  if status == 401 { throw Self.unauthorized }; if status != 200 { throw Self.forbidden }
 }
}
// Not exercised by these stream tests; typed auth guidance has separate XCTest coverage.
struct CodexAuthorizationFailure: Error { let guidance: String }
enum AssistantRequest {
 static let instructions = "synthetic only"
 static func containsSensitiveText(_ text: String) -> Bool { false } // not a privacy-test oracle
 static func make(provider: ImportedProvider, turns: [AssistantTurn], confirmed: Bool) throws -> URLRequest { fatalError("not used") }
}
enum CodexImportedClient { static func responseText(_ data: Data) throws -> String { fatalError("responses wire not used") } }
struct AssistantURLTransport: AssistantStreamingTransport {
 func stream(_ request: URLRequest) -> AsyncThrowingStream<AssistantNetworkChunk, Error> { fatalError("live network prohibited") }
}
func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T) { precondition(a == b, "equal assertion failed") }
func XCTAssertNil<T>(_ value: T?) { precondition(value == nil, "nil assertion failed") }
func XCTAssertNotNil<T>(_ value: T?) { precondition(value != nil, "not-nil assertion failed") }
func XCTFail(_ message: String) { fatalError(message) }
'''
stream=(src/'AssistantStreaming.swift').read_text().split('struct AssistantURLTransport:')[0]
units=[src/'MinisAssistantStreamCoalescer.swift',src/'AssistantReadOnlyTools.swift',src/'AssistantChatService.swift']
source=stubs+stream+'\n'.join(p.read_text() for p in units)
source+=tests.read_text().replace('import XCTest','').replace('@testable import ManualAITranslation','').replace(': XCTestCase {',' {')
source+='''
@main struct SyntheticMain {
 static func main() async throws {
  let t = MinisAssistantStreamCoalescerTests()
  t.testExactUpstreamTiersAndBoundaryValues()
  t.testCoalescesButAlwaysFlushesValidatedTailOnce()
  t.testNewlineShortcutCannotOverrunLongTableThrottle()
  t.testUnicodeUsesSwiftCharactersAndEmptySnapshotsAreIgnored()
  try await t.testProductionConsumeCallsGateAndFinalFlushWithoutClockAdvance()
  try await t.testIncompleteAnd401NeverPublishValidatedFinal()
  try await t.testCancellationDuringIncrementalCallbackNeverFlushesFinal()
  print("PASS: 7 Swift regression methods; 100 production SSE deltas -> 2 callbacks; final 100 chars intact; incomplete/401/cancellation fail closed")
 }
}
'''
out=root/'Tests/MinisReuse/results';out.mkdir(parents=True,exist_ok=True)
(out/'synthetic.swift').write_text(source)
if '--assemble-only' in sys.argv:
 print('ASSEMBLED ONLY (not compiled/executed): sha256=' + hashlib.sha256(source.encode()).hexdigest())
 raise SystemExit(0)
payload={'source':source,'options':{'userArguments':'-swift-version 5 -parse-as-library','filters':{'execute':True},'compilerOptions':{'executorRequest':True},'executeParameters':{'args':[],'stdin':''}}}
request=urllib.request.Request('https://godbolt.org/api/compiler/swift59/compile',data=json.dumps(payload).encode(),headers={'Content-Type':'application/json','Accept':'application/json'})
try:
 with urllib.request.urlopen(request,timeout=150) as r: result=json.load(r)
except Exception as e:
 print(type(e).__name__,str(e));raise
(out/'swift59-result.json').write_text(json.dumps(result,indent=2)+'\n')
report={k:result.get(k) for k in ['code','stderr','stdout','execResult']}
report.update(compiler='swift59', arguments='-swift-version 5 -parse-as-library', source_sha256=hashlib.sha256(source.encode()).hexdigest(),
    inputs_sha256={str(p.relative_to(root)):hashlib.sha256(p.read_bytes()).hexdigest() for p in units+[tests,src/'AssistantStreaming.swift']})
(out/'validation.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2))
assert report['code'] == 0 and any('PASS: 7 Swift regression methods' in line.get('text','') for line in report['stdout']), 'Swift execution failed'
