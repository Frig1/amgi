//
//  AutoSyncEnvironment.swift
//  AppShared
//

import Foundation
package import SwiftUI

/// Triggers an automatic sync when the user has enabled auto-sync and a sync
/// server is configured. Installed by `SyncFlowModifier`; a no-op elsewhere.
///
/// Carries a value-typed identity (`Equatable`) so SwiftUI does not invalidate
/// readers of `\.requestAutoSync` on every root body evaluation when the host
/// passes a stable token (such as `ObjectIdentifier(toast)`).
package struct AutoSyncTrigger: Equatable, Sendable {
    private enum Identity: Equatable, Sendable {
        case uninstalled
        case token(ObjectIdentifier)
        case unique(UUID)
    }

    private let identity: Identity
    private let handler: @MainActor @Sendable () -> Void

    /// The uninstalled trigger: calling it does nothing.
    package init() {
        self.identity = .uninstalled
        self.handler = {}
    }

    package init(_ handler: @escaping @MainActor @Sendable () -> Void) {
        self.identity = .unique(UUID())
        self.handler = handler
    }

    package init(id: ObjectIdentifier, _ handler: @escaping @MainActor @Sendable () -> Void) {
        self.identity = .token(id)
        self.handler = handler
    }

    package var isInstalled: Bool {
        identity != .uninstalled
    }

    @MainActor
    package func callAsFunction() {
        handler()
    }

    package static func == (lhs: AutoSyncTrigger, rhs: AutoSyncTrigger) -> Bool {
        lhs.identity == rhs.identity
    }
}

extension EnvironmentValues {
    @Entry package var requestAutoSync = AutoSyncTrigger()
}
