import XCTest
@testable import Gaca

/// Ported from gaca-android ReminderTest, plus the card wording and the wire format.
final class ReminderTests: XCTestCase {
    private func at(_ s: String) -> Date { WireDate.parse(s)! }

    private func message(_ id: String, _ role: String, _ when: String) -> Message {
        Message(id: id, sessionId: "s1", role: role, content: "", createdAt: at(when), attachments: nil,
                displayContent: nil, artifacts: nil, activity: nil)
    }

    private func reminder(_ id: String, created: String, due: String? = "2026-11-23T15:00:00Z", kind: String = "chat",
                          session: String? = nil, state: String = "pending") -> Reminder {
        Reminder(id: id, text: "Call the dentist", dueAt: due.map(at), state: state,
                 source: ReminderSource(kind: kind, sessionId: session), createdAt: at(created))
    }

    private lazy var chat = [
        message("u1", "user", "2026-11-22T10:00:00Z"),
        message("a1", "assistant", "2026-11-22T10:00:20Z"),
        message("u2", "user", "2026-11-22T10:05:00Z"),
        message("a2", "assistant", "2026-11-22T10:05:30Z"),
    ]

    func testAReminderBelongsToTheReplyWhoseTurnItWasMadeIn() {
        let result = Reminders.byReply(messages: chat, reminders: [reminder("r1", created: "2026-11-22T10:00:10Z"),
                                                                    reminder("r2", created: "2026-11-22T10:05:12Z")], sessionId: "s1")
        XCTAssertEqual(result["a1"]?.map(\.id), ["r1"])
        XCTAssertEqual(result["a2"]?.map(\.id), ["r2"])
    }

    func testOneMadeBetweenTurnsOrLongBeforeMatchesNothing() {
        let result = Reminders.byReply(messages: chat, reminders: [reminder("r1", created: "2026-11-22T10:03:00Z"),
                                                                    reminder("r2", created: "2026-11-21T09:00:00Z")], sessionId: "s1")
        XCTAssertTrue(result.isEmpty)
    }

    func testAReminderFromAnotherChatOrFromAnAlertIsNeverMatched() {
        let result = Reminders.byReply(messages: chat, reminders: [reminder("r1", created: "2026-11-22T10:00:10Z", session: "other"),
                                                                    reminder("r2", created: "2026-11-22T10:00:10Z", kind: "alert")], sessionId: "s1")
        XCTAssertTrue(result.isEmpty)
    }

    func testOneNamingThisChatIsMatchedAndOneNamingNoneIsMatchedByTime() {
        let result = Reminders.byReply(messages: chat, reminders: [reminder("r1", created: "2026-11-22T10:00:10Z", session: "s1"),
                                                                    reminder("r2", created: "2026-11-22T10:00:11Z")], sessionId: "s1")
        XCTAssertEqual(result["a1"]?.map(\.id), ["r1", "r2"])
    }

    func testTheSlackCoversAReminderWrittenJustAfterTheReplyWasStored() {
        let result = Reminders.byReply(messages: chat, reminders: [reminder("r1", created: "2026-11-22T10:00:22Z")], sessionId: "s1")
        XCTAssertEqual(result["a1"]?.map(\.id), ["r1"])
    }

    func testTheTimeLabelSaysTodayAndTomorrowInPlainWords() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let now = at("2026-11-22T08:00:00Z")
        XCTAssertTrue(Reminders.whenLabel(at("2026-11-22T18:00:00Z"), now: now, calendar: utc).hasPrefix("Today "))
        XCTAssertTrue(Reminders.whenLabel(at("2026-11-23T10:00:00Z"), now: now, calendar: utc).hasPrefix("Tomorrow "))
        let later = Reminders.whenLabel(at("2026-11-27T10:00:00Z"), now: now, calendar: utc, locale: Locale(identifier: "en_US"))
        XCTAssertTrue(later.hasPrefix("Fri, Nov 27"), later)
    }

    func testTheCardWording() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let now = at("2026-11-22T08:00:00Z")
        let timed = reminder("r", created: "2026-11-22T07:00:00Z", due: "2026-11-23T10:00:00Z")
        let set = Reminders.card(timed, undo: nil, now: now, calendar: utc)
        XCTAssertTrue(set.subtitle.hasPrefix("Alert set for Tomorrow "))
        XCTAssertTrue(set.subtitle.hasSuffix(" · delivered within half an hour"))
        XCTAssertTrue(set.offersUndo)
        XCTAssertEqual(set.undoLabel, "Undo")

        let note = reminder("n", created: "2026-11-22T07:00:00Z", due: nil)
        XCTAssertTrue(note.isNote)
        XCTAssertEqual(Reminders.card(note, undo: nil).subtitle, "Saved for later · kept 30 days · won't alert you")

        let fired = reminder("f", created: "2026-11-22T07:00:00Z", state: "fired")
        XCTAssertEqual(Reminders.card(fired, undo: nil).subtitle, "Already sent. Find it in Alerts.")
        XCTAssertFalse(Reminders.card(fired, undo: nil).offersUndo)
        // A failed Undo on one that has since fired says it was sent, not that cancelling failed.
        XCTAssertFalse(Reminders.card(fired, undo: .failed).failed)

        let cancelled = Reminders.card(timed, undo: .done)
        XCTAssertTrue(cancelled.cancelled)
        XCTAssertEqual(cancelled.subtitle, "Cancelled")
        XCTAssertFalse(cancelled.offersUndo)
        XCTAssertTrue(Reminders.card(reminder("c", created: "2026-11-22T07:00:00Z", state: "cancelled"), undo: nil).cancelled)

        let failed = Reminders.card(timed, undo: .failed)
        XCTAssertEqual(failed.subtitle, "Couldn't cancel it. Still set.")
        XCTAssertEqual(failed.undoLabel, "Retry")
        XCTAssertTrue(Reminders.card(timed, undo: .working).working)
    }

    func testDecodesTheAPIsReminderOut() throws {
        let json = """
        {"reminders":[{"id":"rm_1","text":"Call the dentist","kind":"timed","due_at":"2026-11-23T15:00:00Z",
          "explicit_time":true,"state":"pending","source":{"kind":"chat","crew":"hermes","session_id":"s1","alert_id":null},
          "created_at":"2026-11-22T10:00:10.123456Z","expires_at":null,"alert_id":null},
         {"id":"rm_2","text":"Look at gutters","kind":"note","due_at":null,"state":"pending","source":{"kind":"alert","alert_id":"al_9"},
          "created_at":"2026-11-22T10:00:10+00:00"}]}
        """
        let list = try APIClient.decoder.decode(ReminderList.self, from: Data(json.utf8))
        XCTAssertEqual(list.reminders.count, 2)
        XCTAssertEqual(list.reminders[0].sessionId, "s1")
        XCTAssertNotNil(list.reminders[0].dueAt)
        XCTAssertNotNil(list.reminders[0].createdAt)
        XCTAssertTrue(list.reminders[1].isNote)
        XCTAssertEqual(list.reminders[1].sourceAlertId, "al_9")
        XCTAssertEqual(list.reminders[1].source.kind, "alert")
    }
}
