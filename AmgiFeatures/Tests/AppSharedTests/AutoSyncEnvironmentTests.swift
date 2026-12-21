//
//  AutoSyncEnvironmentTests.swift
//  AppSharedTests
//

import Testing
import SwiftUI
@testable import AppShared

@Suite @MainActor struct AutoSyncEnvironmentTests {
    @Test func defaultTriggerIsNotInstalled() {
        #expect(EnvironmentValues().requestAutoSync.isInstalled == false)
    }

    @Test func triggersWithSameTokenCompareEqual() {
        final class Token {}
        let token = Token()
        let first = AutoSyncTrigger(id: ObjectIdentifier(token)) {}
        let second = AutoSyncTrigger(id: ObjectIdentifier(token)) {}
        #expect(first == second)
        #expect(first.isInstalled)
    }

    @Test func triggersWithDifferentTokensDiffer() {
        final class Token {}
        let first = AutoSyncTrigger(id: ObjectIdentifier(Token())) {}
        let second = AutoSyncTrigger(id: ObjectIdentifier(Token())) {}
        #expect(first != second)
    }

    @Test func triggerInvokesHandler() {
        @MainActor final class Counter { var count = 0 }
        let counter = Counter()
        let trigger = AutoSyncTrigger { counter.count += 1 }
        trigger()
        #expect(counter.count == 1)
        #expect(trigger.isInstalled)
    }
}
