"""Fast production UI API regression guard; not a substitute for Bazel typechecking."""
from pathlib import Path
import platform
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SCREEN = 'submodules/TelegramUI/Sources/GroupOwnMessageDeletionScreen.swift'

def verify(screen):
    imports = set(re.findall(r'^import (\w+)$', screen, re.M))
    assert {'TelegramCore', 'PresentationDataUtils', 'TelegramPresentationData'} <= imports
    assert 'final class GroupOwnMessageDeletionFlow' in screen
    assert 'OwnDeletionProgressView(stop:' in screen and 'ActionSheetController(' in screen
    assert 'UndoOverlayController(' in screen and 'import UndoUI' in screen
    assert 'UIAlertController(' not in screen and 'textAlertController(' not in screen
    assert 'owner.view.addSubview(strip)' in screen
    assert 'progress?.removeFromSuperview(); progress = nil' in screen
    assert '@objc private func cancelPressed() { stop() }' in screen
    assert 'private weak var owner: ChatControllerImpl?' in screen
    assert 'session.confirm(mode: mode)' in screen
    assert 'class GroupOwnMessageDeletionScreen:' not in screen
    assert 'presentOwnMessageTools' not in screen

screen = (ROOT / SCREEN).read_text()
verify(screen)
for name in ('TelegramCore', 'PresentationDataUtils', 'TelegramPresentationData'):
    try: verify(screen.replace('import ' + name + '\n', ''))
    except AssertionError: pass
    else: raise AssertionError('Guard accepted missing module ' + name)
alert = (ROOT / 'submodules/PresentationDataUtils/Sources/AlertTheme.swift').read_text()
assert re.search(r'public func textAlertController\(\s*context: AccountContext,', alert)
sheet = (ROOT / 'submodules/Display/Source/ActionSheetController.swift').read_text()
assert 'public var dismissed: ((Bool) -> Void)?' in sheet
assert 'sheet.dismissed = { [weak self] _ in' in screen
assert 'sheet?.dismissed = { [weak self] _ in Queue.mainQueue().async' in screen
assert 'import Postbox' not in screen and '.postbox' not in screen
build = (ROOT / 'submodules/TelegramUI/BUILD').read_text()
for module in ('TelegramCore', 'PresentationDataUtils', 'TelegramPresentationData'):
    assert f'//submodules/{module}:{module}' in build
print('PASS: cancellable inline progress, native sheet/toast, defining-module imports and actual dismissal API; missing-import mutations rejected')



# Check entry wiring against actual declarations, not just strings in the flow file.
def verify_entry_contract(controller, menu, flow):
    for obsolete in ('groupOwnMessageBulkDeletionMenuItem', 'presentOwnMessageTools', 'GroupOwnMessageDeletionScreen('):
        assert obsolete not in controller + menu + flow, 'Obsolete header/full-screen entry: ' + obsolete
    assert 'var ownMessageDeletionFlow: GroupOwnMessageDeletionFlow?' in controller
    assert 'ownMessageDeletionFlow?.cancel()' in controller[controller.index('    deinit {'):]
    assert 'isMovingFromParent || isBeingDismissed || navigationController?.isBeingDismissed == true' in controller
    assert 'private weak var owner: ChatControllerImpl?' in flow
    assert 'deinit { subscription.dispose();' in flow
    assert 'ownMessageDeletionFlow = flow' in flow and 'flow.start()' in flow
    assert 'guard ownMessageDeletionFlow == nil, supportsOwnMessageBulkDeletion(peerId: peerId)' in flow
    assert 'owner.chatLocation.peerId == session.peerId' in flow
    assert 'session.confirm(mode: mode)' in flow
    signatures = {
        'supportsOwnMessageBulkDeletion': 'peerId: EnginePeer.Id',
        'openOwnMessageBulkDeletion': 'peerId: EnginePeer.Id, source: SIWCDeletionEntrySource',
    }
    for name, signature in signatures.items():
        assert 'func ' + name + '(' + signature + ')' in flow, 'Missing actual declaration: ' + name
        assert 'chatController.' + name + '(' in menu or 'chatController?.' + name + '(' in menu
        assert name + '(' not in controller, 'Header/More must not offer bulk deletion'
    assert menu.count('interfaceInteraction.deleteMessages(selectAll ? messages : [message], controller, f)') == 2
    start=menu.index('        if !isReplyThreadHead, !message.flags.isSending')
    end=menu.index('        if hasEphemeralMessages', start)
    entry=menu[start:end]
    for fact in ('!isExpired', '!isUnremovableAction', '!hasEphemeralMessages',
        'message.id.namespace == Namespaces.Message.Cloud',
        'message.author?.id == context.account.peerId', '!message.flags.contains(.Incoming)',
        '!message.media.contains(where: { $0 is TelegramMediaAction })',
        'message.id.peerId == peerId', 'source: .messageDeleteMenu', 'controller?.dismiss(completion:'):
        assert fact in entry, 'Missing safe message-menu binding: ' + fact
    assert menu.index('interfaceInteraction.deleteMessages(selectAll ? messages : [message], controller, f)') < start
    assert 'chatLocation.peerId == peerId, peerId != context.account.peerId' in flow
    assert 'case .scheduledMessages' in flow

