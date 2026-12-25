import SwiftUI

/// Clean, transparent AudioWorkbench Pro ($2.99 one-time lifetime unlock) StoreKit 2 paywall.
struct ProPaywallSheet: View {
    @Bindable var entitlement: ProEntitlementManager
    let reason: ProFeatureReason
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isSeniorScale: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // Hero block
                    VStack(spacing: 10) {
                        BrandMarkView(size: 64)

                        Text("pro.title")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Theme.inkPrimary)
                            .multilineTextAlignment(.center)

                        Text(reason.highlightMessage)
                            .font(.subheadline)
                            .foregroundStyle(Theme.inkSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 6)

                    // 4 Pro benefits
                    VStack(spacing: 10) {
                        benefitRow(
                            icon: "square.stack.3d.up.fill",
                            tint: Theme.accent,
                            titleKey: "pro.benefit.tracks.title",
                            detailKey: "pro.benefit.tracks.desc"
                        )
                        benefitRow(
                            icon: "sparkles",
                            tint: Theme.bgmTint,
                            titleKey: "pro.benefit.smartblend.title",
                            detailKey: "pro.benefit.smartblend.desc"
                        )
                        benefitRow(
                            icon: "slider.horizontal.3",
                            tint: Theme.success,
                            titleKey: "pro.benefit.precision.title",
                            detailKey: "pro.benefit.precision.desc"
                        )
                        benefitRow(
                            icon: "waveform.badge.plus",
                            tint: Color.orange,
                            titleKey: "pro.benefit.lossless.title",
                            detailKey: "pro.benefit.lossless.desc"
                        )
                    }

                    // Honest Free vs Pro note
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundStyle(Theme.success)
                        Text("pro.onetime_promise")
                            .font(.caption)
                            .foregroundStyle(Theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .higContentCard(cornerRadius: Theme.innerCardRadius)

                    if let status = entitlement.statusMessage {
                        Text(status)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(entitlement.isPro ? Theme.success : Theme.accent)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("paywall.statusMessage")
                    }

                    if isSeniorScale {
                        purchaseFooter
                            .padding(.top, 6)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 22)
            }
            .higScrollEdgeSoft()
            .background(Theme.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                if !isSeniorScale {
                    purchaseFooter
                }
            }
            .navigationTitle("pro.nav_title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text("action.close"))
                    .accessibilityIdentifier("paywall.closeButton")
                }
            }
            .onAppear {
                entitlement.clearStatus()
                if entitlement.product == nil {
                    Task { await entitlement.loadProduct() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var purchaseFooter: some View {
        VStack(spacing: 10) {
            if entitlement.isPro {
                Label("pro.already_unlocked", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(Theme.success)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Theme.success.opacity(0.14), in: Capsule())
                    .accessibilityIdentifier("paywall.unlockedBadge")
            } else {
                Button {
                    Task {
                        let ok = await entitlement.purchase()
                        if ok { dismiss() }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if entitlement.isPurchasing {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(String(format: NSLocalizedString("pro.cta.unlock", comment: ""), entitlement.displayPrice))
                            .font(.headline.weight(.bold))
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: isSeniorScale ? 58 : 52)
                    .background(Theme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(entitlement.isPurchasing)
                .accessibilityIdentifier("paywall.purchaseButton")
            }

            Button {
                Task {
                    let restored = await entitlement.restorePurchases()
                    if restored { dismiss() }
                }
            } label: {
                Text("pro.action.restore")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(minHeight: isSeniorScale ? 48 : 36)
            }
            .buttonStyle(.plain)
            .disabled(entitlement.isPurchasing)
            .accessibilityIdentifier("paywall.restoreButton")
        }
        .padding(.horizontal, isSeniorScale ? 0 : 18)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .higLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous), interactive: false)
        .padding(.horizontal, isSeniorScale ? 0 : 12)
        .padding(.bottom, 4)
    }

    private func benefitRow(icon: String, tint: Color, titleKey: LocalizedStringKey, detailKey: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background(tint.opacity(0.14), in: Theme.cardShape(10))

            VStack(alignment: .leading, spacing: 3) {
                Text(titleKey)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.inkPrimary)
                Text(detailKey)
                    .font(.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .higContentCard(cornerRadius: Theme.innerCardRadius)
    }
}
