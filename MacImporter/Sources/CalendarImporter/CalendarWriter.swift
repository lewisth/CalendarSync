import EventKit
import Foundation
import Logging

class CalendarWriter {
    private let store = EKEventStore()
    private let calendarName: String
    private let logger: Logger

    /// Key used in EKEvent.notes to store our sync ID
    private static let syncIdPrefix = "[SyncID:"
    private static let syncIdSuffix = "]"

    init(calendarName: String, logger: Logger) {
        self.calendarName = calendarName
        self.logger = logger
    }

    // MARK: - Access

    func requestAccess() async throws {
        if #available(macOS 14.0, *) {
            let granted = try await store.requestFullAccessToEvents()
            guard granted else { throw ImporterError.eventKitAccessDenied }
        } else {
            let granted = try await store.requestAccess(to: .event)
            guard granted else { throw ImporterError.eventKitAccessDenied }
        }
    }

    // MARK: - Sync

    func sync(export: CalendarExport) throws -> SyncResult {
        let calendar = try findOrCreateCalendar()
        var result = SyncResult()

        // Get all existing events in our sync window from our calendar
        let predicate = store.predicateForEvents(
            withStart: export.windowStart,
            end: export.windowEnd,
            calendars: [calendar]
        )
        let existingEvents = store.events(matching: predicate)

        // Build lookup of existing synced events by their sync ID
        var existingBySyncId: [String: EKEvent] = [:]
        for event in existingEvents {
            if let syncId = extractSyncId(from: event) {
                existingBySyncId[syncId] = event
            }
        }

        // Track which sync IDs are still present in the export
        var activeSyncIds = Set<String>()

        for calEvent in export.events {
            activeSyncIds.insert(calEvent.id)

            if let existing = existingBySyncId[calEvent.id] {
                // Update if changed
                if needsUpdate(existing: existing, source: calEvent) {
                    applyEventData(to: existing, from: calEvent, calendar: calendar)
                    try store.save(existing, span: .thisEvent, commit: false)
                    result.updated += 1
                    logger.info("Updated: \(calEvent.subject)")
                } else {
                    result.unchanged += 1
                }
            } else {
                // Create new
                let newEvent = EKEvent(eventStore: store)
                applyEventData(to: newEvent, from: calEvent, calendar: calendar)
                try store.save(newEvent, span: .thisEvent, commit: false)
                result.created += 1
                logger.info("Created: \(calEvent.subject)")
            }
        }

        // Delete events that are no longer in the export
        for (syncId, event) in existingBySyncId {
            if !activeSyncIds.contains(syncId) {
                try store.remove(event, span: .thisEvent, commit: false)
                result.deleted += 1
                logger.info("Deleted: \(event.title ?? "unknown")")
            }
        }

        // Commit all changes at once
        try store.commit()

        return result
    }

    // MARK: - Calendar Management

    private func findOrCreateCalendar() throws -> EKCalendar {
        // Look for existing calendar with our name
        let calendars = store.calendars(for: .event)
        if let existing = calendars.first(where: { $0.title == calendarName }) {
            return existing
        }

        // Create new calendar
        let newCalendar = EKCalendar(for: .event, eventStore: store)
        newCalendar.title = calendarName

        // Use the default local source, or iCloud if available
        let sources = store.sources
        let preferredSource = sources.first(where: { $0.sourceType == .local })
            ?? sources.first(where: { $0.sourceType == .calDAV })
            ?? sources.first

        guard let source = preferredSource else {
            throw ImporterError.calendarNotFound("No calendar source available")
        }

        newCalendar.source = source

        // Set a distinctive colour (blue)
        newCalendar.cgColor = CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1.0)

        try store.saveCalendar(newCalendar, commit: true)
        logger.info("Created calendar: \(calendarName)")
        return newCalendar
    }

    // MARK: - Event Data

    private func applyEventData(to event: EKEvent, from source: CalendarEvent, calendar: EKCalendar) {
        event.calendar = calendar
        event.title = source.subject
        event.location = source.location
        event.isAllDay = source.isAllDay

        if source.isAllDay {
            event.startDate = source.start
            event.endDate = source.end
        } else {
            event.startDate = source.start
            event.endDate = source.end
        }

        // Store sync ID and body in notes
        var notes = ""
        notes += "\(Self.syncIdPrefix)\(source.id)\(Self.syncIdSuffix)\n"
        if let organizer = source.organizer {
            notes += "Organizer: \(organizer)\n"
        }
        if let body = source.body, !body.isEmpty {
            notes += "\n\(body)"
        }
        event.notes = notes
    }

    private func extractSyncId(from event: EKEvent) -> String? {
        guard let notes = event.notes,
              let startRange = notes.range(of: Self.syncIdPrefix),
              let endRange = notes.range(of: Self.syncIdSuffix, range: startRange.upperBound..<notes.endIndex)
        else {
            return nil
        }
        return String(notes[startRange.upperBound..<endRange.lowerBound])
    }

    private func needsUpdate(existing: EKEvent, source: CalendarEvent) -> Bool {
        if existing.title != source.subject { return true }
        if existing.location != source.location { return true }
        if existing.isAllDay != source.isAllDay { return true }

        // Compare dates with a small tolerance (1 second)
        let tolerance: TimeInterval = 1.0
        if abs(existing.startDate.timeIntervalSince(source.start)) > tolerance { return true }
        if abs(existing.endDate.timeIntervalSince(source.end)) > tolerance { return true }

        return false
    }
}

// MARK: - Sync Result

struct SyncResult: CustomStringConvertible {
    var created = 0
    var updated = 0
    var deleted = 0
    var unchanged = 0

    var description: String {
        "Created: \(created), Updated: \(updated), Deleted: \(deleted), Unchanged: \(unchanged)"
    }
}
