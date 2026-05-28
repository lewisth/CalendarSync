import Foundation

struct AppConfig: Codable {
    let aws: AWSConfig
    let sync: SyncConfig

    struct AWSConfig: Codable {
        let bucketName: String
        let region: String
        let accessKey: String
        let secretKey: String
        let objectKey: String
    }

    struct SyncConfig: Codable {
        let intervalMinutes: Int
        let calendarName: String
    }

    /// Loads config from ~/.calendar-importer/config.json
    static func load() throws -> AppConfig {
        let homeDir = FileManager.default.homeDirectoryForCurrentUser
        let configPath = homeDir
            .appendingPathComponent(".calendar-importer")
            .appendingPathComponent("config.json")

        guard FileManager.default.fileExists(atPath: configPath.path) else {
            // Write a template config
            let templateDir = configPath.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: templateDir, withIntermediateDirectories: true)

            let template = AppConfig(
                aws: AWSConfig(
                    bucketName: "your-calendar-sync-bucket",
                    region: "eu-west-2",
                    accessKey: "",
                    secretKey: "",
                    objectKey: "calendar/events.json"
                ),
                sync: SyncConfig(
                    intervalMinutes: 60,
                    calendarName: "Work Calendar"
                )
            )

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(template)
            try data.write(to: configPath)

            print("Created template config at: \(configPath.path)")
            print("Please edit it with your AWS credentials and preferences, then run again.")
            Foundation.exit(1)
        }

        let data = try Data(contentsOf: configPath)
        return try JSONDecoder().decode(AppConfig.self, from: data)
    }
}
