import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct MovieTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("photo-video-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

/// Primary adaptive multi-track workspace adhering strictly to Apple HIG (2026):
/// 1. Classic iPhone: single-column thumb-ergonomic flow + floating bottom Liquid Glass capture dock + scoped sheets.
/// 2. iPhone Duo (iOS 27.1+): native vertical side toolbar (`toolbarVerticalEdge`), fold-aware `ArrangementView(.split)`,
///    `DeviceHinge` & `ReservedRegion` crease avoidance, zero bottom-dock clutter on wide-short outer display.
/// 3. iPadOS Studio Workbench: 3-zone desktop-class horizontal studio (Left Master + Inline Smart Blend,
///    Center Wide Multi-Track Canvas, Right native `.inspector()` Track Volume & Precision Editor + keyboard shortcuts).
struct WorkspaceView: View {
    @Bindable var vm: ProjectViewModel

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isSeniorModeEnabled) private var isSeniorModeEnabled
    @Environment(\.scenePhase) private var scenePhase

    @State private var isPresentingFileImporter = false
    @State private var isPresentingPhotosPicker = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []

    @State private var renameDraft: String = ""

    // iPhone Duo runtime hardware traits (populated via iOS 27.1+ DuoEnvironmentBridge)
    @State private var duoVerticalToolbarActive = false
    @State private var duoHasHinge = false
    @State private var duoIsPartiallyOpen = false

    private var isIPadIdiom: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    /// iPadOS large studio workbench (distinct from iPhone Duo and narrow iPad Slide Over).
    private var isIPadWorkbench: Bool {
        isIPadIdiom && horizontalSizeClass == .regular && verticalSizeClass == .regular
    }

    /// iPhone Duo device (foldable phone with hinge or vertical side toolbar).
    private var isIPhoneDuoLayout: Bool {
        !isIPadIdiom && (duoHasHinge || duoVerticalToolbarActive)
    }

    private var isCompactHeight: Bool {
        verticalSizeClass == .compact
    }

    private var isSeniorScale: Bool {
        dynamicTypeSize.isAccessibilitySize
    }

    /// Unpins the idle bottom capture dock into the scroll flow when Senior / Accessibility Large Text
    /// is active so oversized buttons never crowd out waveform editing (iOS counterpart of Android EditorPage).
    private var shouldUnpinCaptureDock: Bool {
        isSeniorScale && !isIPadWorkbench && !duoVerticalToolbarActive
    }

    var body: some View {
        Group {
            if isIPadWorkbench {
                iPadStudioShell
            } else if isIPhoneDuoLayout {
                iPhoneDuoShell
            } else {
                classicIPhoneShell
            }
        }
        .modifier(DuoEnvironmentBridge(
            verticalToolbarActive: $duoVerticalToolbarActive,
            hasHinge: $duoHasHinge,
            isPartiallyOpen: $duoIsPartiallyOpen
        ))
        // Single scoped sheet per Apple HIG Sheets guidance (explicitly propagates Senior Large Text scale into modal presentations)
        .sheet(item: $vm.activeSheet) { sheet in
            Group {
                switch sheet {
                case .smartBlend:
                    SmartBlendSheet(vm: vm)
                case .precisionEdit(let track):
                    PrecisionEditSheet(vm: vm, track: track)
                case .export:
                    ExportSheet(vm: vm)
                case .paywall(let reason):
                    ProPaywallSheet(entitlement: vm.entitlement, reason: reason)
                case .settings:
                    SettingsSheet(vm: vm)
                }
            }
            .dynamicTypeSize(dynamicTypeSize)
            .environment(\.isSeniorModeEnabled, isSeniorModeEnabled)
        }
        // Native iOS Share Sheet after export
        .sheet(isPresented: Binding(
            get: { vm.shareFileURL != nil },
            set: { if !$0 { vm.shareFileURL = nil } }
        )) {
            if let url = vm.shareFileURL {
                ActivityShareSheet(items: [url])
                    .presentationDetents([.medium, .large])
            }
        }
        // Native Files importer (Audio + Video)
        .fileImporter(
            isPresented: $isPresentingFileImporter,
            allowedContentTypes: [.audio, .movie, .mpeg4Movie, .quickTimeMovie, .video],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                vm.importPickedURLs(urls, temporaryCopy: false)
            case .failure:
                vm.showBanner(MediaImportError.unreadableFile.localizedDescription)
            }
        }
        // Native Photos video audio extractor
        .photosPicker(
            isPresented: $isPresentingPhotosPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: vm.entitlement.isPro ? 10 : max(1, ProEntitlementManager.freeTrackLimit - vm.tracks.count),
            matching: .videos
        )
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let picked = newItems
            selectedPhotoItems = []
            Task {
                var urls: [URL] = []
                for item in picked {
                    if let movie = try? await item.loadTransferable(type: MovieTransferable.self) {
                        urls.append(movie.url)
                    }
                }
                if urls.isEmpty {
                    vm.showBanner(MediaImportError.unreadableFile.localizedDescription)
                } else {
                    vm.importPickedURLs(urls, temporaryCopy: true)
                }
            }
        }
        // Native Files Saver
        .fileExporter(
            isPresented: $vm.isPresentingFileExporter,
            document: vm.saveDocument,
            contentType: vm.saveDocumentType,
            defaultFilename: vm.saveDefaultFilename
        ) { result in
            vm.saveDocument = nil
            switch result {
            case .success:
                vm.showBanner(NSLocalizedString("export.saved_success", comment: ""))
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    vm.showBanner(AudioExportError.emptyOutput.localizedDescription)
                }
            }
        }
        // Rename alert
        .alert(
            "rename.title",
            isPresented: Binding(
                get: { vm.renamingTrack != nil },
                set: { if !$0 { vm.renamingTrack = nil } }
            )
        ) {
            TextField("rename.placeholder", text: $renameDraft)
                .accessibilityIdentifier("rename.textField")
            Button("action.save") {
                if let track = vm.renamingTrack {
                    if vm.renameTrack(track, to: renameDraft) {
                        vm.renamingTrack = nil
                    } else {
                        vm.showBanner(NSLocalizedString("rename.error_empty", comment: ""))
                    }
                }
            }
            Button("action.cancel", role: .cancel) {
                vm.renamingTrack = nil
            }
        } message: {
            Text(vm.renamingTrack?.name ?? "")
        }
        .onChange(of: vm.renamingTrack) { _, track in
            if let track { renameDraft = track.name }
        }
        // Delete track alert (consistent across iPhone, iPhone Duo, and iPad)
        .alert(
            "delete.confirm.title",
            isPresented: Binding(
                get: { vm.deletingTrack != nil },
                set: { if !$0 { vm.deletingTrack = nil } }
            )
        ) {
            if let track = vm.deletingTrack {
                Button("action.delete", role: .destructive) {
                    _ = vm.removeTrack(track)
                    vm.deletingTrack = nil
                }
            }
            Button("action.cancel", role: .cancel) {
                vm.deletingTrack = nil
            }
        } message: {
            Text(vm.deletingTrack?.name ?? "")
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                vm.handleSceneBackground()
            }
        }
    }

    // MARK: - 1. iPadOS 3-Zone Studio Workbench (Minimizes Modal Sheets per Apple HIG)

    private var iPadStudioShell: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Theme.canvas.ignoresSafeArea()

                GeometryReader { geo in
                    let leftWidth = isSeniorScale
                        ? min(400, max(320, geo.size.width * 0.34))
                        : min(360, max(300, geo.size.width * 0.30))
                    HStack(alignment: .top, spacing: 18) {
                        // Left Master Console: Transport + Inline Smart Blend Role Switcher
                        ScrollView {
                            VStack(spacing: 14) {
                                TransportDeckView(vm: vm, isCompactHeight: false)
                                InlineSmartBlendPanelView(vm: vm)
                            }
                            .padding(.leading, 18)
                            .padding(.top, 12)
                            .padding(.bottom, 24)
                        }
                        .higScrollEdgeSoft()
                        .frame(width: leftWidth)

                        // Center Expansive Multi-Track Timeline Canvas
                        ScrollView {
                            TrackTimelineSectionView(vm: vm, isIPadWorkbench: true)
                                .padding(.trailing, 18)
                                .padding(.top, 12)
                                .padding(.bottom, 24)
                        }
                        .higScrollEdgeSoft()
                        .frame(maxWidth: .infinity)
                    }
                }

                bannerOverlay
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.85), value: vm.bannerMessage)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if vm.isRecording || vm.busyMessage != nil {
                    bottomFloatingDock
                }
            }
            // Right Native iPadOS Collapsible Track Inspector (Inline Volume & Precision Trim)
            .inspector(isPresented: $vm.isInspectorPresented) {
                TrackInspectorView(vm: vm)
                    .inspectorColumnWidth(min: 280, ideal: isSeniorScale ? 350 : 320, max: isSeniorScale ? 420 : 370)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 8) {
                        BrandMarkView(size: 28)
                        Text("app.title")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Theme.inkPrimary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .accessibilityElement(children: .combine)
                }

                // Direct horizontal studio transport/capture actions + Keyboard Shortcuts
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        if vm.isRecording { vm.finishRecording() } else { vm.requestStartRecording() }
                    } label: {
                        Label(
                            vm.isRecording ? "action.finish_recording" : "action.start_recording",
                            systemImage: vm.isRecording ? "stop.circle.fill" : "mic.fill"
                        )
                    }
                    .tint(vm.isRecording ? Theme.destructive : Theme.accent)
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(vm.busyMessage != nil)
                    .accessibilityIdentifier("dock.recordButton")

                    Menu {
                        Button { triggerFileImport() } label: {
                            Label("import.from_files", systemImage: "folder")
                        }
                        Button { triggerPhotosImport() } label: {
                            Label("import.from_photos_video", systemImage: "film")
                        }
                    } label: {
                        Label("action.import_media", systemImage: "plus.circle")
                    }
                    .disabled(!vm.canEdit)
                    .accessibilityIdentifier("dock.importButton")

                    Button {
                        vm.openExportSheet()
                    } label: {
                        Label("action.export", systemImage: "square.and.arrow.up")
                    }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(!vm.canEdit || vm.tracks.isEmpty)
                    .accessibilityIdentifier("toolbar.exportButton")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !vm.entitlement.isPro {
                        Button {
                            vm.openPaywall(reason: .general)
                        } label: {
                            Label("pro.nav_title", systemImage: "crown.fill")
                        }
                        .tint(Theme.accent)
                        .accessibilityIdentifier("toolbar.proButton")
                    }

                    Button {
                        withAnimation(.snappy) {
                            vm.isInspectorPresented.toggle()
                        }
                    } label: {
                        Label("inspector.toggle", systemImage: "sidebar.trailing")
                    }
                    .keyboardShortcut("i", modifiers: .command)
                    .accessibilityIdentifier("toolbar.inspectorButton")

                    Button {
                        vm.openSettings()
                    } label: {
                        Label("settings.title", systemImage: "ellipsis.circle")
                    }
                    .accessibilityIdentifier("toolbar.settingsButton")
                }
            }
            // Spacebar play/pause shortcut for external iPad keyboards
            .background {
                Button("") { vm.togglePlaySelected() }
                    .keyboardShortcut(.space, modifiers: [])
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier("layout.ipadStudio")
    }

    // MARK: - 2. iPhone Duo Foldable Shell (Vertical Side Toolbar + ArrangementView + Fold Avoidance)

    private var iPhoneDuoShell: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Theme.canvas.ignoresSafeArea()

                duoAdaptiveContent

                bannerOverlay
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.85), value: vm.bannerMessage)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // On iPhone Duo vertical toolbar poses (outer display & inner landscape),
                // Record & Import live in the native vertical side toolbar to maximize vertical waveform space!
                // On inner portrait (horizontal bar), show the floating Liquid Glass capture dock unless unpinned at Senior scale.
                if (!duoVerticalToolbarActive && !shouldUnpinCaptureDock) || vm.isRecording || vm.busyMessage != nil {
                    bottomFloatingDock
                }
            }
            .navigationTitle("app.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                duoSemanticToolbar
            }
            .modifier(DuoEnvironmentBridge(
                verticalToolbarActive: $duoVerticalToolbarActive,
                hasHinge: $duoHasHinge,
                isPartiallyOpen: $duoIsPartiallyOpen
            ))
        }
        .accessibilityIdentifier("layout.iphoneDuo")
    }

    @ViewBuilder
    private var duoAdaptiveContent: some View {
        if #available(iOS 27.1, *) {
            // Native Apple iPhone Duo ArrangementView (.split):
            // - Closed outer display (taller than wide): vertical single flow respecting vertical side bar safe area
            // - Open inner display (wider than tall): symmetrical side-by-side split across displays
            // - Partially folded (Book / Tabletop): splits cleanly across the physical hinge crease!
            if horizontalSizeClass == .regular || duoIsPartiallyOpen {
                ArrangementView {
                    // Primary pane: Multi-track Waveform Timeline
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if duoIsPartiallyOpen {
                                Label("duo.pose.tabletop", systemImage: "rectangle.split.2x1")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Theme.accent.opacity(0.14), in: Capsule())
                            }
                            TrackTimelineSectionView(vm: vm)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                    .higScrollEdgeSoft()
                } secondary: {
                    // Secondary pane: Master Transport + Smart Blend Console
                    ScrollView {
                        VStack(spacing: 10) {
                            if shouldUnpinCaptureDock && !vm.isRecording {
                                idleCaptureDock
                            }
                            SmartBlendBannerView(vm: vm)
                            TransportDeckView(vm: vm, isCompactHeight: duoIsPartiallyOpen || isCompactHeight)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                    .higScrollEdgeSoft()
                }
                .arrangementViewStyle(.split)
            } else {
                // Closed outer display: compact single-column vertical flow with maximum vertical space
                ScrollView {
                    VStack(spacing: 10) {
                        if shouldUnpinCaptureDock && !vm.isRecording {
                            idleCaptureDock
                        }
                        SmartBlendBannerView(vm: vm)
                        TransportDeckView(vm: vm, isCompactHeight: true)
                        TrackTimelineSectionView(vm: vm)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 16)
                }
                .higScrollEdgeSoft()
            }
        } else {
            classicIPhoneBody
        }
    }

    /// Standard semantic `Label(title, systemImage:)` toolbar required by Apple HIG "Designing for iPhone Duo"
    /// so iOS 27.1+ can place items vertically along the side edge and overflow lower-priority items automatically.
    @ToolbarContentBuilder
    private var duoSemanticToolbar: some ToolbarContent {
        if #available(iOS 27.1, *) {
            // High-priority primary actions stay visible on the vertical side rail
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    vm.openExportSheet()
                } label: {
                    Label("action.export", systemImage: "square.and.arrow.up")
                }
                .disabled(!vm.canEdit || vm.tracks.isEmpty)
                .accessibilityIdentifier("toolbar.exportButton")

                if duoVerticalToolbarActive {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        if vm.isRecording { vm.finishRecording() } else { vm.requestStartRecording() }
                    } label: {
                        Label(
                            vm.isRecording ? "action.finish_recording" : "action.start_recording",
                            systemImage: vm.isRecording ? "stop.circle.fill" : "mic.fill"
                        )
                    }
                    .tint(vm.isRecording ? Theme.destructive : Theme.accent)
                    .disabled(vm.busyMessage != nil)
                    .accessibilityIdentifier("dock.recordButton")

                    Menu {
                        Button { triggerFileImport() } label: {
                            Label("import.from_files", systemImage: "folder")
                        }
                        Button { triggerPhotosImport() } label: {
                            Label("import.from_photos_video", systemImage: "film")
                        }
                    } label: {
                        Label("action.import_media", systemImage: "plus.circle")
                    }
                    .disabled(!vm.canEdit)
                    .accessibilityIdentifier("dock.importButton")
                }
            }
            .visibilityPriority(.high)

            if !vm.entitlement.isPro {
                ToolbarItem(placement: .secondaryAction) {
                    Button {
                        vm.openPaywall(reason: .general)
                    } label: {
                        Label("pro.nav_title", systemImage: "crown.fill")
                    }
                    .tint(Theme.accent)
                    .accessibilityIdentifier("toolbar.proButton")
                }
                .visibilityPriority(.low)
            }

            ToolbarOverflowMenu {
                Button {
                    vm.openSettings()
                } label: {
                    Label("settings.title", systemImage: "gearshape")
                }
                .accessibilityIdentifier("toolbar.settingsButton")
            }
        }
    }

    // MARK: - 3. Classic iPhone Shell (Single-Handed Mobile Ergonomics)

    private var classicIPhoneShell: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Theme.canvas.ignoresSafeArea()

                classicIPhoneBody

                bannerOverlay
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.85), value: vm.bannerMessage)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !shouldUnpinCaptureDock || vm.isRecording || vm.busyMessage != nil {
                    bottomFloatingDock
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        BrandMarkView(size: 26)
                        Text("app.title")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Theme.inkPrimary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .accessibilityElement(children: .combine)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !vm.entitlement.isPro {
                        Button {
                            vm.openPaywall(reason: .general)
                        } label: {
                            Text("PRO")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Theme.accent, in: Capsule())
                        }
                        .accessibilityLabel(Text("pro.title"))
                        .accessibilityIdentifier("toolbar.proButton")
                    }

                    Button {
                        vm.openExportSheet()
                    } label: {
                        Label("action.export", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                    }
                    .disabled(!vm.canEdit || vm.tracks.isEmpty)
                    .accessibilityIdentifier("toolbar.exportButton")

                    Button {
                        vm.openSettings()
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.body.weight(.medium))
                    }
                    .accessibilityLabel(Text("settings.title"))
                    .accessibilityIdentifier("toolbar.settingsButton")
                }
            }
        }
        .accessibilityIdentifier("layout.classicIPhone")
    }

    @ViewBuilder
    private var classicIPhoneBody: some View {
        if horizontalSizeClass == .regular || verticalSizeClass == .compact {
            GeometryReader { geo in
                let leftWidth = min(380, max(280, geo.size.width * 0.37))
                HStack(alignment: .top, spacing: 16) {
                    ScrollView {
                        VStack(spacing: 12) {
                            if shouldUnpinCaptureDock && !vm.isRecording {
                                idleCaptureDock
                            }
                            SmartBlendBannerView(vm: vm)
                            TransportDeckView(vm: vm, isCompactHeight: isCompactHeight)
                        }
                        .padding(.leading, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 20)
                    }
                    .higScrollEdgeSoft()
                    .frame(width: leftWidth)

                    ScrollView {
                        TrackTimelineSectionView(vm: vm)
                            .padding(.trailing, 16)
                            .padding(.top, 10)
                            .padding(.bottom, 20)
                    }
                    .higScrollEdgeSoft()
                    .frame(maxWidth: .infinity)
                }
            }
        } else {
            ScrollView {
                VStack(spacing: 12) {
                    if shouldUnpinCaptureDock && !vm.isRecording {
                        idleCaptureDock
                    }
                    SmartBlendBannerView(vm: vm)
                    TransportDeckView(vm: vm, isCompactHeight: false)
                    TrackTimelineSectionView(vm: vm)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 20)
            }
            .higScrollEdgeSoft()
        }
    }

    // MARK: - Shared Liquid Glass Floating Bottom Dock & Toast Banner

    @ViewBuilder
    private var bannerOverlay: some View {
        if let banner = vm.bannerMessage {
            toastBanner(banner)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(10)
        }
    }

    private var bottomFloatingDock: some View {
        VStack(spacing: 8) {
            if let busy = vm.busyMessage {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(Theme.accent)
                    Text(busy)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.inkPrimary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .higLiquidGlass(in: Capsule(), interactive: false)
                .accessibilityIdentifier("dock.busyIndicator")
            }

            if vm.isRecording {
                recordingDock
            } else if !isIPadWorkbench && !duoVerticalToolbarActive {
                idleCaptureDock
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, isCompactHeight ? 6 : 10)
    }

    private var recordingDock: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(Theme.destructive)
                    .frame(width: 10, height: 10)
                Text(formattedRecordingTime)
                    .font(.system(.headline, design: .monospaced).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.destructive)

                GeometryReader { geo in
                    Capsule()
                        .fill(Theme.destructive.opacity(0.22))
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(Theme.destructive)
                                .frame(width: max(6, geo.size.width * CGFloat(vm.recordingMeter)))
                        }
                }
                .frame(width: 56, height: 8)
            }
            .padding(.leading, 8)

            Spacer(minLength: 4)

            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                vm.finishRecording()
            } label: {
                Label("action.finish_recording", systemImage: "stop.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 46)
                    .background(Theme.destructive, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dock.finishRecordingButton")
        }
        .padding(8)
        .frame(maxWidth: horizontalSizeClass == .regular ? 460 : .infinity)
        .higLiquidGlass(in: Capsule(), tint: Theme.destructive.opacity(0.25), interactive: true)
    }

    private var idleCaptureDock: some View {
        let maxW: CGFloat = (horizontalSizeClass == .regular || isCompactHeight) ? 420 : .infinity
        let pad: CGFloat = isCompactHeight ? 6 : (isSeniorScale ? 10 : 8)
        return Group {
            if isSeniorScale {
                VStack(spacing: 10) {
                    recordButton
                    importMenuButton
                }
                .padding(pad)
                .higContentCard(cornerRadius: Theme.cardRadius, fill: Theme.surface, border: Theme.borderStrong)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        recordButton
                        importMenuButton
                    }
                    .frame(maxWidth: maxW)

                    VStack(spacing: 8) {
                        recordButton
                        importMenuButton
                    }
                }
                .padding(pad)
                .higLiquidGlass(in: RoundedRectangle(cornerRadius: isCompactHeight ? 24 : 28, style: .continuous), interactive: false)
            }
        }
    }

    private var recordButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            vm.requestStartRecording()
        } label: {
            Label("action.start_recording", systemImage: "mic.fill")
                .font((isSeniorScale ? Font.headline : Font.subheadline).weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(isSeniorScale ? 2 : 1)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 14)
                .padding(.vertical, isSeniorScale ? 10 : 0)
                .frame(maxWidth: .infinity, minHeight: isSeniorScale ? 56 : (isCompactHeight ? 42 : 48))
                .background(Theme.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!vm.canEdit)
        .opacity(vm.canEdit ? 1 : 0.45)
        .accessibilityIdentifier("dock.recordButton")
    }

    private var importMenuButton: some View {
        Menu {
            Button {
                triggerFileImport()
            } label: {
                Label("import.from_files", systemImage: "folder")
            }

            Button {
                triggerPhotosImport()
            } label: {
                Label("import.from_photos_video", systemImage: "film")
            }
        } label: {
            Label("action.import_media", systemImage: "plus.circle.fill")
                .font((isSeniorScale ? Font.headline : Font.subheadline).weight(.semibold))
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(isSeniorScale ? 2 : 1)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 14)
                .padding(.vertical, isSeniorScale ? 10 : 0)
                .frame(maxWidth: .infinity, minHeight: isSeniorScale ? 56 : (isCompactHeight ? 42 : 48))
                .background(Theme.surface.opacity(0.82), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.borderStrong, lineWidth: isSeniorScale ? 1.5 : 1))
        }
        .disabled(!vm.canEdit)
        .opacity(vm.canEdit ? 1 : 0.45)
        .accessibilityIdentifier("dock.importButton")
    }

    private func triggerFileImport() {
        vm.stopPlayback(reset: false)
        if !vm.canAddMoreTracksFreeCheck {
            vm.openPaywall(reason: .unlimitedTracks)
            return
        }
        isPresentingFileImporter = true
    }

    private func triggerPhotosImport() {
        vm.stopPlayback(reset: false)
        if !vm.canAddMoreTracksFreeCheck {
            vm.openPaywall(reason: .unlimitedTracks)
            return
        }
        isPresentingPhotosPicker = true
    }

    private var formattedRecordingTime: String {
        let secs = Int(vm.recordingElapsed)
        return String(format: "%02d:%02d", secs / 60, secs % 60)
    }

    private func toastBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(Theme.accent)
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.inkPrimary)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .higLiquidGlass(in: Capsule(), interactive: false)
        .accessibilityIdentifier("workspace.banner")
    }
}

