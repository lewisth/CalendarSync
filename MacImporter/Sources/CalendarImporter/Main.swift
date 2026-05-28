import ArgumentParser
import Foundation
import Logging

@main
struct CalendarImporter: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Imports Exchange calendar events from S3 into Apple Calendar",
        version: "1.0.0"
    )

    @Flag(name: .long, help: "Run once and exit instead of looping")
    var once = false

    func run() async throws {
        var logger = Logger(label: "com.calendarsync.importer")
        logger.logLevel = .info

        logger.info("Calendar Importer starting")

        // Load config
        let config: AppConfig
        do {
            config = try AppConfig.load()
        } catch {
            logger.error("Failed to load config: \(error)")
            return
        }

        // Set up services
        let downloader = S3Downloader(config: config.aws)
        let writer = CalendarWriter(calendarName: config.sync.calendarName, logger: logger)

        // Request calendar access
        do {
            try await writer.requestAccess()
            logger.info("Calendar access granted")
        } catch {
            logger.error("Calendar access denied: \(error)")
            logger.error("Grant access in System Settings > Privacy & Security > Calendars")
            return
        }

        let intervalSeconds = config.sync.intervalMinutes * 60

        if once {
            try await runSync(downloader: downloader, writer: writer, logger: logger)
        } else {
            logger.info("Running every \(config.sync.intervalMinutes) minutes. Press Ctrl+C to stop.")

            // Install signal handler for graceful shutdown
            let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
            let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
            signal(SIGINT, SIG_IGN)
            signal(SIGTERM, SIG_IGN)

            var shouldStop = false

            sigintSource.setEventHandler {
                logger.info("Received interrupt, shutting down...")
                shouldStop = true
            }
            sigtermSource.setEventHandler {
                logger.info("Received terminate, shutting down...")
                shouldStop = true
            }
            sigintSource.resume()
            sigtermSource.resume()

            while !shouldStop {
                do {
                    try await runSync(downloader: downloader, writer: writer, logger: logger)
                } catch {
                    logger.error("Sync failed: \(error). Will retry in \(config.sync.intervalMinutes) minutes.")
                }

                // Sleep in small increments so we can check shouldStop
                let sleepEnd = Date().addingTimeInterval(Double(intervalSeconds))
                while Date() < sleepEnd && !shouldStop {
                    try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
                }
            }

            sigintSource.cancel()
            sigtermSource.cancel()
        }

        try await downloader.shutdown()
        logger.info("Calendar Importer stopped")
    }

    private func runSync(
        downloader: S3Downloader,
        writer: CalendarWriter,
        logger: Logger
    ) async throws {
        logger.info("Starting sync cycle at \(Date())")

        // Download from S3
        let export = try await downloader.download()
        logger.info("Downloaded \(export.events.count) events (exported at \(export.exportedAt))")

        // Write to Apple Calendar
        let result = try writer.sync(export: export)
        logger.info("Sync complete. \(result)")
    }
}
