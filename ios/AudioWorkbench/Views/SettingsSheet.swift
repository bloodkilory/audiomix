import SwiftUI

/// Settings & About Sheet: Pro status, Restore Purchases, Appearance, Offline Privacy & Legal Links.
struct SettingsSheet: View {
    @Bindable var vm: ProjectViewModel
    @Environment(\.dismiss) private var dismiss

    private let privacyURL = URL(string: "https://bloodkilory.github.io/audiomix/privacy.html")!
    private let supportURL = URL(string: "https://bloodkilory.github.io/audiomix/")!

    private var versionString: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(ver) (\(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if vm.entitlement.isPro {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.title2)
                                .foregroundStyle(Theme.success)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("pro.title")
                                    .font(.headline)
                                Text("settings.pro_active_desc")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Button {
                            vm.openPaywall(reason: .general)
                        } label: {
                            HStack(spacing: 12) {
                                BrandMarkView(size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("pro.title")
                                        .font(.headline)
                                        .foregroundStyle(Theme.inkPrimary)
                                    Text(String(format: NSLocalizedString("settings.pro_upgrade_desc", comment: ""), vm.entitlement.displayPrice))
                                        .font(.caption)
                                        .foregroundStyle(Theme.inkSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.inkTertiary)
                            }
                        }
                        .accessibilityIdentifier("settings.upgradeRow")
                    }

                    Button {
                        Task {
                            _ = await vm.entitlement.restorePurchases()
                            if let msg = vm.entitlement.statusMessage {
                                vm.showBanner(msg)
                            }
                        }
                    } label: {
                        Label("pro.action.restore", systemImage: "arrow.clockwise")
                    }
                    .accessibilityIdentifier("settings.restoreButton")
                } header: {
                    Text("settings.section.pro")
                }

                Section {
                    HStack(spacing: 12) {
                        Button {
                            vm.largeTextMode.toggle()
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "textformat.size.larger")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(minWidth: 26)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("settings.large_text_mode")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Theme.inkPrimary)
                                    Text("settings.large_text_desc")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Toggle("settings.large_text_mode", isOn: $vm.largeTextMode)
                            .labelsHidden()
                            .tint(Theme.accent)
                            .accessibilityIdentifier("settings.largeTextToggle")
                    }
                } header: {
                    Text("settings.section.accessibility")
                }

                Section {
                    Picker("settings.appearance", selection: $vm.appearance) {
                        ForEach(AppearancePreference.allCases) { pref in
                            Text(pref.localizedTitle).tag(pref)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("settings.appearancePicker")
                } header: {
                    Text("settings.section.appearance")
                }

                Section {
                    Label("settings.privacy_offline", systemImage: "lock.shield")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Link(destination: privacyURL) {
                        Label("settings.privacy_policy", systemImage: "hand.raised")
                    }
                    Link(destination: supportURL) {
                        Label("settings.support", systemImage: "questionmark.circle")
                    }
                } header: {
                    Text("settings.section.about")
                } footer: {
                    Text("AudioWorkbench \(versionString)")
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 8)
                }
            }
            .navigationTitle("settings.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("settings.doneButton")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
