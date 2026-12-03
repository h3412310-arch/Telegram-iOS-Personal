import Foundation

// Only small in-memory operations run under this lock; no Keychain I/O or await.
// A registry incarnation is local randomness, never an OAuth/JWT identity.
enum ImportedCredentialRegistry {
    private static let lock = NSLock()
    private static var entries: [String: (endpoint: String, wire: ImportedProtocol, session: UUID)] = [:]
    static func activate(_ p: ImportedProvider) {
        lock.lock(); defer { lock.unlock() }
        if let old = entries[p.id], old.endpoint == p.endpoint, old.wire == p.wire { return }
        entries[p.id] = (p.endpoint, p.wire, UUID())
    }
    static func renew(_ p: ImportedProvider) {
        lock.lock(); defer { lock.unlock() }
        if let old = entries[p.id], old.endpoint == p.endpoint, old.wire == p.wire {
            entries[p.id] = (p.endpoint, p.wire, UUID())
        }
    }
    static func reconcile(_ providers: [ImportedProvider]) {
        lock.lock(); defer { lock.unlock() }
        let previous = entries
        entries.removeAll()
        for p in providers {
            if let old = previous[p.id], old.endpoint == p.endpoint, old.wire == p.wire { entries[p.id] = old }
            else { entries[p.id] = (p.endpoint, p.wire, UUID()) }
        }
    }
    static func invalidate(_ p: ImportedProvider) {
        lock.lock(); defer { lock.unlock() }
        // A stale screen must not invalidate a replacement endpoint.
        if entries[p.id]?.endpoint == p.endpoint { entries.removeValue(forKey: p.id) }
    }
    static func session(_ p: ImportedProvider) throws -> UUID {
        lock.lock(); defer { lock.unlock() }
        guard let entry = entries[p.id], entry.endpoint == p.endpoint, entry.wire == p.wire else {
            throw ImportedCredentialFailure.staleSession
        }
        return entry.session
    }
}

enum ImportedCredentialFailure: Error { case staleSession, refreshInProgress }

// Shared across ALL client instances. Re-entrant actor calls never wait for a
// network request: a second manual refresh of the same incarnation is rejected.
// Keychain work here runs off the MainActor; no semaphore/lock spans an await.
actor ImportedRefreshSessions {
    static let shared = ImportedRefreshSessions()
    struct Lease {
        let id: UUID
        let provider: ImportedProvider
        let session: UUID
        let snapshot: ImportedVault.Snapshot
    }
    private var leases: [String: Lease] = [:]
    func begin(_ p: ImportedProvider) throws -> Lease {
        let session = try ImportedCredentialRegistry.session(p)
        if let old = leases[p.id], old.session == session { throw ImportedCredentialFailure.refreshInProgress }
        let lease = Lease(id: UUID(), provider: p, session: session, snapshot: try ImportedVault.snapshot(p))
        guard try ImportedCredentialRegistry.session(p) == session else { throw ImportedCredentialFailure.staleSession }
        leases[p.id] = lease
        return lease
    }
    func commit(_ secret: ImportedSecret, lease: Lease) throws {
        guard leases[lease.provider.id]?.id == lease.id,
              try ImportedCredentialRegistry.session(lease.provider) == lease.session else {
            throw ImportedCredentialFailure.staleSession
        }
        try ImportedVault.commit(secret, provider: lease.provider, snapshot: lease.snapshot)
        guard try ImportedCredentialRegistry.session(lease.provider) == lease.session else {
            throw ImportedCredentialFailure.staleSession
        }
    }
    func end(_ lease: Lease) {
        // An old completion must not unlock a newer session's refresh.
        if leases[lease.provider.id]?.id == lease.id { leases.removeValue(forKey: lease.provider.id) }
    }
}
