//
//  AutoSyncEnvironment.swift
//  AppShared
//

public import SwiftUI

/// Triggers an automatic sync when the user has enabled auto-sync and a sync
/// server is configured. Installed by `SyncFlowModifier`; a no-op elsewhere.
public struct AutoSyncTrigger: Sendable {
    private let handler: @MainActor @Sendable () -> Void

    public init(_ handler: @escaping @MainActor @Sendable () -> Void = {}) {
        self.handler = handler
    }

    @MainActor
    public func callAsFunction() {
        handler()
    }
}

extension EnvironmentValues {
    @Entry public var requestAutoSync = AutoSyncTrigger()
}
