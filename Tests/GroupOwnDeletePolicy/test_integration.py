"""Non-Swift structural checks only; these do NOT compile or replace XCTest/wire tests."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
CORE = ROOT / 'submodules/TelegramCore/Sources/TelegramEngine/Messages'
WIRE = (CORE / 'GroupOwnMessageDeletion.swift').read_text()
POLICY = (CORE / 'GroupOwnMessageDeletionPolicy.swift').read_text()
UI = (ROOT / 'submodules/TelegramUI/Sources/GroupOwnMessageDeletionScreen.swift').read_text()

class PatchContractTests(unittest.TestCase):
    def test_no_unsafe_or_private_rpc(self):
        self.assertNotRegex(WIRE, r'Api\.functions\.(?:messages\.(?:deleteHistory)|channels\.(?:deleteParticipantHistory|deleteHistory))\(')
        self.assertIn('Api.functions.channels.getMessages(channel: inputChannel', WIRE)
        self.assertIn('Api.functions.channels.deleteMessages(channel: inputChannel', WIRE)
    def test_channel_pts_only(self):
        self.assertIn('.updateChannelPts(channelId: self.peerId.id._internalGetInt64Value()', WIRE)
        self.assertIn('.updatePts(', WIRE)
        self.assertIn('if self.chatKind == .supergroup', WIRE)
        self.assertLess(WIRE.index('case let .affectedMessages(data):'), WIRE.index('_internal_deleteMessages('))
    def test_scan_then_explicit_confirm(self):
        self.assertIn('guard phase == 2, policy.complete', WIRE)
        self.assertIn('if records.isEmpty { complete = true }', POLICY)
        self.assertIn('Int64(r.id) < previous', POLICY)
        self.assertIn('limit: 100', WIRE)
        self.assertIn('messages.search(flags: 1 << 0, peer: inputPeer, q: "", fromId: .inputPeerSelf', WIRE)
        self.assertNotIn('messages.getHistory(', WIRE)
        self.assertIn('topMsgId: nil', WIRE)
        self.assertIn('Queue.mainQueue().after(0.35)', WIRE)
        self.assertEqual(WIRE.count('guard data.flags & (1 << 1) == 0'), 2)
        self.assertIn('guard requested.contains(id), seen.insert(id).inserted', WIRE)
    def test_no_bodies_or_identity_in_ledger(self):
        self.assertIn('UUID().uuidString + ".ids"', WIRE)
        self.assertIn('isExcludedFromBackup = true', WIRE)
        self.assertIn('directory.appendingPathComponent', WIRE)
        self.assertIn('try writer.write(contentsOf: data)', WIRE)
        self.assertIn('try writer.synchronize(); try writer.close()', WIRE)
        self.assertNotRegex(WIRE, r'print\(|Logger\.|\.text\.data')
    def test_read_waits_but_destructive_rpc_never_blindly_retries(self):
        self.assertEqual(WIRE.count('automaticFloodWait: false, failOnServerErrors: true'), 2)
        self.assertIn('onFloodWaitError:', WIRE)
        self.assertIn('FLOOD_WAIT_', POLICY)
        self.assertNotRegex(WIRE, r'(?:sleep|usleep)\(')
    def test_ui_no_private_or_fake_local_mode(self):
        self.assertIn('OwnMessageDeletionMode', UI + WIRE)
        self.assertNotIn('confirmLocal', UI)
        self.assertIn('TelegramGroup', UI)
        self.assertIn('Namespaces.Peer.CloudUser', UI)
        self.assertIn('case .group = channel.info', UI)
        self.assertNotIn('import Postbox', UI)
        self.assertNotIn('.postbox', UI)
        self.assertIn('TelegramPresentationData', UI)
        self.assertIn('为所有成员删除', UI)
        self.assertIn('超级群包含所有话题', UI)
        self.assertNotIn('UIAlertController(', UI)
        self.assertNotIn('textAlertController(', UI)
        self.assertIn('OwnDeletionProgressView(stop:', UI)
        self.assertIn('UndoOverlayController(', UI)
        self.assertIn('customUndoText: failed ? "诊断" : nil', UI)
        self.assertIn('ActionSheetController(', UI)
        self.assertIn('取消', UI)
        self.assertNotIn('class GroupOwnMessageDeletionScreen:', UI)
        self.assertIn('session.confirm(mode: mode)', UI)
    def test_production_progress_model_is_used(self):
        self.assertIn('private var progress = GroupOwnDeletionProgress()', WIRE)
        self.assertIn('try progress.begin(ids)', WIRE)
        self.assertIn('try self.progress.acknowledge()', WIRE)
        self.assertIn('progress.stop()', WIRE)
        self.assertIn('possiblyInFlight = ids.count', POLICY)
    def test_real_swift_test_cases_exist(self):
        tests = (ROOT / 'submodules/TelegramCore/Tests/GroupOwnMessageDeletionPolicyTests.swift').read_text()
        self.assertGreaterEqual(len(re.findall(r'func test\w+\(', tests)), 17)
        self.assertIn('100000', tests)
        self.assertIn('testRPCErrorKeepsUnknownBatch', tests)
        self.assertIn('testRevalidationInjectedIDs', tests)

if __name__ == '__main__':
    unittest.main(verbosity=2)
