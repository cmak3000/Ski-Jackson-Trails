import Testing
import Foundation
@testable import JSTFTrails

struct PeerRecordingTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("a device that is recording sends its start time and the other reads it back")
    func roundTrip() {
        let start = now.addingTimeInterval(-600)
        let sent = PeerRecording.context(key: PeerRecording.watchKey, recordingSince: start)
        #expect(PeerRecording.recordingSince(in: sent, key: PeerRecording.watchKey, now: now) == start)
    }

    @Test("a device that stopped sends zero, which reads as not recording")
    func stopped() {
        let sent = PeerRecording.context(key: PeerRecording.phoneKey, recordingSince: nil)
        #expect(PeerRecording.recordingSince(in: sent, key: PeerRecording.phoneKey, now: now) == nil)
    }

    @Test("the other device's key is ignored")
    func otherKey() {
        let sent = PeerRecording.context(key: PeerRecording.watchKey, recordingSince: now)
        #expect(PeerRecording.recordingSince(in: sent, key: PeerRecording.phoneKey, now: now) == nil)
    }

    @Test("an old recording state (the other device probably crashed) is ignored")
    func stale() {
        let old = now.addingTimeInterval(-(PeerRecording.staleAfter + 60))
        let sent = PeerRecording.context(key: PeerRecording.watchKey, recordingSince: old)
        #expect(PeerRecording.recordingSince(in: sent, key: PeerRecording.watchKey, now: now) == nil)
    }
}
