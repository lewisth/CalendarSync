import Foundation

struct CalendarExport: Codable {
    let exportedAt: Date
    let windowStart: Date
    let windowEnd: Date
    let events: [CalendarEvent]
}

struct CalendarEvent: Codable {
    let id: String
    let subject: String
    let body: String?
    let location: String?
    let start: Date
    let end: Date
    let isAllDay: Bool
    let isRecurring: Bool?
    let busyStatus: String?
    let sensitivity: String?
    let organizer: String?
    let lastModified: Date?
}
