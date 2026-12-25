import SwiftUI

@main
struct AudioWorkbenchApp: App {
    @State private var viewModel = ProjectViewModel()

    var body: some Scene {
        WindowGroup {
            SeniorAdaptiveRootView(vm: viewModel)
                .preferredColorScheme(resolvedColorScheme)
        }
    }

    private var resolvedColorScheme: ColorScheme? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-UITEST_DARK") { return .dark }
        if args.contains("-UITEST_LIGHT") { return .light }
        #endif
        return viewModel.appearance.colorScheme
    }
}

/// Applies Senior / Large Text Mode seamlessly alongside system iOS Dynamic Type
/// (floors text scale to `.accessibility2` when Large Text Mode is enabled, while
/// preserving even larger system AX3–AX5 accessibility preferences).
private struct SeniorAdaptiveRootView: View {
    @Bindable var vm: ProjectViewModel
    @Environment(\.dynamicTypeSize) private var systemDynamicTypeSize

    private var effectiveDynamicTypeSize: DynamicTypeSize {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-UITEST_AX5") { return .accessibility5 }
        if args.contains("-UITEST_AX3") { return .accessibility3 }
        #endif
        if vm.largeTextMode {
            return max(systemDynamicTypeSize, .accessibility2)
        }
        return systemDynamicTypeSize
    }

    var body: some View {
        WorkspaceView(vm: vm)
            .dynamicTypeSize(effectiveDynamicTypeSize)
            .environment(\.isSeniorModeEnabled, vm.largeTextMode || effectiveDynamicTypeSize.isAccessibilitySize)
    }
}
