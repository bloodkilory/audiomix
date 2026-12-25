import Foundation
import Observation
import StoreKit

enum ProFeatureReason: String, Identifiable, Sendable {
    case unlimitedTracks
    case smartBlend
    case precisionEdit
    case losslessExport
    case selectedTracksExport
    case general

    var id: String { rawValue }

    var highlightMessage: String {
        switch self {
        case .unlimitedTracks:
            return String(localized: "pro.reason.unlimited_tracks", defaultValue: "Free includes up to 2 simultaneous tracks. Unlock Pro for unlimited multi-track mixing.")
        case .smartBlend:
            return String(localized: "pro.reason.smart_blend", defaultValue: "Smart Blend automatically separates vocals from music with real-time sidechain ducking and studio EQ.")
        case .precisionEdit:
            return String(localized: "pro.reason.precision_edit", defaultValue: "Fine-tune individual track gain up to 200% (+6 dB), mute tracks, and enter millisecond-exact trim ranges.")
        case .losslessExport:
            return String(localized: "pro.reason.lossless_export", defaultValue: "Export studio-quality uncompressed WAV and lossless FLAC masters alongside M4A.")
        case .selectedTracksExport:
            return String(localized: "pro.reason.selected_export", defaultValue: "Export only your selected tracks or submixes directly from the timeline.")
        case .general:
            return String(localized: "pro.reason.general", defaultValue: "One-time purchase. No subscriptions, 100% offline on your iPhone & iPad.")
        }
    }
}

@Observable
@MainActor
final class ProEntitlementManager {
    static let proProductID = "com.xtt.audioworkbench.pro"
    static let freeTrackLimit = 2

    private(set) var isPro: Bool = false
    private(set) var product: Product?
    private(set) var isLoadingProduct: Bool = false
    private(set) var isPurchasing: Bool = false
    private(set) var statusMessage: String?

    private var updatesTask: Task<Void, Never>?
    private var loadTask: Task<Product?, Never>?
    private let debugOverride: Bool?

    init(debugOverride: Bool? = nil) {
        #if DEBUG
        if let debugOverride {
            self.debugOverride = debugOverride
            self.isPro = debugOverride
        } else if ProcessInfo.processInfo.arguments.contains("-UITEST_PRO_UNLOCKED") {
            self.debugOverride = true
            self.isPro = true
        } else if ProcessInfo.processInfo.arguments.contains("-UITEST_FREE") {
            self.debugOverride = false
            self.isPro = false
        } else {
            self.debugOverride = nil
        }
        #else
        self.debugOverride = nil
        #endif

        startListeningForTransactions()
        let isUnitTestingHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isUnitTestingHost {
            Task {
                await refreshEntitlements()
                await loadProduct()
            }
        }
    }

    var displayPrice: String {
        product?.displayPrice ?? "$2.99"
    }

    func clearStatus() {
        statusMessage = nil
    }

    @discardableResult
    func loadProduct() async -> Product? {
        if let existing = product {
            return existing
        }
        if let inFlight = loadTask {
            return await inFlight.value
        }
        isLoadingProduct = true
        let task = Task<Product?, Never> {
            do {
                let products = try await Product.products(for: [Self.proProductID])
                return products.first
            } catch {
                return nil
            }
        }
        loadTask = task
        let loaded = await task.value
        loadTask = nil
        isLoadingProduct = false
        if let loaded {
            self.product = loaded
        }
        return self.product
    }

    func refreshEntitlements() async {
        if let override = debugOverride {
            isPro = override
            return
        }
        var unlocked = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.proProductID,
               transaction.revocationDate == nil {
                unlocked = true
                break
            }
        }
        isPro = unlocked
    }

    @discardableResult
    func purchase() async -> Bool {
        guard !isPurchasing else { return false }
        isPurchasing = true
        statusMessage = nil
        defer { isPurchasing = false }

        if product == nil {
            await loadProduct()
        }
        guard let targetProduct = product else {
            statusMessage = String(localized: "pro.error.unavailable", defaultValue: "Could not reach the App Store. Check your connection and try again.")
            return false
        }

        do {
            let result = try await targetProduct.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    await refreshEntitlements()
                    if debugOverride == nil {
                        isPro = true
                    }
                    statusMessage = String(localized: "pro.status.unlocked", defaultValue: "AudioWorkbench Pro unlocked!")
                    return true
                case .unverified:
                    statusMessage = String(localized: "pro.error.verification", defaultValue: "Purchase could not be verified.")
                    return false
                }
            case .userCancelled:
                return false
            case .pending:
                statusMessage = String(localized: "pro.status.pending", defaultValue: "Purchase is awaiting approval.")
                return false
            @unknown default:
                return false
            }
        } catch {
            statusMessage = String(localized: "pro.error.failed", defaultValue: "Purchase could not be completed. Please try again.")
            return false
        }
    }

    @discardableResult
    func restorePurchases() async -> Bool {
        guard !isPurchasing else { return false }
        isPurchasing = true
        statusMessage = nil
        defer { isPurchasing = false }

        do {
            try await AppStore.sync()
            await refreshEntitlements()
            if isPro {
                statusMessage = String(localized: "pro.status.restored", defaultValue: "Previous Pro purchase restored.")
                return true
            } else {
                statusMessage = String(localized: "pro.status.nothing_to_restore", defaultValue: "No previous Pro purchase was found for this Apple Account.")
                return false
            }
        } catch {
            statusMessage = String(localized: "pro.error.restore_failed", defaultValue: "Could not restore purchases. Please try again.")
            return false
        }
    }

    private func startListeningForTransactions() {
        updatesTask?.cancel()
        updatesTask = Task.detached(priority: .utility) { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    await transaction.finish()
                    await self?.refreshEntitlements()
                }
            }
        }
    }
}
