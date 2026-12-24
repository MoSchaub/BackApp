// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import GRDB
import Testing
@testable import BakingRecipeFoundation

@Suite("RecordID")
struct RecordIDTests {

    @Test("New ids differ, the same name always gives the same id")
    func namedIDs() {
        #expect(RecordID() != RecordID())
        #expect(RecordID(name: "1en") != RecordID(name: "2en"))
        // a fixed value: another one would give the example recipes new ids, and iCloud sync would show them twice
        #expect(RecordID(name: "1en").uuidString == "93213868-1750-55ea-b4bd-504659739665")
        #expect(RecordID(name: "1en").uuid.uuidString.dropFirst(14).first == "5") // the UUID version
    }

    @Test("Ids are stored and encoded as lowercase text")
    func representation() throws {
        let id = try #require(RecordID(uuidString: "DEADBEEF-0000-4000-8000-00000000000A"))
        #expect(id.databaseValue == "deadbeef-0000-4000-8000-00000000000a".databaseValue)
        #expect(RecordID.fromDatabaseValue(id.databaseValue) == id)
        #expect(try JSONDecoder().decode([RecordID].self, from: JSONEncoder().encode([id])) == [id])
        #expect(RecordID(uuidString: "3") == nil)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([RecordID].self, from: Data(#"["3"]"#.utf8)) }
    }
}
