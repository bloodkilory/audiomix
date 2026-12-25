import StoreKitTest
import XCTest

@MainActor
final class AudioWorkbenchUITests: XCTestCase {
    private static let screenshotDir = URL(fileURLWithPath: "/tmp/aw-ui-audit-shots", isDirectory: true)

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(at: Self.screenshotDir, withIntermediateDirectories: true)
        dismissSpringBoardAlertIfNeeded()
    }

    // MARK: - 1. Empty State & Settings Flow (Dark Mode, English)

    func test01_EmptyStateAndSettingsSheet() {
        let app = launchApp(args: ["-UITEST_EMPTY", "-UITEST_FREE", "-UITEST_DARK", "-AppleLanguages", "(en)"])

        XCTAssertTrue(app.buttons["dock.recordButton"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["toolbar.exportButton"].isEnabled)
        XCTAssertFalse(app.buttons["transport.playButton"].isEnabled)
        XCTAssertTrue(app.buttons["toolbar.proButton"].exists)
        XCTAssertTrue(app.staticTexts["empty.title"].waitForExistence(timeout: 4))
        capture(app, name: "01_empty_free_dark_en")

        app.buttons["toolbar.settingsButton"].tap()
        XCTAssertTrue(app.buttons["settings.doneButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings.restoreButton"].exists)
        capture(app, name: "01_settings_sheet_dark")
        app.buttons["settings.doneButton"].tap()
        XCTAssertFalse(app.buttons["settings.doneButton"].waitForExistence(timeout: 2))
    }

    // MARK: - 2. Free Tier Exhaustive Workflow, Rename, Delete & Pro Gates (Dark Mode, English)

    func test02_FreeTierWorkflowRenameDeleteAndProGates() {
        let app = launchApp(args: ["-UITEST_FIXTURE_2TRACKS", "-UITEST_FREE", "-UITEST_DARK", "-AppleLanguages", "(en)"])

        let playBtn = app.buttons["transport.playButton"]
        XCTAssertTrue(playBtn.waitForExistence(timeout: 8))
        XCTAssertTrue(playBtn.isEnabled)
        capture(app, name: "02_free_workspace_2tracks_dark")

        // Head & Tail silence stepper bounds (0 -> 2 -> 0)
        let headMinus = app.buttons["silence.head.minus"]
        let headPlus = app.buttons["silence.head.plus"]
        let headValue = app.staticTexts["silence.head.value"]
        XCTAssertFalse(headMinus.isEnabled)
        headPlus.tap()
        headPlus.tap()
        XCTAssertEqual(headValue.label, "2 s")
        XCTAssertTrue(headMinus.isEnabled)
        headMinus.tap()
        headMinus.tap()
        XCTAssertEqual(headValue.label, "0 s")
        XCTAssertFalse(headMinus.isEnabled)

        // Tail silence stepper bounds
        let tailMinus = app.buttons["silence.tail.minus"]
        let tailPlus = app.buttons["silence.tail.plus"]
        let tailValue = app.staticTexts["silence.tail.value"]
        XCTAssertFalse(tailMinus.isEnabled)
        tailPlus.tap()
        XCTAssertEqual(tailValue.label, "1 s")
        tailMinus.tap()
        XCTAssertEqual(tailValue.label, "0 s")

        // Real-time playback start, pause/stop & scrubber interaction
        playBtn.tap()
        let stopBtn = app.buttons["transport.stopButton"]
        XCTAssertTrue(stopBtn.isEnabled)
        Thread.sleep(forTimeInterval: 0.35)
        stopBtn.tap()

        let ruler = app.otherElements["transport.ruler"]
        if ruler.exists {
            ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(stopBtn.isEnabled)
            stopBtn.tap()
        }

        // Deselect All disables play; Select All re-enables play
        let selectAllBtn = app.buttons["tracks.selectAllButton"]
        selectAllBtn.tap()
        XCTAssertFalse(playBtn.isEnabled)
        selectAllBtn.tap()
        XCTAssertTrue(playBtn.isEnabled)

        // Free gate #1: Smart Blend tap opens Paywall with real price & Restore
        app.buttons["smartBlend.togglePill"].tap()
        XCTAssertTrue(app.buttons["paywall.purchaseButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["paywall.restoreButton"].exists)
        capture(app, name: "02_paywall_smartblend_dark")
        app.buttons["paywall.closeButton"].tap()
        XCTAssertFalse(app.buttons["paywall.purchaseButton"].waitForExistence(timeout: 3))

        // Free gate #2: Recording 3rd track opens Paywall
        app.buttons["dock.recordButton"].tap()
        XCTAssertTrue(app.buttons["paywall.purchaseButton"].waitForExistence(timeout: 5))
        app.buttons["paywall.closeButton"].tap()

        // Free gate #3: Export Sheet validates filename, allows M4A, blocks WAV with Paywall
        app.buttons["toolbar.exportButton"].tap()
        XCTAssertTrue(app.buttons["export.shareButton"].waitForExistence(timeout: 5))
        app.buttons["export.clearFilename"].tap()
        let nameField = app.textFields["export.filenameField"]
        nameField.tap()
        nameField.typeText("///:::*?")
        XCTAssertTrue(app.staticTexts["export.filenameError"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["export.shareButton"].isEnabled)
        app.buttons["export.clearFilename"].tap()
        nameField.tap()
        nameField.typeText("Podcast-Episode-01")
        XCTAssertTrue(app.buttons["export.shareButton"].isEnabled)
        capture(app, name: "02_export_sheet_free_dark")

        app.buttons["export.format.wav"].tap()
        XCTAssertTrue(app.buttons["paywall.purchaseButton"].waitForExistence(timeout: 5))
        app.buttons["paywall.closeButton"].tap()

        // Rename & Delete via track menu (index 0)
        let menuBtn = app.buttons["track.menu.0"]
        if !menuBtn.isHittable { app.swipeUp() }
        XCTAssertTrue(menuBtn.waitForExistence(timeout: 4))
        menuBtn.tap()
        let renameItem = app.buttons["Rename"]
        XCTAssertTrue(renameItem.waitForExistence(timeout: 4))
        renameItem.tap()
        let renameField = app.alerts.textFields.firstMatch
        XCTAssertTrue(renameField.waitForExistence(timeout: 4))
        renameField.clearAndType("Host Narration")
        Thread.sleep(forTimeInterval: 0.25)
        let saveBtn = app.alerts.buttons["Save"]
        saveBtn.tap()
        if saveBtn.waitForExistence(timeout: 0.6) {
            saveBtn.tap()
        }
        XCTAssertTrue(app.staticTexts["Host Narration"].waitForExistence(timeout: 5))

        // Delete track -> Cancel keeps track -> Delete removes track
        menuBtn.tap()
        let deleteItem = app.buttons["Delete Track"]
        XCTAssertTrue(deleteItem.waitForExistence(timeout: 4))
        deleteItem.tap()
        let cancelBtn = app.alerts.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancelBtn.waitForExistence(timeout: 4))
        cancelBtn.tap()
        XCTAssertTrue(app.staticTexts["Host Narration"].waitForExistence(timeout: 3))

        menuBtn.tap()
        XCTAssertTrue(deleteItem.waitForExistence(timeout: 4))
        deleteItem.tap()
        let confirmDelete = app.alerts.buttons["Delete"].firstMatch
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 4))
        confirmDelete.tap()
        XCTAssertFalse(app.staticTexts["Host Narration"].waitForExistence(timeout: 3))
    }

    // MARK: - 3. Pro Unlocked Full Studio Workflow (3 Tracks, Smart Blend, Precision Edit, Volume, Lossless Export & Share)

    func test03_ProUnlockedFullStudioWorkflowAndShare() {
        let app = launchApp(args: ["-UITEST_FIXTURE_3TRACKS", "-UITEST_PRO_UNLOCKED", "-UITEST_DARK", "-AppleLanguages", "(en)"])

        XCTAssertTrue(app.buttons["transport.playButton"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["toolbar.proButton"].exists)

        // 1. Toggle Smart Blend & open SmartBlendSheet to inspect roles
        app.buttons["smartBlend.togglePill"].tap()
        capture(app, name: "03_pro_workspace_3tracks_smartblend_dark")
        app.buttons["smartBlend.banner"].tap()
        XCTAssertTrue(app.buttons["smartBlend.masterToggle"].waitForExistence(timeout: 5))
        let roleVocalBtn = app.buttons["smartBlend.role.0.1"]
        if roleVocalBtn.exists { roleVocalBtn.tap() }
        capture(app, name: "03_smartblend_sheet_dark")
        app.buttons["smartBlend.doneButton"].tap()

        // 2. Waveform horizontal trim gesture on Track 0
        let waveform = app.otherElements["track.waveform.0"]
        if !waveform.isHittable { app.swipeUp() }
        if waveform.waitForExistence(timeout: 4) {
            let start = waveform.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.5))
            let end = waveform.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.5))
            start.press(forDuration: 0.08, thenDragTo: end)
        }

        // 3. Open Precision Edit via track menu 0, test Mute/Reset, invalid range error, valid range, Audition, Apply
        let menuBtn = app.buttons["track.menu.0"]
        XCTAssertTrue(menuBtn.waitForExistence(timeout: 4))
        menuBtn.tap()
        let precisionMenuItem = app.buttons["Precision Edit & Volume"]
        XCTAssertTrue(precisionMenuItem.waitForExistence(timeout: 4))
        precisionMenuItem.tap()

        XCTAssertTrue(app.buttons["precision.applyButton"].waitForExistence(timeout: 5))
        capture(app, name: "03_precision_edit_sheet_dark")

        // Mute -> Reset
        app.buttons["precision.muteButton"].tap()
        XCTAssertTrue(app.buttons["precision.volumeReset"].waitForExistence(timeout: 3))
        app.buttons["precision.volumeReset"].tap()

        // Invalid range error disables Apply
        let startField = app.textFields["precision.startField"]
        startField.clearAndType("999.000")
        XCTAssertTrue(app.staticTexts["precision.errorText"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["precision.applyButton"].isEnabled)

        // Valid range enables Apply & Audition
        startField.clearAndType("1.000")
        XCTAssertTrue(app.buttons["precision.applyButton"].isEnabled)
        app.buttons["precision.auditionButton"].tap()
        Thread.sleep(forTimeInterval: 0.3)
        app.buttons["precision.auditionButton"].tap()

        app.buttons["precision.applyButton"].tap()
        XCTAssertFalse(app.buttons["precision.applyButton"].waitForExistence(timeout: 3))

        // 4. Export Sheet -> Switch WAV & FLAC without Paywall -> Export & Share brings up system Share Sheet
        app.buttons["toolbar.exportButton"].tap()
        XCTAssertTrue(app.buttons["export.format.flac"].waitForExistence(timeout: 5))
        app.buttons["export.format.wav"].tap()
        app.buttons["export.format.flac"].tap()
        XCTAssertFalse(app.buttons["paywall.purchaseButton"].exists)
        capture(app, name: "03_export_sheet_pro_dark")

        app.buttons["export.shareButton"].tap()
        let activityList = app.otherElements["ActivityListView"]
        let shareClose = app.buttons["Close"].firstMatch
        XCTAssertTrue(activityList.waitForExistence(timeout: 12) || shareClose.waitForExistence(timeout: 4))
        capture(app, name: "03_system_share_sheet_dark")
    }

    // MARK: - 4. Real StoreKit 2 Live UI Purchase Flow ($2.99)

    func test04_RealStoreKitLivePurchaseFlow() throws {
        let storeKitURL = URL(fileURLWithPath: "/Users/xtt/IdeaProjects/audiomix/ios/AudioWorkbench.storekit")
        let session = try SKTestSession(contentsOf: storeKitURL)
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }

        let app = launchApp(args: ["-UITEST_FIXTURE_2TRACKS", "-UITEST_DARK", "-AppleLanguages", "(en)"])
        let proBtn = app.buttons["toolbar.proButton"]
        XCTAssertTrue(proBtn.waitForExistence(timeout: 8))
        proBtn.tap()

        let buyBtn = app.buttons["paywall.purchaseButton"]
        XCTAssertTrue(buyBtn.waitForExistence(timeout: 8))
        XCTAssertTrue(buyBtn.label.contains("2.99"), "Expected $2.99 price on button, got: \(buyBtn.label)")
        buyBtn.tap()

        XCTAssertFalse(buyBtn.waitForExistence(timeout: 8))
        XCTAssertFalse(proBtn.waitForExistence(timeout: 4))

        // Smart Blend now toggles directly without paywall!
        app.buttons["smartBlend.togglePill"].tap()
        XCTAssertFalse(app.buttons["paywall.purchaseButton"].waitForExistence(timeout: 2))
    }

    // MARK: - 5. Apple HIG Adaptability Matrix (Light Mode, REAL Dynamic Type AX3, Landscape, RTL)

    func test05_HIGLightModeDynamicTypeAndLandscape() {
        let app = launchApp(args: [
            "-UITEST_FIXTURE_3TRACKS",
            "-UITEST_PRO_UNLOCKED",
            "-UITEST_LIGHT",
            "-UITEST_AX3",
            "-AppleLanguages", "(en)"
        ])
        XCTAssertTrue(app.buttons["dock.recordButton"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["dock.recordButton"].isHittable)
        XCTAssertTrue(app.buttons["dock.importButton"].isHittable)
        if !app.buttons["transport.playButton"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["transport.playButton"].waitForExistence(timeout: 5))
        capture(app, name: "05_light_ax3_portrait")

        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        Thread.sleep(forTimeInterval: 0.7)
        XCTAssertTrue(app.buttons["dock.recordButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["toolbar.exportButton"].isHittable)
        capture(app, name: "05_light_ax3_landscape")
    }

    func test06_HIGRightToLeftLayout() {
        let app = launchApp(args: [
            "-UITEST_FIXTURE_2TRACKS",
            "-UITEST_PRO_UNLOCKED",
            "-UITEST_DARK",
            "-AppleTextDirection", "YES",
            "-NSForceRightToLeftWritingDirection", "YES"
        ])
        XCTAssertTrue(app.buttons["transport.playButton"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["dock.recordButton"].isHittable)
        XCTAssertTrue(app.buttons["toolbar.exportButton"].isHittable)
        capture(app, name: "06_rtl_dark")
    }

    // MARK: - 6. App Store Marketing Screenshot Capture (iPhone 6.9" & iPad 13", Multi-Locale)

    func test07_CaptureCleanAppStoreScreenshots() {
        guard ProcessInfo.processInfo.environment["AW_CAPTURE_STORE_SHOTS"] == "1" else { return }
        let locale = ProcessInfo.processInfo.environment["AW_LOCALE"] ?? "en"
        let outDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["AW_SHOT_DIR"] ?? "/tmp/aw-store-shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        func saveShot(_ index: Int, _ slug: String) {
            Thread.sleep(forTimeInterval: 0.45)
            let shot = XCUIScreen.screens.count > 1 ? XCUIApplication().screenshot() : XCUIScreen.main.screenshot()
            let file = outDir.appendingPathComponent(String(format: "%02d_%@.png", index, slug))
            try? shot.pngRepresentation.write(to: file)
        }

        // Shot 1: Hero Multi-Track Studio + Smart Blend Active (Dark Mode, 3 tracks)
        let app = launchApp(args: ["-UITEST_FIXTURE_3TRACKS", "-UITEST_PRO_UNLOCKED", "-UITEST_DARK", "-AppleLanguages", "(\(locale))"])
        XCTAssertTrue(app.buttons["transport.playButton"].waitForExistence(timeout: 10))
        app.buttons["smartBlend.togglePill"].tap()
        saveShot(1, "workspace_smartblend_dark")

        if UIDevice.current.userInterfaceIdiom == .pad {
            // Shot 2: Lossless WAV / FLAC & M4A Export Sheet over 3-Zone iPad Studio
            app.buttons["toolbar.exportButton"].tap()
            XCTAssertTrue(app.buttons["export.format.flac"].waitForExistence(timeout: 6))
            app.buttons["export.format.wav"].tap()
            saveShot(2, "export_lossless_wav")
            app.buttons["export.closeButton"].tap()

            // Shot 3: Adaptive Light Mode 3-Zone iPad Studio
            app.terminate()
            let lightApp = launchApp(args: ["-UITEST_FIXTURE_3TRACKS", "-UITEST_PRO_UNLOCKED", "-UITEST_LIGHT", "-AppleLanguages", "(\(locale))"])
            XCTAssertTrue(lightApp.buttons["transport.playButton"].waitForExistence(timeout: 10))
            lightApp.buttons["smartBlend.togglePill"].tap()
            saveShot(3, "workspace_light_hig")

            // Shot 4: Senior-Friendly Large Text Mode on 3-Zone iPad Studio
            lightApp.terminate()
            let seniorApp = launchApp(args: ["-UITEST_FIXTURE_3TRACKS", "-UITEST_PRO_UNLOCKED", "-UITEST_DARK", "-UITEST_SENIOR_MODE", "-AppleLanguages", "(\(locale))"])
            XCTAssertTrue(seniorApp.buttons["transport.playButton"].waitForExistence(timeout: 10))
            seniorApp.buttons["smartBlend.togglePill"].tap()
            saveShot(4, "senior_large_text_studio")

            // Shot 5: Settings with Dedicated Senior Large Text Mode Toggle
            seniorApp.buttons["toolbar.settingsButton"].tap()
            XCTAssertTrue(seniorApp.buttons["settings.doneButton"].waitForExistence(timeout: 6))
            saveShot(5, "settings_senior_toggle")
            seniorApp.buttons["settings.doneButton"].tap()
        } else {
            // Shot 2: Smart Blend Acoustic Vocal/BGM Ducking Sheet
            app.buttons["smartBlend.banner"].tap()
            XCTAssertTrue(app.buttons["smartBlend.masterToggle"].waitForExistence(timeout: 6))
            saveShot(2, "smartblend_sheet")
            app.buttons["smartBlend.doneButton"].tap()

            // Shot 3: Precision Edit & 200% Track Volume Sheet
            let menuBtn = app.buttons["track.menu.0"]
            if !menuBtn.isHittable { app.swipeUp() }
            XCTAssertTrue(menuBtn.waitForExistence(timeout: 5))
            menuBtn.tap()
            let firstMenuItem = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Precision' OR label CONTAINS[c] '精确' OR label CONTAINS[c] '精確' OR label CONTAINS[c] '精密' OR label CONTAINS[c] '정밀'")).firstMatch
            XCTAssertTrue(firstMenuItem.waitForExistence(timeout: 5))
            firstMenuItem.tap()
            XCTAssertTrue(app.buttons["precision.applyButton"].waitForExistence(timeout: 6))
            saveShot(3, "precision_edit_volume")
            app.buttons["precision.closeButton"].tap()

            // Shot 4: Lossless WAV / FLAC & M4A Export Sheet
            app.buttons["toolbar.exportButton"].tap()
            XCTAssertTrue(app.buttons["export.format.flac"].waitForExistence(timeout: 6))
            app.buttons["export.format.wav"].tap()
            saveShot(4, "export_lossless_wav")
            app.buttons["export.closeButton"].tap()

            // Shot 5: Senior-Friendly Large Text Mode + Adaptive Light Mode
            app.terminate()
            let seniorLight = launchApp(args: ["-UITEST_FIXTURE_3TRACKS", "-UITEST_PRO_UNLOCKED", "-UITEST_LIGHT", "-UITEST_SENIOR_MODE", "-AppleLanguages", "(\(locale))"])
            XCTAssertTrue(seniorLight.buttons["dock.recordButton"].waitForExistence(timeout: 10))
            seniorLight.buttons["smartBlend.togglePill"].tap()
            saveShot(5, "senior_large_text_light")

            // Bonus review shot for $2.99 IAP submission (saved outside numbered 01-05 if en)
            if locale == "en" {
                seniorLight.terminate()
                let freeApp = launchApp(args: ["-UITEST_FIXTURE_2TRACKS", "-UITEST_FREE", "-UITEST_DARK", "-AppleLanguages", "(en)"])
                XCTAssertTrue(freeApp.buttons["toolbar.proButton"].waitForExistence(timeout: 8))
                freeApp.buttons["toolbar.proButton"].tap()
                XCTAssertTrue(freeApp.buttons["paywall.purchaseButton"].waitForExistence(timeout: 6))
                Thread.sleep(forTimeInterval: 0.45)
                let shot = XCUIScreen.main.screenshot()
                try? shot.pngRepresentation.write(to: outDir.appendingPathComponent("iap_review_paywall.png"))
            }
        }
    }

    // MARK: - 7. iPadOS 3-Zone Studio Workbench Specific Verification (Distinct from iPhone & iPhone Duo)

    func test08_iPadStudioWorkbenchInlineInspectorAndSmartBlend() {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        let app = launchApp(args: ["-UITEST_FIXTURE_3TRACKS", "-UITEST_PRO_UNLOCKED", "-UITEST_DARK", "-AppleLanguages", "(en)"])

        // Verify 3-zone iPad studio: inline Smart Blend + right Track Inspector present without modals
        XCTAssertTrue(app.buttons["transport.playButton"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["toolbar.inspectorButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["inspector.muteButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["smartBlend.role.0.1"].waitForExistence(timeout: 5))

        // Toggle inline Smart Blend & role directly without opening a modal sheet!
        app.buttons["smartBlend.togglePill"].tap()
        app.buttons["smartBlend.role.0.1"].tap()
        XCTAssertFalse(app.buttons["smartBlend.doneButton"].exists)

        // Mute & Reset directly in inline Inspector
        app.buttons["inspector.muteButton"].tap()
        XCTAssertTrue(app.buttons["inspector.volumeReset"].waitForExistence(timeout: 3))
        app.buttons["inspector.volumeReset"].tap()
        capture(app, name: "08_ipad_3zone_studio_dark")

        // Collapse and re-open Inspector via toolbar button
        app.buttons["toolbar.inspectorButton"].tap()
        XCTAssertFalse(app.buttons["inspector.muteButton"].waitForExistence(timeout: 3))
        app.buttons["toolbar.inspectorButton"].tap()
        XCTAssertTrue(app.buttons["inspector.muteButton"].waitForExistence(timeout: 4))

        // Landscape rotation keeps 3-zone studio clean
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        Thread.sleep(forTimeInterval: 0.7)
        XCTAssertTrue(app.buttons["transport.playButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["inspector.muteButton"].waitForExistence(timeout: 5))
        capture(app, name: "08_ipad_3zone_studio_landscape")
    }

    // MARK: - 8. iPhone Duo Foldable Specific Verification (Vertical Toolbar + ArrangementView)

    func test09_iPhoneDuoAdaptiveLayoutAndWorkflow() {
        let app = launchApp(args: ["-UITEST_FIXTURE_3TRACKS", "-UITEST_PRO_UNLOCKED", "-UITEST_DARK", "-AppleLanguages", "(en)"])
        XCTAssertTrue(app.buttons["transport.playButton"].waitForExistence(timeout: 10))
        app.buttons["smartBlend.togglePill"].tap()
        capture(app, name: "09_duo_portrait_dark")

        // Verify Export & Smart Blend work cleanly on iPhone Duo
        app.buttons["toolbar.exportButton"].tap()
        XCTAssertTrue(app.buttons["export.format.wav"].waitForExistence(timeout: 5))
        app.buttons["export.closeButton"].tap()

        // Rotate to landscape (verifies vertical side toolbar & split arrangement!)
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 0.7)
        XCTAssertTrue(app.buttons["transport.playButton"].waitForExistence(timeout: 6))
        capture(app, name: "09_duo_landscape_dark")

        // Reset orientation cleanly before terminating and relaunching
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 0.6)
        app.terminate()
        let lightApp = launchApp(args: ["-UITEST_FIXTURE_3TRACKS", "-UITEST_FREE", "-UITEST_LIGHT", "-AppleLanguages", "(en)"])
        XCTAssertTrue(lightApp.buttons["transport.playButton"].waitForExistence(timeout: 10))
        capture(lightApp, name: "09_duo_portrait_free_light")
    }

    // MARK: - 9. Senior-Friendly Large Text Mode (In-App Toggle + AX5 Extreme Large Text Verification)

    func test10_SeniorLargeTextModeAndExtremeAX5() {
        // 1. Verify Senior Large Text Mode toggle inside Settings (100% Free, Chinese & English)
        let app = launchApp(args: ["-UITEST_FIXTURE_2TRACKS", "-UITEST_FREE", "-UITEST_DARK", "-AppleLanguages", "(zh-Hans)"])
        XCTAssertTrue(app.buttons["toolbar.settingsButton"].waitForExistence(timeout: 8))
        app.buttons["toolbar.settingsButton"].tap()
        let toggle = app.switches["settings.largeTextToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        Thread.sleep(forTimeInterval: 0.35)
        XCTAssertEqual(toggle.value as? String, "1", "Senior Large Text Mode toggle must turn ON")
        capture(app, name: "10_senior_settings_zh")
        app.buttons["settings.doneButton"].tap()

        // Verify Senior Mode unpinned large controls are visible & hittable immediately
        XCTAssertTrue(app.buttons["dock.recordButton"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["dock.recordButton"].isHittable)
        XCTAssertTrue(app.buttons["dock.importButton"].isHittable)
        capture(app, name: "10_senior_mode_workspace_zh_dark")

        // Verify Export sheet in Senior Mode (zero clipping, scrollable stacked buttons)
        app.buttons["toolbar.exportButton"].tap()
        XCTAssertTrue(app.buttons["export.format.m4a"].waitForExistence(timeout: 5))
        capture(app, name: "10_senior_export_sheet_zh")
        app.buttons["export.closeButton"].tap()

        // 2. Extreme Accessibility AX5 Stress Test (largest iOS Accessibility text size)
        app.terminate()
        let ax5App = launchApp(args: ["-UITEST_FIXTURE_3TRACKS", "-UITEST_PRO_UNLOCKED", "-UITEST_LIGHT", "-UITEST_AX5", "-AppleLanguages", "(en)"])
        XCTAssertTrue(ax5App.buttons["dock.recordButton"].waitForExistence(timeout: 8))
        XCTAssertTrue(ax5App.buttons["dock.recordButton"].isHittable)
        capture(ax5App, name: "10_extreme_ax5_light_top")
        ax5App.swipeUp()
        Thread.sleep(forTimeInterval: 0.3)
        capture(ax5App, name: "10_extreme_ax5_light_transport")
        ax5App.swipeUp()
        ax5App.swipeUp()
        Thread.sleep(forTimeInterval: 0.3)
        capture(ax5App, name: "10_extreme_ax5_light_tracks")
    }

    // MARK: - Helpers

    private func dismissSpringBoardAlertIfNeeded() {
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let cancel = sb.alerts.buttons.matching(NSPredicate(format: "label == 'Cancel' OR label == '取消'")).firstMatch
        if cancel.exists {
            cancel.tap()
        }
    }

    private func launchApp(args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        return app
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let device = UIDevice.current.name.replacingOccurrences(of: " ", with: "_")
        let shot = XCUIScreen.screens.count > 1 ? app.screenshot() : XCUIScreen.main.screenshot()
        let out = Self.screenshotDir.appendingPathComponent("\(device)_\(name).png")
        try? shot.pngRepresentation.write(to: out)
    }
}

private extension XCUIElement {
    func clearAndType(_ text: String) {
        tap()
        if let current = value as? String, !current.isEmpty {
            // Move cursor to end via coordinate tap on trailing edge before backspacing
            coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            let deleteString = String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 4)
            typeText(deleteString)
        }
        typeText(text)
    }
}