controller=(ROOT/'submodules/TelegramUI/Sources/ChatController.swift').read_text()
menu=(ROOT/'submodules/TelegramUI/Sources/ChatInterfaceStateContextMenus.swift').read_text()
verify_entry_contract(controller, menu, screen)
for c,m,f in (
    (controller + '\nstrongSelf.groupOwnMessageBulkDeletionMenuItem()', menu, screen),
    (controller + '\nself.openOwnMessageBulkDeletion(peerId: peerId, source: .messageDeleteMenu)', menu, screen),
    (controller, menu, screen.replace('func openOwnMessageBulkDeletion(', 'func missingEntry(')),
    (controller, menu.replace('message.author?.id == context.account.peerId', 'true'), screen),
    (controller, menu.replace('message.id.peerId == peerId', 'true'), screen),
    (controller, menu, screen.replace('subscription.dispose();', '')),
):
    try: verify_entry_contract(c,m,f)
    except AssertionError: pass
    else: raise AssertionError('Entry contract accepted stale/unsafe/missing-definition mutation')
print('PASS: no obsolete header/More entry; real flow method signatures, safe own-message binding, original delete, retention/cancellation; six mutations rejected')

# Network API ownership and retry semantics must be checked against the actual source.
NETWORK = ROOT / 'submodules/TelegramCore/Sources/Network/Network.swift'
WIRE = ROOT / 'submodules/TelegramCore/Sources/TelegramEngine/Messages/GroupOwnMessageDeletion.swift'
network = NETWORK.read_text()
wire = WIRE.read_text()

def verify_network(n, w):
    match = re.search(r'    func request<T>\((.*?)\) -> Signal<T, MTRpcError> \{', n)
    assert match, 'Network.request must exist and return the unwrapped response/error'
    signature = match.group(1)
    assert 'failOnServerErrors: Bool = false' in signature, 'Existing callers must retain default retry behavior'
    body = n[match.end():n.index('\n    func updateNetworkSpeed', match.end())]
    assert 'failOnServerErrors: failOnServerErrors)' in body, 'Forward the opt-in; do not silently retry destructive server errors'
    members = set(re.findall(r'    func (\w+)(?:<[^>]+>)?\(', n))
    for member in re.findall(r'account\.network\.(\w+)\(', w):
        assert member in members, 'Nonexistent Network member: ' + member
    calls = re.findall(r'request = account\.network\.(\w+)\((Api\.functions\.(?:channels|messages)\.deleteMessages[^\n]+)', w)
    assert len(calls) == 2
    for member, arguments in calls:
        assert member == 'request'
        assert arguments.endswith('automaticFloodWait: false, failOnServerErrors: true)')
        assert '|>' not in arguments, 'No download-worker tuple map/mapError on Network.request'
    deletion = w[w.index('    private func deleteBatch('):]
    assert 'retryRequest' not in deletion and '|> retry' not in deletion
    assert 'try progress.begin(ids)' in deletion
    assert 'possiblyInFlight: inFlight' in w and 'progress.stop()' in w

