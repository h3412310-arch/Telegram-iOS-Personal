import Foundation

// No executor capability is stored here. Values are immutable snapshots explicitly approved
// by the user AFTER local projection, never a callback allowing a model to read the device.
struct AssistantToolGrant {
    let snapshots: [AssistantReadTool: [String: String]]
    init(snapshots: [AssistantReadTool: [String: String]]) throws {
        guard !snapshots.isEmpty, snapshots.count <= 3 else { throw AssistantFailure.consent }
        for (tool, fields) in snapshots {
            guard Set(fields.keys) == Self.keys(tool), fields.values.allSatisfy({
                !$0.isEmpty && $0.utf8.count <= 96 && !AssistantRequest.containsSensitiveText($0)
            }) else { throw AssistantFailure.consent }
            for (key, value) in fields {
                let valid: Bool
                switch key {
                case "account_selected": valid = ["true", "false"].contains(value)
                case "premium": valid = ["true", "false", "unknown"].contains(value)
                case "source": valid = value == (tool == .getSafeDiagnostics ? "controlled_memory_ring" : "local_engine_projection")
                case "chat_history": valid = value == "not_read"
                case "account_writes": valid = value == "not_available"
                case "assistant_tools": valid = value == "local_readonly"
                case "external_send": valid = value == "explicit_per_request_consent"
                case "diagnostics_storage": valid = value == "memory_only"
                case "scope": valid = value == "retained_lines_including_error_duplicates"
                case "version", "build": valid = value == "unknown" || value.range(of: #"^[0-9.]{1,32}$"#, options: .regularExpression) != nil
                case "system_major": valid = Int(value).map { (0...99).contains($0) } ?? false
                default: valid = value.range(of: #"^[0-9]{1,6}$"#, options: .regularExpression) != nil
                }
                guard valid else { throw AssistantFailure.consent }
            }
        }
        self.snapshots = snapshots
    }
    static func keys(_ tool: AssistantReadTool) -> Set<String> {
        switch tool {
        case .getAccountSummary: return ["account_selected", "premium", "source", "chat_history", "account_writes"]
        case .getAppInfo: return ["version", "build", "system_major", "assistant_tools", "external_send", "diagnostics_storage"]
        case .getSafeDiagnostics: return Set(["source", "scope"] + [200,401,403,429,500,502,503].map { "http_\($0)_lines" })
        }
    }
    var schemas: [[String: Any]] {
        AssistantReadTool.allCases.filter { snapshots[$0] != nil }.map {
            ["type": "function", "name": $0.rawValue,
             "description": "Return only user-approved fixed read-only snapshot; no live device access.",
             "strict": true, "parameters": ["type": "object", "properties": [:], "required": [], "additionalProperties": false]]
        }
    }
}

struct AssistantToolCall: Equatable {
    let id: String
    let itemID: String
    let tool: AssistantReadTool
    let arguments: String
    static func parse(_ item: [String: Any]) throws -> Self {
        guard Set(item.keys).isSubset(of: ["type", "id", "call_id", "name", "arguments", "status"]),
              item["type"] as? String == "function_call", item["status"] as? String == "completed",
              let id = item["call_id"] as? String, validID(id),
              let itemID = item["id"] as? String, validID(itemID),
              let name = item["name"] as? String, let tool = AssistantReadTool(rawValue: name),
              let args = item["arguments"] as? String, args.utf8.count <= 1024,
              // Empty-object schema intentionally has no input knobs. Requiring the exact
              // lexical form also rejects duplicate JSON keys and trailing instructions.
              args.trimmingCharacters(in: .whitespacesAndNewlines) == "{}" else { throw AssistantFailure.protocolViolation }
        return Self(id: id, itemID: itemID, tool: tool, arguments: args)
    }
    static func validID(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil
    }
}

struct AssistantToolRound {
    let text: String
    let calls: [AssistantToolCall]
    let output: [[String: Any]]
    // Authority is response.completed, not deltas, output_item.done or an EOF.
    static func parse(_ response: [String: Any]) throws -> Self {
        guard response["status"] as? String == "completed",
              response["error"] == nil || response["error"] is NSNull,
              response["incomplete_details"] == nil || response["incomplete_details"] is NSNull,
              let output = response["output"] as? [[String: Any]], output.count <= 32 else { throw AssistantFailure.incomplete }
        var calls: [AssistantToolCall] = [], text = ""
        var ids = Set<String>(), itemIDs = Set<String>()
        for item in output {
            guard let type = item["type"] as? String else { throw AssistantFailure.protocolViolation }
            switch type {
            case "function_call":
                let call = try AssistantToolCall.parse(item)
                guard ids.insert(call.id).inserted, itemIDs.insert(call.itemID).inserted else { throw AssistantFailure.protocolViolation }
                calls.append(call)
            case "message":
                guard item["role"] as? String == "assistant", item["status"] as? String == "completed",
                      let parts = item["content"] as? [[String: Any]], parts.count <= 32 else { throw AssistantFailure.incomplete }
                for part in parts {
                    guard part["type"] as? String == "output_text", let value = part["text"] as? String else { throw AssistantFailure.protocolViolation }
                    text += value
                }
            case "reasoning": break // opaque bounded provider metadata; never interpreted
            default: throw AssistantFailure.protocolViolation // no built-in/custom execution tools
            }
        }
        guard calls.count <= 8, text.utf8.count <= 196608,
              !calls.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AssistantFailure.incomplete }
        return Self(text: text, calls: calls, output: output)
    }
}

struct AssistantToolBudget {
    private(set) var rounds = 0
    private(set) var calls = 0
    private(set) var bytes = 0
    private var ids = Set<String>()
    // Batch validation precedes *all* result production: mixed valid/malicious batches
    // cannot cause partial execution. A fourth model tool round never runs.
    mutating func results(_ batch: [AssistantToolCall], grant: AssistantToolGrant) throws -> [[String: Any]] {
        try Task.checkCancellation()
        guard !batch.isEmpty, rounds < 3, calls + batch.count <= 8 else { throw AssistantFailure.tooLarge }
        var nextIDs = ids, nextBytes = bytes, results: [[String: Any]] = []
        for call in batch {
            guard nextIDs.insert(call.id).inserted, let fields = grant.snapshots[call.tool] else { throw AssistantFailure.consent }
            let data = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
            nextBytes += data.count + call.arguments.utf8.count
            guard nextBytes <= 65536, let json = String(data: data, encoding: .utf8) else { throw AssistantFailure.tooLarge }
            results.append(["type": "function_call_output", "call_id": call.id, "output": json])
        }
        try Task.checkCancellation()
        rounds += 1; calls += batch.count; bytes = nextBytes; ids = nextIDs
        return results
    }
}

// Reconcile incremental arguments against done and final objects. No prefix is executable.
struct AssistantToolAssembly {
    private var items: [String: (id: String, name: String, arguments: String, done: Bool)] = [:]
    mutating func observe(_ event: [String: Any]) throws {
        switch event["type"] as? String {
        case "response.output_item.added":
            guard let item = event["item"] as? [String: Any] else { throw AssistantFailure.protocolViolation }
            guard item["type"] as? String == "function_call" else { return }
            guard items.count < 8, let key = item["id"] as? String, AssistantToolCall.validID(key), items[key] == nil,
                  let id = item["call_id"] as? String, AssistantToolCall.validID(id),
                  let name = item["name"] as? String, AssistantReadTool(rawValue: name) != nil,
                  item["arguments"] as? String == "" else { throw AssistantFailure.protocolViolation }
            items[key] = (id, name, "", false)
        case "response.function_call_arguments.delta", "response.function_call_arguments.done":
            guard let key = event["item_id"] as? String, var item = items[key], !item.done else { throw AssistantFailure.protocolViolation }
            if event["type"] as? String == "response.function_call_arguments.delta" {
                guard let delta = event["delta"] as? String, item.arguments.utf8.count + delta.utf8.count <= 1024 else { throw AssistantFailure.tooLarge }
                item.arguments += delta
            } else {
                guard let final = event["arguments"] as? String, final == item.arguments else { throw AssistantFailure.incomplete }
                item.done = true
            }
            items[key] = item
        default: break
        }
    }
    func validate(_ calls: [AssistantToolCall]) throws {
        guard calls.count == items.count else { throw AssistantFailure.incomplete }
        for call in calls {
            guard let item = items[call.itemID], item.done, item.id == call.id,
                  item.name == call.tool.rawValue, item.arguments == call.arguments else { throw AssistantFailure.incomplete }
        }
    }
}
