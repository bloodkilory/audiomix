import StoreKitTest
import XCTest
@testable import AudioWorkbench

@MainActor
final class StoreKitEntitlementTests: XCTestCase {
    func testStoreKitLoadPurchaseRestoreAndRevocationLifecycle() async throws {
        let bundle = Bundle(for: Self.self)
        let session: SKTestSession
        if let url = bundle.url(forResource: "AudioWorkbench", withExtension: "storekit") {
            session = try SKTestSession(contentsOf: url)
        } else {
            session = try SKTestSession(configurationFileNamed: "AudioWorkbench")
        }
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }

        let manager = ProEntitlementManager()
        await manager.refreshEntitlements()
        _ = await manager.loadProduct()

        // Retry once if StoreKit daemon was still warming up
        if manager.product == nil {
            try? await Task.sleep(for: .milliseconds(250))
            _ = await manager.loadProduct()
        }

        // 1. Initially Free & product loaded at $2.99
        XCTAssertFalse(manager.isPro)
        let product = try XCTUnwrap(manager.product, "StoreKit test product must load from AudioWorkbench.storekit")
        XCTAssertEqual(product.id, ProEntitlementManager.proProductID)
        XCTAssertEqual(product.price, Decimal(string: "2.99"))

        // 2. Complete purchase -> Pro unlocked
        let purchased = await manager.purchase()
        XCTAssertTrue(purchased)
        XCTAssertTrue(manager.isPro)

        // 3. Restore on fresh manager -> remains Pro
        let restoredManager = ProEntitlementManager()
        let restored = await restoredManager.restorePurchases()
        XCTAssertTrue(restored)
        XCTAssertTrue(restoredManager.isPro)

        // 4. Refund / clear transaction -> reverts to Free
        session.clearTransactions()
        await restoredManager.refreshEntitlements()
        XCTAssertFalse(restoredManager.isPro)
    }

    func testFreeVsProFeatureGatesInViewModel() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GateTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let freeEntitlement = ProEntitlementManager(debugOverride: false)
        let vm = ProjectViewModel(store: ProjectStore(baseDirectory: tempDir), entitlement: freeEntitlement)
        vm.resetForTesting(trackCount: 2)

        XCTAssertEqual(vm.tracks.count, 2)
        XCTAssertFalse(vm.canAddMoreTracksFreeCheck)

        // Smart Blend blocked -> opens Paywall(.smartBlend)
        vm.handleTapSmartBlendToggle()
        if case .paywall(let reason) = vm.activeSheet {
            XCTAssertEqual(reason, .smartBlend)
        } else {
            XCTFail("Expected smartBlend paywall")
        }
        vm.activeSheet = nil

        // Precision Edit blocked -> opens Paywall(.precisionEdit)
        vm.openPrecisionEdit(for: vm.tracks[0])
        if case .paywall(let reason) = vm.activeSheet {
            XCTAssertEqual(reason, .precisionEdit)
        } else {
            XCTFail("Expected precisionEdit paywall")
        }
        vm.activeSheet = nil

        // Adding 3rd track via recording -> opens Paywall(.unlimitedTracks)
        vm.requestStartRecording()
        if case .paywall(let reason) = vm.activeSheet {
            XCTAssertEqual(reason, .unlimitedTracks)
        } else {
            XCTFail("Expected unlimitedTracks paywall")
        }
        vm.activeSheet = nil

        // Lossless WAV export blocked -> opens Paywall(.losslessExport)
        vm.exportAudio(tracks: vm.tracks, fileName: "Mix", format: .wav, forShare: true)
        if case .paywall(let reason) = vm.activeSheet {
            XCTAssertEqual(reason, .losslessExport)
        } else {
            XCTFail("Expected losslessExport paywall")
        }
        vm.activeSheet = nil

        // Selected subset export blocked when Free -> opens Paywall(.selectedTracksExport)
        vm.exportAudio(tracks: [vm.tracks[0]], fileName: "Submix", format: .m4a, forShare: true)
        if case .paywall(let reason) = vm.activeSheet {
            XCTAssertEqual(reason, .selectedTracksExport)
        } else {
            XCTFail("Expected selectedTracksExport paywall")
        }
    }
}
