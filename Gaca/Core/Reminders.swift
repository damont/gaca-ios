import Foundation

// Reminders (gaca/docs/reminders.md, "In the app"; gaca-android Reminder.kt). The API keeps, delivers and expires
// them; the app only shows the little card under the reply that made one, with Undo, and Undo on a finished
// "Alert me…" action. There is no list of reminders in the app.

/// Where a reminder came from. Advisory: the app only uses it to find the reminders one reply or alert made.
struct ReminderSource: Decodable, Sendable, Hashable {
    var kind: String = "agent"
    var crew: String? = nil
    var sessionId: String? = nil
    var alertId: String? = nil

    init(kind: String = "agent", crew: String? = nil, sessionId: String? = nil, alertId: String? = nil) {
        self.kind = kind; self.crew = crew; self.sessionId = sessionId; self.alertId = alertId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "agent"
        crew = try c.decodeIfPresent(String.self, forKey: .crew)
        sessionId = try c.decodeIfPresent(String.self, forKey: .sessionId)
        alertId = try c.decodeIfPresent(String.self, forKey: .alertId)
    }

    private enum CodingKeys: String, CodingKey { case kind, crew, sessionId, alertId }
}

/// A reminder, or a "later" note when `dueAt` is nil (it never pings).
struct Reminder: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let text: String
    let dueAt: Date?
    /// pending, fired, done, cancelled or expired.
    let state: String
    let source: ReminderSource
    let createdAt: Date?

    var isNote: Bool { dueAt == nil }
    var sessionId: String? { source.sessionId }
    var sourceAlertId: String? { source.alertId }

    init(id: String, text: String, dueAt: Date?, state: String, source: ReminderSource = .init(), createdAt: Date?) {
        self.id = id; self.text = text; self.dueAt = dueAt; self.state = state; self.source = source; self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        dueAt = try? c.decodeIfPresent(Date.self, forKey: .dueAt)
        state = try c.decode(String.self, forKey: .state)
        source = (try? c.decodeIfPresent(ReminderSource.self, forKey: .source)) ?? ReminderSource()
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
    }

    private enum CodingKeys: String, CodingKey { case id, text, dueAt, state, source, createdAt }
}

struct ReminderList: Decodable, Sendable {
    var reminders: [Reminder] = []
}

/// The only change the app makes: `cancelled`, from Undo.
struct ReminderUpdate: Encodable {
    let state: String
}

/// Where tapping Undo on a reminder has got to. Absent means untouched.
enum ReminderUndo: Sendable, Equatable { case working, done, failed }

extension APIClient {
    /// `state=open` is pending plus fired. The app never lists reminders on a screen of its own.
    func openReminders() async throws -> [Reminder] {
        let list: ReminderList = try await send("GET", "reminders", query: [URLQueryItem(name: "state", value: "open")])
        return list.reminders
    }

    func cancelReminder(_ id: String) async throws -> Reminder {
        try await send("PATCH", "reminders/\(id.urlPath)", json: ReminderUpdate(state: "cancelled"))
    }
}

enum Reminders {
    /// Slack for the clock difference between the reminder being written and the reply being stored.
    static let slack: TimeInterval = 3

    /// Which reminders each assistant reply made, by message id. The agent does not know its chat's id, so a reminder
    /// belongs to the reply whose turn it was created in: after your message, up to the reply. One that names a
    /// different chat is never matched, and one suggested from an alert is not a chat's.
    static func byReply(messages: [Message], reminders: [Reminder], sessionId: String) -> [String: [Reminder]] {
        let eligible = reminders.filter {
            $0.source.kind != "alert" && ($0.sessionId == nil || $0.sessionId == sessionId) && $0.createdAt != nil
        }
        guard !eligible.isEmpty else { return [:] }
        var result: [String: [Reminder]] = [:]
        var promptAt: Date?
        for message in messages {
            if message.role == "user" {
                promptAt = message.createdAt
            } else if message.role == "assistant", let promptAt {
                let from = promptAt.addingTimeInterval(-slack), to = message.createdAt.addingTimeInterval(slack)
                let made = eligible.filter { (from...to).contains($0.createdAt!) }
                if !made.isEmpty { result[message.id] = made }
            }
        }
        return result
    }

    /// "Tomorrow 10:00 AM": the day in plain words when it is close, then the time.
    static func whenLabel(_ due: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let time = due.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
        let day: String
        if calendar.isDate(due, inSameDayAs: now) {
            day = "Today"
        } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(due, inSameDayAs: tomorrow) {
            day = "Tomorrow"
        } else {
            day = due.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated).month(.abbreviated).day())
        }
        return "\(day) \(time)"
    }

    /// What the card under a reply says. `undo` is what tapping Undo has done so far.
    struct Card: Equatable {
        let cancelled: Bool
        let sent: Bool
        let failed: Bool
        let working: Bool
        let subtitle: String
        /// Undo (or Retry after a failure) is offered.
        var offersUndo: Bool { !cancelled && !sent }
        var undoLabel: String { failed ? "Retry" : "Undo" }
    }

    static func card(_ r: Reminder, undo: ReminderUndo?, now: Date = .now, calendar: Calendar = .current) -> Card {
        let cancelled = undo == .done || r.state == "cancelled"
        let sent = !cancelled && (r.state == "fired" || r.state == "done")
        let failed = undo == .failed && !sent
        let subtitle: String
        if cancelled { subtitle = "Cancelled" }
        else if sent { subtitle = "Already sent. Find it in Alerts." }
        else if failed { subtitle = "Couldn't cancel it. Still set." }
        else if let due = r.dueAt { subtitle = "Alert set for \(whenLabel(due, now: now, calendar: calendar)) · delivered within half an hour" }
        else { subtitle = "Saved for later · kept 30 days · won't alert you" }
        return Card(cancelled: cancelled, sent: sent, failed: failed, working: undo == .working, subtitle: subtitle)
    }
}
