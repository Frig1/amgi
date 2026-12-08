//
//  BrowsePreferences.swift
//  AppCore
//

public import Foundation

public enum BrowsePreferences {
    public enum Keys {
        public static let visibleColumns = "browse_pref_visible_columns_v1"
        public static let sortColumn = "browse_pref_sort_column_v1"
        public static let sortDescending = "browse_pref_sort_descending_v1"
    }

    public static let defaultVisibleColumns: [String] = ["note", "deck", "noteTags"]

    public static func loadVisibleColumns() -> [String] {
        UserDefaults.standard.stringArray(forKey: Keys.visibleColumns) ?? defaultVisibleColumns
    }

    public static func saveVisibleColumns(_ columns: [String]) {
        UserDefaults.standard.set(columns, forKey: Keys.visibleColumns)
    }

    public static func loadSortColumn() -> String {
        UserDefaults.standard.string(forKey: Keys.sortColumn) ?? ""
    }

    public static func saveSortColumn(_ key: String) {
        UserDefaults.standard.set(key, forKey: Keys.sortColumn)
    }

    public static func loadSortDescending() -> Bool {
        if UserDefaults.standard.object(forKey: Keys.sortDescending) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: Keys.sortDescending)
    }

    public static func saveSortDescending(_ descending: Bool) {
        UserDefaults.standard.set(descending, forKey: Keys.sortDescending)
    }
}
