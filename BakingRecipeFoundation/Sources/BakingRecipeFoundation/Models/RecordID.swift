// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import CryptoKit
import Foundation
import BakingRecipeStrings
import GRDB
import SQLiteData

/// Primary key of `Recipe`, `Step` and `Ingredient`: a UUID stored as lowercase TEXT.
///
/// GRDB binds a plain `UUID` as a 16-byte BLOB, SQLiteData as lowercase TEXT. With a type of its own,
/// both libraries write and read the same representation.
public struct RecordID: Hashable, Sendable {
    public let uuid: UUID

    public init(_ uuid: UUID = UUID()) {
        self.uuid = uuid
    }

    /// The id that always belongs to `name` (a UUID version 5).
    ///
    /// The bundled example recipes get their ids this way, so they are the same records on every device.
    public init(name: String) {
        var hash = Insecure.SHA1()
        withUnsafeBytes(of: Self.namespace) { hash.update(bufferPointer: $0) }
        hash.update(data: Data(name.utf8))

        var bytes = Array(hash.finalize().prefix(16))
        bytes[6] = bytes[6] & 0x0f | 0x50 // version 5
        bytes[8] = bytes[8] & 0x3f | 0x80 // RFC 9562 variant
        self.init(bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) })
    }

    /// the app's own random namespace for `init(name:)`; changing it gives the example recipes new ids
    private static let namespace: uuid_t = (
        0x44, 0x4b, 0xed, 0x66, 0xc8, 0x3b, 0x42, 0xc4,
        0x8f, 0x22, 0x97, 0x10, 0x1f, 0x03, 0xeb, 0xc6
    )

    public init?(uuidString: String) {
        guard let uuid = UUID(uuidString: uuidString) else { return nil }
        self.uuid = uuid
    }

    /// the lowercase form, as it is stored in the database and used as the CloudKit record name
    public var uuidString: String {
        uuid.uuidString.lowercased()
    }
}

extension RecordID: CustomStringConvertible {
    public var description: String { uuidString }
}

// a single string, so that JSON and `Decodable` rows look like a plain UUID string
extension RecordID: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let id = RecordID(uuidString: string) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: RecordPath.invalidID(string))
        }
        self = id
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(uuidString)
    }
}

// MARK: - GRDB

extension RecordID: DatabaseValueConvertible {
    public var databaseValue: DatabaseValue {
        uuidString.databaseValue
    }

    public static func fromDatabaseValue(_ dbValue: DatabaseValue) -> RecordID? {
        String.fromDatabaseValue(dbValue).flatMap(RecordID.init(uuidString:))
    }
}

// MARK: - StructuredQueries

extension RecordID: QueryBindable {
    /// `.uuid` is bound as lowercase TEXT by SQLiteData's statement binding
    public var queryBinding: QueryBinding { .uuid(uuid) }

    public init(decoder: inout some QueryDecoder) throws {
        self.init(try UUID(decoder: &decoder))
    }
}

// MARK: - SQLiteData

extension RecordID: IdentifierStringConvertible {
    public init?(rawIdentifier: String) {
        self.init(uuidString: rawIdentifier)
    }

    public var rawIdentifier: String { uuidString }
}
