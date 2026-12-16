import FiftyPIFSKit
import Foundation
import TempoCore
import Testing
@testable import TempoMCP

struct TempoMCPBackendTests {
    let store: TaskStore
    let backend: TempoMCPBackend

    init() throws {
        store = try TaskStore.inMemory()
        backend = TempoMCPBackend(store: store)
    }

    func call(_ tool: String, _ args: [String: JSONValue] = [:], as client: String = "claude") async throws -> JSONValue {
        let out = try await backend.callTool(tool, arguments: MCPArguments(args), context: MCPCallContext(clientName: client))
        return try #require(out.structured)
    }

    @Test func addTaskLandsInIncomingAndDedupesBySourceRef() async throws {
        let a = try await call("add_task", ["title": "Send deck", "priority": 2, "source_ref": "x1"])
        #expect(a["incoming"] == true && a["source"] == "mcp")
        let b = try await call("add_task", ["title": "Send deck v2", "source_ref": "x1"])
        #expect(a["id"] == b["id"])
        let incoming = try await call("list_tasks", ["view": "incoming"])
        #expect(incoming["count"] == 1)
        #expect(incoming["tasks"]?.arrayValue?.first?["title"] == "Send deck v2")
    }

    @Test func updateAppliesOnlyToCallersOwnTasks() async throws {
        let mine = try await call("add_task", ["title": "Mine"])
        let id = try #require(mine["id"])
        let updated = try await call("update_task", ["id": id, "title": "Mine, renamed"])
        #expect(updated["title"] == "Mine, renamed")

        let other = try await call("update_task", ["id": id, "title": "Hijack", "reason": "because"], as: "someone-else")
        #expect(other["applied"] == false)
        let suggestions = try await store.suggestions()
        #expect(suggestions.count == 1 && suggestions[0].change.title == "Hijack" && suggestions[0].from == "someone-else")
    }

    @Test func completeAndUntick() async throws {
        let t = try await store.add(TempoTask(title: "Typed"))
        let done = try await call("complete_task", ["id": .string(t.id.uuidString)])
        #expect(done["status"] == "done")
        let undone = try await call("complete_task", ["id": .string(t.id.uuidString), "done": false])
        #expect(undone["status"] == "open")
    }

    @Test func validation() async throws {
        await #expect(throws: MCPToolError.self) { try await call("add_task", ["title": "x", "due": "soonish"]) }
        await #expect(throws: MCPToolError.self) { try await call("add_task", ["title": "x", "area": "Nope"]) }
        await #expect(throws: MCPToolError.self) { try await call("add_task", ["title": "x", "links": ["https://example.com"]]) }
        await #expect(throws: MCPToolError.self) { try await call("add_task", ["title": "x", "meta": ["tempo.next": "y"]]) }
        await #expect(throws: MCPToolError.self) { try await call("list_tasks", ["view": "everything"]) }
    }

    @Test func areasAndSuggest() async throws {
        let area = try await store.save(Area(name: "Travelodge"))
        let t = try await store.add(TempoTask(title: "Thing", areaID: area.id))
        let areas = try await call("list_areas")
        #expect(areas["areas"]?.arrayValue?.first?["open_tasks"] == 1)
        let view = try await call("list_tasks", ["view": "area", "area": "travelodge"])
        #expect(view["count"] == 1)
        _ = try await call("suggest", ["id": .string(t.id.uuidString), "change": ["subtasks": ["a", "b"]], "reason": "split"])
        #expect(try await store.suggestions().first?.change.subtasks == ["a", "b"])
    }

    @Test func catalogMatchesPlan() async {
        #expect(await backend.tools().map(\.name) == ["list_tasks", "list_areas", "add_task", "update_task", "complete_task", "suggest"])
    }
}
