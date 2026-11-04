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

struct PeerLinkTests {
    @Test("every command survives packing into a message")
    func commands() {
        for command in [PeerCommand.pause, .resume, .end, .discard] {
            #expect(PeerMessage.command(in: PeerMessage.message(for: command)) == command)
        }
        #expect(PeerMessage.command(in: ["command": "explode"]) == nil)
        #expect(PeerMessage.command(in: [:]) == nil)
    }

    @Test("a live snapshot survives packing, and a message without one has none")
    func live() {
        let sent = Date(timeIntervalSince1970: 1_700_000_000)
        let snapshot = PeerLive(isPaused: false, elapsedSeconds: 754, distanceKm: 2.5, sent: sent)
        #expect(PeerMessage.live(in: PeerMessage.message(for: snapshot)) == snapshot)
        #expect(PeerMessage.live(in: PeerMessage.message(for: .pause)) == nil)
    }

    @Test("a running snapshot keeps counting; a paused one stands still")
    func clock() {
        let sent = Date(timeIntervalSince1970: 1_700_000_000)
        let later = sent.addingTimeInterval(7)
        #expect(PeerLive(isPaused: false, elapsedSeconds: 100, distanceKm: 1, sent: sent).elapsed(at: later) == 107)
        #expect(PeerLive(isPaused: true, elapsedSeconds: 100, distanceKm: 1, sent: sent).elapsed(at: later) == 100)
    }
}
