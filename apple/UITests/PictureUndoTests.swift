// Every edit of a picture on a card side, undone with Command-Z and redone with Shift-Command-Z
// in the running Mac app (ADR 0016). Each test starts the app on a new collection with the
// sample decks and reads what was stored from its SQLite file, so a step counts only once the
// core holds it.
//
// The app under test is a copy with its own bundle id (`CARDARANG_TEST_APP`, set by
// `apple/tools/ui-test.sh`): launching the app by its own id would quit the one in use.

import SQLite3
import XCTest

final class PictureUndoTests: XCTestCase {
    /// A card of the sample deck "Bilder": its back is this text and one 2400 × 800 picture.
    private let front = "das Querformat"
    private let backText = "2400 × 800"

    private var app: XCUIApplication!
    private var data: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        data = FileManager.default.temporaryDirectory
            .appendingPathComponent("cardarang-ui-\(UUID().uuidString).sqlite")
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["CARDARANG_TEST_APP"],
                                 "Run through apple/tools/ui-test.sh, which sets CARDARANG_TEST_APP")
        app = XCUIApplication(url: URL(fileURLWithPath: path))
        app.launchEnvironment = [
            "CARDARANG_DATA": data.path,
            "CARDARANG_SEED": "history",
            "CARDARANG_OPEN": "deck:Bilder",
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts[backText].waitForExistence(timeout: 20), "The Bilder deck did not open")
    }

    override func tearDownWithError() throws {
        app?.terminate()
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: data.path + suffix)
        }
    }

    // MARK: The tests

    func testSizesUndoAndRedo() throws {
        let original = try selectPicture()
        XCTAssertNil(original.width)
        let picture = original.media[0]

        app.buttons["Small"].click()
        stored("Small") { $0.widths[picture] == 120 }
        app.buttons["Medium"].click()
        stored("Medium") { $0.widths[picture] == 240 }

        undo()
        stored("Medium undone") { $0.widths[picture] == 120 }
        XCTAssertTrue(app.buttons["Small"].isSelected, "Small is shown as the size after Undo")
        undo()
        stored("Small undone") { $0.widths[picture] == nil }
        redo()
        stored("Small redone") { $0.widths[picture] == 120 }
        redo()
        stored("Medium redone") { $0.widths[picture] == 240 }

        app.buttons["Original Size"].click()
        stored("Original Size") { $0.widths[picture] == nil }
        undo()
        stored("Original Size undone") { $0.widths[picture] == 240 }

        app.buttons["Full Width"].click()
        stored("Full Width") { ($0.widths[picture] ?? 0) > 240 }
        undo()
        stored("Full Width undone") { $0.widths[picture] == 240 }
        XCTAssertEqual(stored("still one picture") { _ in true }.media, [picture])
    }

    func testResizeUndoAndRedo() throws {
        let original = try selectPicture()
        let picture = original.media[0]
        let frame = selected("picture.selected").frame
        // From the handle just inside the bottom right corner, 90 points to the left.
        drag(from: CGPoint(x: frame.maxX - 10, y: frame.maxY - 10), by: CGVector(dx: -90, dy: 0))
        // About 90 points narrower: a drag's events may carry it a little further.
        let resized = stored("resized") { back in
            back.widths[picture].map { abs(CGFloat($0) - (frame.width - 90)) <= 20 } ?? false
        }

        undo()
        stored("resize undone") { $0.widths[picture] == nil }
        redo()
        stored("resize redone") { $0.widths[picture] == resized.widths[picture] }
    }

    func testCropUndoAndRedo() throws {
        let original = try selectPicture()
        let picture = original.media[0]
        app.buttons["Crop"].click()
        let frame = selected("picture.cropping").frame
        // The top left handle in by a third of the width and a fifth of the height.
        drag(from: CGPoint(x: frame.minX + 10, y: frame.minY + 10),
             by: CGVector(dx: frame.width / 3, dy: frame.height / 5))
        app.buttons["Crop"].click()
        let cropped = stored("cropped") { $0.media.count == 1 && $0.media[0] != picture }
        let piece = cropped.media[0]
        XCTAssertNotNil(cropped.widths[piece], "A cropped picture keeps the scale it was shown at")

        undo()
        stored("crop undone") { $0.media == [picture] && $0.widths[picture] == nil && $0.widths[piece] == nil }
        redo()
        stored("crop redone") { $0.media == [piece] && $0.widths[piece] == cropped.widths[piece] }
    }

    func testRemoveUndoAndRedo() throws {
        let original = try selectPicture()
        app.buttons["Remove"].click()
        stored("removed") { $0.media.isEmpty && $0.text == self.backText }

        undo()
        stored("remove undone") { $0.media == original.media && $0.text == self.backText }
        redo()
        stored("remove redone") { $0.media.isEmpty }
    }

    func testTypingUndoAndRedo() throws {
        let original = stored("seeded") { $0.media.count == 1 }
        // A click on the side starts writing at its end, after the picture.
        app.staticTexts[backText].click()
        app.typeText("gut")
        let typed = stored("typed") { $0.text.hasSuffix("gut") && $0.media == original.media }

        undo()
        stored("typing undone") { $0 == original }
        redo()
        stored("typing redone") { $0 == typed }
    }

    // MARK: Steps

    /// Selects the card's picture by clicking it where the side shows it; returns the back as
    /// stored before any edit.
    @discardableResult
    private func selectPicture() throws -> Back {
        let before = stored("seeded") { $0.media.count == 1 }
        let label = app.staticTexts[backText].frame
        // The rendered picture right under the card's text.
        let pictures = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Picture'"))
        let picture = try XCTUnwrap(
            pictures.allElementsBoundByIndex
                .filter { abs($0.frame.minX - label.minX) < 2 && $0.frame.minY > label.maxY }
                .min { $0.frame.minY < $1.frame.minY },
            "No picture under \(backText)")
        picture.click()
        _ = selected("picture.selected")
        return before
    }

    private func selected(_ identifier: String) -> XCUIElement {
        let element = app.descendants(matching: .any)[identifier]
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(identifier) did not appear")
        return element
    }

    private func drag(from start: CGPoint, by offset: CGVector) {
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let from = origin.withOffset(CGVector(dx: start.x, dy: start.y))
        from.click(forDuration: 0.2, thenDragTo: from.withOffset(offset))
    }

    private func undo() {
        app.typeKey("z", modifierFlags: .command)
    }

    private func redo() {
        app.typeKey("z", modifierFlags: [.command, .shift])
    }

    // MARK: What the core stored

    private struct Back: Equatable {
        let text: String
        let media: [String]
        let widths: [String: Int]

        var width: Int? { media.first.flatMap { widths[$0] } }
    }

    /// The back once `condition` holds for it, within the save's delay and some; fails the test
    /// with the last back read otherwise.
    @discardableResult
    private func stored(_ step: String, _ condition: (Back) -> Bool) -> Back {
        let deadline = Date().addingTimeInterval(8)
        var last: Back?
        repeat {
            if let back = readBack() {
                last = back
                if condition(back) { return back }
            }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < deadline
        XCTFail("\(step): not stored; the back is \(last.map(String.init(describing:)) ?? "unreadable")")
        return last ?? Back(text: "", media: [], widths: [:])
    }

    private func readBack() -> Back? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(data.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        let sql = "SELECT back, back_media, back_widths FROM cards WHERE front = ?1 AND deleted = 0"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, front, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        func column(_ index: Int32) -> String {
            sqlite3_column_text(statement, index).map { String(cString: $0) } ?? ""
        }
        let media = (try? JSONDecoder().decode([String].self, from: Data(column(1).utf8))) ?? []
        let widths = (try? JSONDecoder().decode([String: Int].self, from: Data(column(2).utf8))) ?? [:]
        return Back(text: column(0), media: media, widths: widths)
    }
}
