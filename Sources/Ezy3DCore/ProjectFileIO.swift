import Foundation

public enum ProjectFileError: Error, LocalizedError {
    case unsupportedFormat
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "This file is not a valid ezy3D project (.ezy3d)."
        case .decodingFailed(let detail):
            return "Could not open ezy3D project: \(detail)"
        }
    }
}

public struct Ezy3DProjectEnvelope: Codable, Sendable {
    public var formatVersion: Int
    public var appVersion: String
    public var savedAt: Date
    public var document: DesignDocument

    public init(
        formatVersion: Int = 1,
        appVersion: String = "1.0",
        savedAt: Date = Date(),
        document: DesignDocument
    ) {
        self.formatVersion = formatVersion
        self.appVersion = appVersion
        self.savedAt = savedAt
        self.document = document
    }
}

public enum ProjectFileIO {
    public static let fileExtension = "ezy3d"

    public static func encode(document: DesignDocument) throws -> Data {
        let envelope = Ezy3DProjectEnvelope(document: document)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(envelope)
    }

    public static func decode(from data: Data) throws -> DesignDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let envelope = try? decoder.decode(Ezy3DProjectEnvelope.self, from: data) {
            return envelope.document
        }
        // Fallback: allow decoding a bare DesignDocument JSON payload directly
        do {
            return try decoder.decode(DesignDocument.self, from: data)
        } catch {
            throw ProjectFileError.decodingFailed(error.localizedDescription)
        }
    }

    public static func save(document: DesignDocument, to url: URL) throws {
        let data = try encode(document: document)
        try data.write(to: url, options: .atomic)
    }

    public static func load(from url: URL) throws -> DesignDocument {
        let data = try Data(contentsOf: url)
        var doc = try decode(from: data)
        let baseName = url.deletingPathExtension().lastPathComponent
        if !baseName.isEmpty {
            doc.name = baseName
        }
        return doc
    }
}