verify_network(network, wire)
for n, w in (
    (network, wire.replace('account.network.request(', 'account.network.requestWithAdditionalData(')),
    (network, wire.replace('automaticFloodWait: false, failOnServerErrors: true', 'automaticFloodWait: true, failOnServerErrors: true')),
    (network, wire.replace('failOnServerErrors: true', 'failOnServerErrors: false')),
    (network.replace('failOnServerErrors: failOnServerErrors)', 'failOnServerErrors: false)'), wire),
):
    try:
        verify_network(n, w)
    except AssertionError:
        pass
    else:
        raise AssertionError('Network contract accepted unsafe/nonexistent API mutation')
print('PASS: all current-chat Network members exist; destructive RPC labels, response/error type, no outer retry and opt-in propagation; unsafe mutations rejected')

if platform.system() == 'Darwin':
    # Compile/run the actual production error-policy function, not a rewritten policy.
    policy = network[network.index('func networkRequestErrorPolicy('):network.index('\nprivate func networkRequestDependency(')]
    harness = '''struct NetworkEngineErrorContext {
    var floodWaitSeconds: Int = 0
    var floodWaitErrorText: String? = nil
    var internalServerErrorCount: Int = 0
}
''' + policy + '''
let stop = networkRequestErrorPolicy(automaticFloodWait: false, onFloodWaitError: nil, failOnServerErrors: true)
precondition(!stop(NetworkEngineErrorContext(floodWaitSeconds: 30)))
precondition(!stop(NetworkEngineErrorContext(internalServerErrorCount: 1)))
precondition(stop(NetworkEngineErrorContext()))
let original = networkRequestErrorPolicy(automaticFloodWait: true, onFloodWaitError: nil, failOnServerErrors: false)
precondition(original(NetworkEngineErrorContext(floodWaitSeconds: 30)))
precondition(original(NetworkEngineErrorContext(internalServerErrorCount: 1)))
print("PASS: actual Network error policy stops destructive flood/server errors; default callers unchanged")
'''
    with tempfile.TemporaryDirectory(prefix='network-policy-contract-') as temporary:
        source = Path(temporary) / 'policy.swift'
        binary = Path(temporary) / 'policy'
        source.write_text(harness)
        subprocess.run(['xcrun', 'swiftc', str(source), '-o', str(binary)], check=True)
        subprocess.run([str(binary)], check=True)

sources = [SCREEN,
    'submodules/TelegramCore/Sources/TelegramEngine/Messages/GroupOwnMessageDeletion.swift',
    'submodules/TelegramCore/Sources/TelegramEngine/Messages/GroupOwnMessageDeletionPolicy.swift',
    'submodules/TelegramCore/Tests/GroupOwnMessageDeletionPolicyTests.swift',
    'submodules/TelegramUI/Sources/ChatInterfaceStateContextMenus.swift',
    'submodules/TelegramUI/Sources/ChatController.swift',
    'submodules/SettingsUI/Sources/XiaofeijiSettingsController.swift']
if platform.system() == 'Darwin':
    for source in sources:
        subprocess.run(['xcrun', 'swiftc', '-frontend', '-parse', str(ROOT / source)], check=True)
    print('PASS: Swift compiler parsed actual production/integration-test files (syntax only); Bazel TelegramUI compile gate still required')
else:
    print('NOT RUN: Apple Swift parse on non-Darwin; no local UI typecheck claimed')
