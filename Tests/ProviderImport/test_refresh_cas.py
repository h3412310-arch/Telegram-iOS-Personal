#!/usr/bin/env python3
"""Executable synthetic race model for the imported refresh CAS.

This does not compile or run Swift/XCTest and makes no Keychain or network call.
It checks the source contract and models the exact ordering implemented by
ImportedRefreshSessions, ImportedCredentialRegistry, and ImportedVault.
"""
import pathlib, re, threading, unittest
R = pathlib.Path(__file__).resolve().parents[2]
S = R / "PersonalTranslation/Sources/ManualAITranslation"
T = R / "PersonalTranslation/Tests/ManualAITranslationTests/ProviderImportTests.swift"

class SourceContract(unittest.TestCase):
    def test_refresh_is_session_and_revision_bound_without_resurrection(self):
        client = (S / "CodexImportedClient.swift").read_text()
        vault = (S / "ProviderImport.swift").read_text()
        sessions = (S / "ImportedRefreshSessions.swift").read_text()
        self.assertIn("lease = try await ImportedRefreshSessions.shared.begin(p)", client)
        self.assertIn("try await ImportedRefreshSessions.shared.commit(secret, lease: lease)", client)
        self.assertNotIn("ImportedVault.save(secret, provider: p)", client)
        self.assertIn("NEVER SecItemAdd here", vault)
        self.assertIn("if status == errSecItemNotFound { throw ImportedCredentialFailure.staleSession }", vault)
        self.assertIn("if (try? snapshot(provider)) != nil { ImportedCredentialRegistry.renew(provider) }", vault)
        self.assertIn("static func snapshot(_ p: ImportedProvider) throws -> Snapshot", vault)
        self.assertIn("static func save(_ secret: ImportedSecret, provider: ImportedProvider) throws {", vault)
        # try? must wrap the throwing Snapshot call, not the Bool comparison.
        self.assertNotRegex(vault, r"if\s+try\?\s+snapshot\(provider\)\s*!=\s*nil")
        self.assertIn("Set(combined.map(\\.id)).count == combined.count", vault)
        self.assertNotIn("await", sessions[sessions.index("NSLock"):sessions.index("enum ImportedCredentialFailure")])
        tests = T.read_text()
        self.assertIn("private final class RaceMock: TranslationTransport", tests)
        self.assertIn("CheckedContinuation<Void, Never>", tests)
        self.assertNotIn("let duplicate = Task", tests)
        self.assertLess(tests.index("await fulfillment(of: [overlap]"),
                        tests.index("try await CodexImportedClient(transport: second).refresh"))
        for name in ["testCrossClientRefreshRequiresSameSessionAndRevision",
                     "synthetic-old-refresh-access", "synthetic-new-session-access"]:
            self.assertIn(name, tests)
        self.assertNotIn("print(", client + vault + sessions)

class MemoryCAS:
    def __init__(self):
        self.lock = threading.Lock()
        self.registry = {}
        self.items = {}
        self.leases = {}
        self.events = []
    def activate(self, pid, endpoint):
        with self.lock:
            old = self.registry.get(pid)
            if not old or old[0] != endpoint: self.registry[pid] = (endpoint, object())
    def invalidate(self, pid, endpoint):
        with self.lock:
            if self.registry.get(pid, (None,))[0] == endpoint: self.registry.pop(pid, None)
    def save(self, pid, endpoint, secret, succeed=True):
        with self.lock:
            if not succeed: return False
            old = self.items.get((pid, endpoint))
            self.items[(pid, endpoint)] = (secret, object(), (old[2] + 1) if old else 1)
            reg = self.registry.get(pid)
            if reg and reg[0] == endpoint: self.registry[pid] = (endpoint, object())
            return True
    def begin(self, pid, endpoint):
        with self.lock:
            reg = self.registry.get(pid)
            if not reg or reg[0] != endpoint: raise RuntimeError("stale")
            if pid in self.leases and self.leases[pid][0] is reg[1]: raise RuntimeError("busy")
            item = self.items[(pid, endpoint)]
            lease = object(); self.leases[pid] = (reg[1], lease, item[1]); return lease
    def commit(self, pid, endpoint, lease, secret, keychain_succeeds=True):
        with self.lock:
            current = self.leases.get(pid); reg = self.registry.get(pid); item = self.items.get((pid, endpoint))
            if not current or current[1] is not lease or not reg or reg[1] is not current[0] or not item or item[1] is not current[2]:
                raise RuntimeError("stale")
            if not keychain_succeeds:
                self.events.append(("failed-no-renew", reg[1], item[1])); raise RuntimeError("storage")
            revision = object(); self.items[(pid, endpoint)] = (secret, revision, item[2] + 1)
            if self.registry.get(pid, (None, None))[1] is reg[1]: self.registry[pid] = (endpoint, object())
    def end(self, pid, lease):
        with self.lock:
            if self.leases.get(pid, (None, None))[1] is lease: self.leases.pop(pid, None)