/// Bridges iOS 27.1+ iPhone Duo hardware traits (`toolbarVerticalEdge` and `onHingeChange`)
/// cleanly while remaining 100% compatible with iOS 18–26 deployment targets.
private struct DuoEnvironmentBridge: ViewModifier {
    @Binding var verticalToolbarActive: Bool
    @Binding var hasHinge: Bool
    @Binding var isPartiallyOpen: Bool

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.modifier(DuoEnvironmentReader27(
                verticalToolbarActive: $verticalToolbarActive,
                hasHinge: $hasHinge,
                isPartiallyOpen: $isPartiallyOpen
            ))
        } else {
            content
        }
    }
}

@available(iOS 27.1, *)
private struct DuoEnvironmentReader27: ViewModifier {
    @Environment(\.toolbarVerticalEdge) private var toolbarVerticalEdge
    @Binding var verticalToolbarActive: Bool
    @Binding var hasHinge: Bool
    @Binding var isPartiallyOpen: Bool

    func body(content: Content) -> some View {
        content
            .onAppear {
                verticalToolbarActive = (toolbarVerticalEdge != nil)
            }
            .onChange(of: toolbarVerticalEdge) { _, newEdge in
                verticalToolbarActive = (newEdge != nil)
            }
            .onHingeChange { _, newContext in
                if let hinge = newContext.hinge {
                    hasHinge = true
                    isPartiallyOpen = (hinge.status == .partiallyOpen)
                } else {
                    hasHinge = false
                    isPartiallyOpen = false
                }
            }
    }
}

/// UIKit Share Sheet wrapper preserving clean custom filenames for AirDrop, Messages, Mail, etc.
private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
