import Foundation
import SotoS3

class S3Downloader {
    private let s3: S3
    private let client: AWSClient
    private let bucketName: String
    private let objectKey: String

    init(config: AppConfig.AWSConfig) {
        self.client = AWSClient(
            credentialProvider: .static(
                accessKeyId: config.accessKey,
                secretAccessKey: config.secretKey
            )
        )
        self.s3 = S3(client: client, region: .init(rawValue: config.region))
        self.bucketName = config.bucketName
        self.objectKey = config.objectKey
    }

    func download() async throws -> CalendarExport {
        let request = S3.GetObjectRequest(
            bucket: bucketName,
            key: objectKey
        )

        let response = try await s3.getObject(request)

        guard let body = response.body,
              let data = try await body.collect(upTo: 10 * 1024 * 1024) else {
            throw ImporterError.emptyResponse
        }

        let bytes = Data(buffer: data)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(CalendarExport.self, from: bytes)
    }

    func shutdown() async throws {
        try await client.shutdown()
    }
}

enum ImporterError: Error, CustomStringConvertible {
    case emptyResponse
    case calendarNotFound(String)
    case eventKitAccessDenied

    var description: String {
        switch self {
        case .emptyResponse:
            return "Empty response from S3"
        case .calendarNotFound(let name):
            return "Calendar '\(name)' not found in EventKit"
        case .eventKitAccessDenied:
            return "Calendar access denied. Grant access in System Settings > Privacy & Security > Calendars"
        }
    }
}
