//
//  DemoRecording.swift
//  iOSnothingUITests
//
//  Scripted walkthroughs for App Store previews and the website. Skipped in normal
//  test runs; run with TEST_RUNNER_RECORD_DEMO=1 while recording the simulator.
//

import XCTest

final class DemoRecording: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RECORD_DEMO"] == "1", "Demo recording only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    // Pinned to Dark unless the scene changes themes itself
    private func launch(pro: Bool = true, theme: String? = "dark") {
        app = XCUIApplication()
        app.launchArguments += ["-demoContent", "YES", "-demoPrice", "$29.99", "-demoYearlyPrice", "$11.99"]
        if let theme { app.launchArguments += ["-theme", theme] }
        if pro { app.launchArguments += ["-debugProUnlocked", "YES"] }
        app.launch()
        pause(1.5)
    }

    private func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func type(_ text: String, into element: XCUIElement) {
        for word in text.split(separator: " ", omittingEmptySubsequences: false) {
            element.typeText(String(word) + " ")
        }
    }

    func testWrite() {
        launch()
        app.buttons["New"].tap(); pause(0.6)
        app.buttons["New Note"].tap(); pause(0.8)
        app.buttons["Untitled"].firstMatch.tap(); pause(0.8)
        let editor = app.textViews.firstMatch
        editor.tap(); pause(0.4)
        type("Nothing here but words.\n\nNo bold, no bullets, no noise. Just the page and an orange caret.", into: editor)
        pause(1.2)
        app.buttons["Hide keyboard"].tap(); pause(0.8)
        app.buttons["Back"].tap(); pause(1.5)
    }





    func testMoveToFolder() {
        launch()
        app.buttons["Reading list"].firstMatch.press(forDuration: 1.0); pause(0.6)
        app.buttons["Move to"].tap(); pause(0.6)
        app.buttons["New Folder"].tap(); pause(0.6)
        let name = app.textFields["Folder name"]
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
        type("Books", into: name); name.typeText("\n")
        pause(2.5)
    }

    func testPro() {
        launch(pro: false)
        app.buttons["New"].tap(); pause(0.6)
        app.buttons["New Folder · Pro"].tap(); pause(4)
    }




    // MARK: Paywall clips, one per Pro feature, in every language
    //
    // AppStore/paywall-clips/record.sh runs these while recording the simulator. Each language
    // has its own notes, words and captions in scripts.json (written for the action, not
    // translated). Labels are looked up in the app's string catalog, so the same taps work in
    // every language. Times are logged to DEMO_MARKS: begin, a caption, end.

    private var lang: String { ProcessInfo.processInfo.environment["DEMO_LANG"] ?? "en" }

    private lazy var script: [String: Any] = {
        let path = ProcessInfo.processInfo.environment["DEMO_SCRIPT"] ?? ""
        let all = (try? JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path)))) as? [String: Any]
        return all?[lang] as? [String: Any] ?? [:]
    }()

    private lazy var catalog: [String: Any] = {
        let path = ProcessInfo.processInfo.environment["DEMO_CATALOG"] ?? ""
        let all = (try? JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path)))) as? [String: Any]
        return all?["strings"] as? [String: Any] ?? [:]
    }()

    // The app's label in the recording's language
    private func L(_ key: String) -> String {
        let entry = catalog[key] as? [String: Any]
        let unit = ((entry?["localizations"] as? [String: Any])?[lang] as? [String: Any])?["stringUnit"] as? [String: Any]
        return unit?["value"] as? String ?? key
    }

    private func text(_ path: String...) -> String {
        var value: Any? = script
        for key in path { value = (value as? [String: Any])?[key] }
        return value as? String ?? ""
    }

    private func list(_ path: String...) -> [String] {
        var value: Any? = script
        for key in path { value = (value as? [String: Any])?[key] }
        return value as? [String] ?? []
    }

    private var seedTitles: [String] { ((script["seed"] as? [String: Any])?["notes"] as? [[String: Any]])?.compactMap { $0["title"] as? String } ?? [] }
    private var seedFolders: [String] { list("seed", "folders") }

    private func mark(_ event: String) {
        guard let path = ProcessInfo.processInfo.environment["DEMO_MARKS"] else { return }
        let line = String(format: "%.3f %@\n", Date().timeIntervalSince1970, event)
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile(); handle.write(Data(line.utf8)); handle.closeFile()
        } else {
            try? line.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    private func caption(_ index: Int) { mark("caption \(index)") }

    private func launchClip(theme: String? = "dark") {
        app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(\(lang))", "-demoContent", "YES", "-debugProUnlocked", "YES"]
        if let seed = ProcessInfo.processInfo.environment["DEMO_SEED"] { app.launchArguments += ["-demoSeed", seed] }
        if let theme { app.launchArguments += ["-theme", theme] }
        app.launch()
        mark("launched")
        pause(1.5)
        mark("begin")
    }

    // Words appear a few at a time; scripts without spaces go in short runs
    private func write(_ text: String, into element: XCUIElement) {
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if line.offset > 0 { element.typeText("\n") }
            let words = line.element.split(separator: " ", omittingEmptySubsequences: false)
            for (i, word) in words.enumerated() {
                let tail = i < words.count - 1 ? " " : ""
                if word.count > 6 && words.count < 3 {
                    var chars = Array(word)
                    while !chars.isEmpty { element.typeText(String(chars.prefix(2))); chars.removeFirst(min(2, chars.count)) }
                    element.typeText(tail)
                } else {
                    element.typeText(String(word) + tail)
                }
            }
        }
    }

    private func newNote() -> XCUIElement {
        app.buttons[L("New")].tap(); pause(0.6)
        app.buttons[L("New Note")].tap(); pause(0.8)
        app.buttons[L("Untitled")].firstMatch.tap(); pause(0.8)
        let editor = app.textViews.firstMatch
        editor.tap(); pause(0.4)
        return editor
    }

    func testFolders() {
        launchClip()
        let folder = seedFolders.first ?? "Novel"
        caption(0)
        app.staticTexts[folder].tap(); pause(1.2)
        app.staticTexts[folder].tap(); pause(1.0)
        caption(1)
        // Drop one list onto the other: they make a new folder, named in place
        let row = { (title: String) in self.app.descendants(matching: .any).matching(identifier: title).firstMatch }
        row(seedTitles[1]).press(forDuration: 0.6, thenDragTo: row(seedTitles[2]), withVelocity: 900, thenHoldForDuration: 0.5)
        pause(1.0)
        let name = app.textFields[L("Folder name")]
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20))
        write(text("listsFolder"), into: name); name.typeText("\n"); pause(2.5)
        mark("end")
    }

    func testThemes() {
        launchClip(theme: nil)
        caption(0)
        for theme in ["Dark", "Dark Sepia", "Midnight", "Light", "Dark"] {
            app.buttons[L("More")].tap(); pause(0.5)
            app.buttons[L("Theme")].tap(); pause(0.5)
            app.buttons[L(theme)].tap(); pause(1.8)
        }
        mark("end")
    }

    func testLists() {
        launchClip()
        caption(0)
        let editor = newNote()
        let items = list("lists", "items"), tasks = list("lists", "tasks")
        write(text("lists", "title") + "\n- " + items.joined(separator: "\n") + "\n\n", into: editor)
        write("[] " + tasks.joined(separator: "\n"), into: editor)
        pause(0.8)
        app.buttons[L("Hide keyboard")].tap(); pause(0.8)
        caption(1); pause(0.6)
        // tick the first task; line heights differ by script, so check it took and nudge if not
        let frame = editor.frame
        for dy in [128.0, 136, 120, 144, 112] {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.minX + 18, dy: frame.minY + dy)).tap()
            pause(0.4)
            if (editor.value as? String ?? "").contains("[x]") { break }
        }
        pause(2.1)
        mark("end")
    }

    func testImages() {
        launchClip()
        caption(0)
        let editor = newNote()
        write(text("images", "title") + "\n", into: editor)
        if let path = ProcessInfo.processInfo.environment["DEMO_IMAGE"], let image = UIImage(contentsOfFile: path) {
            UIPasteboard.general.image = image
        }
        // Paste from the edit menu, as a person would (⌘V needs a hardware keyboard)
        editor.press(forDuration: 0.8); pause(0.6)
        app.menuItems.firstMatch.tap()
        pause(1.0)
        caption(1); pause(1.0)
        write(text("images", "line"), into: editor)
        pause(0.8)
        app.buttons[L("Hide keyboard")].tap(); pause(0.6)
        caption(2); pause(1.0)
        let frame = editor.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.minY + 130)).tap()
        pause(2.0)
        app.images[L("Image")].tap(); pause(1.5)
        mark("end")
    }

    func testNotes() {
        launchClip()
        caption(0)
        for title in list("notes").prefix(3) {
            app.buttons[L("New")].tap(); pause(0.4)
            app.buttons[L("New Note")].tap(); pause(0.5)
            app.buttons[L("Untitled")].firstMatch.tap(); pause(0.5)
            let editor = app.textViews.firstMatch
            editor.tap(); pause(0.2)
            write(title, into: editor); pause(0.3)
            app.buttons[L("Back")].tap(); pause(0.7)
        }
        pause(1.2)
        mark("end")
    }

    // The iPhone half of the sync clip; the Mac half is recorded on the Mac
    func testSync() {
        launchClip()
        caption(0)
        let editor = newNote()
        write(list("sync").joined(separator: "\n"), into: editor)
        pause(0.8)
        app.buttons[L("Hide keyboard")].firstMatch.tap(); pause(2.5)
        mark("end")
    }

    func testNext() {
        launchClip()
        let editor = newNote()
        write(text("next"), into: editor)
        caption(0)
        pause(0.6)
        app.buttons[L("Hide keyboard")].tap(); pause(3)
        mark("end")
    }

    // App Store screenshots: saved as PNGs to SCREENSHOT_DIR (run on an iPhone 16 Pro Max for 1320x2868)
    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    private func newNote(_ text: String) -> XCUIElement {
        app.buttons["New"].tap(); pause(0.5)
        app.buttons["New Note"].tap(); pause(0.6)
        app.buttons["Untitled"].firstMatch.tap(); pause(0.6)
        let editor = app.textViews.firstMatch
        editor.tap(); pause(0.3)
        editor.typeText(text)
        app.buttons["Hide keyboard"].tap(); pause(0.8)
        return editor
    }

    func testScreenshots() {
        // 1. Writing
        launch()
        app.buttons["Morning pages"].firstMatch.tap(); pause(1.2)
        shot("1-write")

        // 2. Lists and tasks, one ticked
        launch()
        let editor = newNote("Groceries\n- milk\nbread\napples\n\n[] call mom\nwater the plants")
        let frame = editor.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.minX + 18, dy: frame.minY + 128)).tap()
        pause(1)
        shot("2-lists")

        // 3. An image in a note
        launch()
        app.buttons["New"].tap(); pause(0.5)
        app.buttons["New Note"].tap(); pause(0.6)
        app.buttons["Untitled"].firstMatch.tap(); pause(0.6)
        let note = app.textViews.firstMatch
        note.tap(); pause(0.3)
        note.typeText("Colour study\n")
        if let path = ProcessInfo.processInfo.environment["DEMO_IMAGE"], let image = UIImage(contentsOfFile: path) {
            UIPasteboard.general.image = image
        }
        note.press(forDuration: 0.8); pause(0.6)
        let paste = app.menuItems["Paste"].firstMatch
        if paste.waitForExistence(timeout: 2) { paste.tap() }
        pause(2)
        note.typeText("Warm light, slow afternoon.")
        app.buttons["Hide keyboard"].tap(); pause(1)
        shot("3-images")

        // 4. Folders in the list
        launch()
        pause(0.5)
        shot("4-folders")

        // 5. Light theme
        launch(theme: "light")
        app.buttons["Chapter one"].firstMatch.tap(); pause(1.2)
        shot("5-light")

        // 6. Dark Sepia
        launch(theme: "darkSepia")
        app.buttons["Morning pages"].firstMatch.tap(); pause(1.2)
        shot("6-sepia")

        // 7. Nothing Pro
        launch(pro: false)
        app.buttons["New"].tap(); pause(0.5)
        app.buttons["New Folder · Pro"].tap(); pause(2.5)
        shot("7-pro")
    }
}
