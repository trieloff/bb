import XCTest

/// Words of the threads, which the keyboard would correct. Only the keys on the screen do:
/// what XCTest types by itself is never corrected.
extension SmokeTests {
    #if os(iOS)
        private func tap(_ word: String) {
            for letter in word {
                let key = app.keyboards.keys[String(letter)].firstMatch
                // A sentence begins with a capital.
                (key.exists ? key : app.keyboards.keys[letter.uppercased()].firstMatch).tap()
            }
            app.keyboards.keys["space"].firstMatch.tap()
        }

        func testKeepsAKnownWord() throws {
            try begin(in: .search)
            startWriting()
            waitForKeyboardToSettle()
            guard app.keyboards.keys["space"].firstMatch.exists else {
                throw XCTSkip("There's no keyboard on the screen")
            }
            tap("run")
            tap("becuase")
            tap("cmake")
            tap("now")
            XCTAssertTrue(until { message.contains("now") }, message)
            guard message.contains("because") else { throw XCTSkip("This keyboard corrects nothing") }
            XCTAssertEqual(message.trimmingCharacters(in: .whitespaces), "Run because cmake now")
        }
    #endif
}
