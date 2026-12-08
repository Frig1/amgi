//
//  SavedSearchStore.swift
//  AppCore
//

public import Foundation

public struct SavedSearch: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var query: String

    public init(id: UUID = UUID(), name: String, query: String) {
        self.id = id
        self.name = name
        self.query = query
    }
}

public enum SavedSearchStore {
    private static let key = "browse_saved_searches_v1"

    public static func load() -> [SavedSearch] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([SavedSearch].self, from: data)
        else {
            return []
        }
        return decoded
    }

    public static func save(_ searches: [SavedSearch]) {
        guard let data = try? JSONEncoder().encode(searches) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    @discardableResult
    public static func add(name: String, query: String) -> [SavedSearch] {
        var current = load()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedQuery.isEmpty else { return current }
        current.removeAll { $0.name == trimmedName || $0.query == trimmedQuery }
        current.insert(SavedSearch(name: trimmedName, query: trimmedQuery), at: 0)
        save(current)
        return current
    }

    @discardableResult
    public static func remove(id: UUID) -> [SavedSearch] {
        var current = load()
        current.removeAll { $0.id == id }
        save(current)
        return current
    }
}
