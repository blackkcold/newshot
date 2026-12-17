import Foundation
import Testing

@testable import HistoryCore

/// 锁定「源记录在移动/改写之前，派生存储先收到同一个 id 列表」这一契约。
///
/// `DerivedInvalidationDoor` 是删除与派生数据之间唯一的通道：如果它漏调、少传 id
/// 或传错 subject，已删除条目的标题、段落与搜索项就会继续被读出。所以这些测试都用
/// 独立实例，不碰 `.shared`，也不依赖真实历史目录。
struct DerivedInvalidationDoorTests {
    @Test func registeredHandlerReceivesTheSameIdentifiersAndSubject() {
        let door = DerivedInvalidationDoor()
        let recorder = InvalidationRecorder()
        door.register { ids, subject, reason in
            recorder.record(ids: ids, subject: subject, reason: reason)
        }

        let first = UUID()
        let second = UUID()
        door.invalidate([first, second], subject: .screenshot, reason: .trash)

        #expect(recorder.deliveryCount == 1)
        #expect(recorder.ids == [first, second])
        #expect(recorder.ids.first == first)
        #expect(recorder.subject == .screenshot)
        #expect(recorder.reason == .trash)
    }

    @Test func everyRegisteredHandlerSeesTheSameInvalidation() {
        let door = DerivedInvalidationDoor()
        let first = InvalidationRecorder()
        let second = InvalidationRecorder()
        door.register { ids, subject, reason in
            first.record(ids: ids, subject: subject, reason: reason)
        }
        door.register { ids, subject, reason in
            second.record(ids: ids, subject: subject, reason: reason)
        }

        let id = UUID()
        door.invalidate([id], subject: .recording, reason: .imageRevision)

        #expect(first.ids == [id])
        #expect(second.ids == [id])
        #expect(first.subject == .recording)
        #expect(second.subject == .recording)
        #expect(first.reason == .imageRevision)
        #expect(second.reason == .imageRevision)
    }

    @Test func emptyIdentifiersNeverReachAHandler() {
        let door = DerivedInvalidationDoor()
        let recorder = InvalidationRecorder()
        door.register { ids, subject, reason in
            recorder.record(ids: ids, subject: subject, reason: reason)
        }

        door.invalidate([], subject: .screenshot, reason: .trash)

        #expect(recorder.deliveryCount == 0)
        #expect(recorder.ids.isEmpty)
        #expect(recorder.subject == nil)
    }

    @Test func unregisterStopsDeliveries() {
        let door = DerivedInvalidationDoor()
        let recorder = InvalidationRecorder()
        let token = door.register { ids, subject, reason in
            recorder.record(ids: ids, subject: subject, reason: reason)
        }

        let before = UUID()
        door.invalidate([before], subject: .screenshot, reason: .trash)
        #expect(recorder.ids == [before])

        door.unregister(token)
        door.invalidate([UUID()], subject: .screenshot, reason: .restoreOriginal)

        // 取消注册之后不再有任何一次投递，计数停在 1。
        #expect(recorder.deliveryCount == 1)
        #expect(recorder.ids == [before])
        #expect(recorder.reason == .trash)
        #expect(door.handlerCount == 0)
    }

    @Test func handlerCountTracksRegistrationAndRemoval() {
        let door = DerivedInvalidationDoor()

        #expect(door.handlerCount == 0)

        let first = door.register { _, _, _ in }
        let second = door.register { _, _, _ in }
        #expect(door.handlerCount == 2)
        #expect(first != second)

        door.unregister(first)
        #expect(door.handlerCount == 1)

        door.unregister(second)
        #expect(door.handlerCount == 0)

        // 重复注销是安全的，也不会把计数减成负数。
        door.unregister(first)
        #expect(door.handlerCount == 0)
    }
}

/// 记录回调内容的加锁盒子：回调是 `@Sendable`，不能捕获可变局部变量。
private final class InvalidationRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storedIDs: [UUID] = []
    private var storedSubject: DerivedInvalidationSubject?
    private var storedReason: DerivedInvalidationDoor.Reason?
    private var deliveries = 0

    var ids: [UUID] {
        lock.lock()
        defer { lock.unlock() }
        return storedIDs
    }

    var subject: DerivedInvalidationSubject? {
        lock.lock()
        defer { lock.unlock() }
        return storedSubject
    }

    var reason: DerivedInvalidationDoor.Reason? {
        lock.lock()
        defer { lock.unlock() }
        return storedReason
    }

    var deliveryCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return deliveries
    }

    func record(
        ids: [UUID],
        subject: DerivedInvalidationSubject,
        reason: DerivedInvalidationDoor.Reason
    ) {
        lock.lock()
        defer { lock.unlock() }
        deliveries += 1
        storedIDs = ids
        storedSubject = subject
        storedReason = reason
    }
}