class SyntheticRaces(unittest.TestCase):
    def test_failed_save_preserves_session_revision_and_retry(self):
        m = MemoryCAS(); m.activate("p", "codex"); m.save("p", "codex", ("old-access", "old-refresh"))
        before = (m.registry["p"][1], m.items[("p", "codex")][1])
        self.assertFalse(m.save("p", "codex", ("new-access", "new-refresh"), succeed=False))
        self.assertEqual((m.registry["p"][1], m.items[("p", "codex")][1]), before)
        self.assertEqual(m.items[("p", "codex")][0], ("old-access", "old-refresh"))
        self.assertTrue(m.save("p", "codex", ("retried-access", "new-refresh")))
        self.assertIsNot(m.registry["p"][1], before[0])
        self.assertIsNot(m.items[("p", "codex")][1], before[1])

    def test_old_refresh_cannot_overwrite_or_resurrect(self):
        m = MemoryCAS(); m.activate("p", "codex"); m.save("p", "codex", ("old-access", "old-refresh"))
        old = m.begin("p", "codex")
        m.invalidate("p", "codex"); m.items.pop(("p", "codex"))
        m.activate("p", "codex"); m.save("p", "codex", ("replacement-access", "replacement-refresh"))
        with self.assertRaisesRegex(RuntimeError, "stale"):
            m.commit("p", "codex", old, ("stale-access", "stale-refresh"))
        self.assertEqual(m.items[("p", "codex")][0], ("replacement-access", "replacement-refresh"))
        self.assertNotIn(("p", "other"), m.items)
    def test_failed_commit_preserves_revision_and_retry(self):
        m = MemoryCAS(); m.activate("p", "codex"); m.save("p", "codex", ("old-access", "old-refresh"))
        before = (m.registry["p"][1], m.items[("p", "codex")][1])
        lease = m.begin("p", "codex")
        with self.assertRaisesRegex(RuntimeError, "storage"):
            m.commit("p", "codex", lease, ("new-access", "new-refresh"), keychain_succeeds=False)
        m.end("p", lease)
        self.assertEqual(m.items[("p", "codex")][0], ("old-access", "old-refresh"))
        self.assertEqual((m.registry["p"][1], m.items[("p", "codex")][1]), before)
        retry = m.begin("p", "codex")
        m.commit("p", "codex", retry, ("retried-access", "old-refresh"))
        self.assertEqual(m.items[("p", "codex")][0], ("retried-access", "old-refresh"))
        self.assertIsNot(m.registry["p"][1], before[0])
    def test_duplicate_same_incarnation_rejected_and_new_session_protected(self):
        m = MemoryCAS(); m.activate("p", "codex"); m.save("p", "codex", ("a", "r"))
        first = m.begin("p", "codex")
        with self.assertRaisesRegex(RuntimeError, "busy"): m.begin("p", "codex")
        m.commit("p", "codex", first, ("b", "r2")); m.end("p", first)
        with self.assertRaisesRegex(RuntimeError, "stale"):
            m.commit("p", "codex", first, ("old-client-return", "old-refresh"))
        self.assertEqual(m.items[("p", "codex")][0][0], "b")
    def test_threads_cannot_double_commit_one_revision(self):
        m = MemoryCAS(); m.activate("p", "codex"); m.save("p", "codex", ("a", "r"))
        leases = [m.begin("p", "codex")]
        m.end("p", leases[0]); leases.append(m.begin("p", "codex"))
        results = []
        def attempt(lease, value):
            try: m.commit("p", "codex", lease, value); results.append("ok")
            except RuntimeError as e: results.append(str(e))
        threads = [threading.Thread(target=attempt, args=pair) for pair in zip(leases, [("first", "r"), ("second", "r")])]
        for t in threads: t.start()
        for t in threads: t.join()
        self.assertEqual(sorted(results), ["ok", "stale"])
        self.assertIn(m.items[("p", "codex")][0][0], {"first", "second"})
        self.assertEqual(m.items[("p", "codex")][2], 2)

if __name__ == "__main__": unittest.main()
