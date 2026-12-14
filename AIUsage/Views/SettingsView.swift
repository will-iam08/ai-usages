import AppKit
import SwiftUI

enum SettingsDestination: Hashable {
    case general
    case tools
    case provider(ProviderID)

    func validated(in providers: [ProviderID]) -> Self {
        if case let .provider(id) = self, !providers.contains(id) { return .general }
        return self
    }
}

enum SettingsTabMotion {
    static let duration: TimeInterval = 0.22
    static let entranceOffset: CGFloat = 11
    static let entranceOpacity = 0.74

    static func animates(
        from current: SettingsDestination, to next: SettingsDestination, reduceMotion: Bool
    ) -> Bool {
        current != next && !reduceMotion
    }
}

private struct SettingsDetailMotionFrame {
    var horizontalOffset: CGFloat = 0
    var opacity = 1.0
}

struct SettingsView: View {
    @Bindable var store: UsageStore
    @Bindable var preferences: AppPreferences
    @Bindable var launchAtLogin: LaunchAtLoginController
    var sharing: UsageSharingController?
    var showDashboard: @MainActor () -> Void = {}

    @State private var destination: SettingsDestination = .general
    @Namespace private var selectionHighlight
    @State private var rowFrames: [ProviderID: CGRect] = [:]
    @State private var draggingProvider: ProviderID?
    @State private var dragTarget: ProviderID?

    @Environment(\.openURL) private var openURL
    @GlassAccessibility private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        store: UsageStore, preferences: AppPreferences, launchAtLogin: LaunchAtLoginController,
        sharing: UsageSharingController? = nil,
        initialDestination: SettingsDestination = .general,
        showDashboard: @escaping @MainActor () -> Void = {}
    ) {
        self.store = store
        self.preferences = preferences
        self.launchAtLogin = launchAtLogin
        self.sharing = sharing
        self.showDashboard = showDashboard
        _destination = State(initialValue: initialDestination)
    }

    private var visibleProviders: [ProviderID] {
        preferences.providerOrder.filter { store.states[$0]?.isToolInstalled != false }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                sidebar
                    .frame(width: 160)
                Divider()
                detailPane
                    .clipped()
            }
            .frame(height: 400)
            Divider()
            footer
        }
        .frame(width: MenuBarPanelRoute.settings.width, alignment: .top)
        .panelBackground(solid: reduceTransparency, level: preferences.liquidGlassLevel)
        .onAppear {
            store.setTrackedProviders(preferences.trackedProviderIDs)
            store.setRefreshInterval(preferences.refreshInterval)
            launchAtLogin.synchronize()
        }
        .onChange(of: preferences.refreshInterval) { _, interval in
            store.setRefreshInterval(interval)
        }
        .onChange(of: visibleProviders) { _, providers in destination = destination.validated(in: providers) }
    }

    @ViewBuilder
    private var detailPane: some View {
        let page = ScrollView {
            detail
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(17)
        }
        .scrollBounceBehavior(.basedOnSize)
        // Each page starts at the top. The animator belongs to the stable
        // viewport above it, not the page whose identity just changed.
        .id(destination)

        if reduceMotion {
            page
        } else {
            page.keyframeAnimator(initialValue: SettingsDetailMotionFrame(), trigger: destination) { view, frame in
                view.opacity(frame.opacity)
                    .offset(x: frame.horizontalOffset)
            } keyframes: { _ in
                KeyframeTrack(\.horizontalOffset) {
                    LinearKeyframe(SettingsTabMotion.entranceOffset, duration: 0)
                    CubicKeyframe(0, duration: SettingsTabMotion.duration)
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(SettingsTabMotion.entranceOpacity, duration: 0)
                    CubicKeyframe(1, duration: SettingsTabMotion.duration)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: showDashboard) { Label("Usage", systemImage: "chevron.left") }
                .glassButtonStyle(solid: reduceTransparency)
                .help("Back to usage")
            Text("Settings")
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
        .padding(.horizontal, 20)
        .frame(height: 54)
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                destinationRow(.general, title: "General", icon: "gearshape") {
                    EmptyView()
                }
                destinationRow(.tools, title: "Tools", icon: "wrench.and.screwdriver") {
                    EmptyView()
                }
                Text("Providers")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 9)
                    .padding(.top, 11)
                    .accessibilityAddTraits(.isHeader)

                if visibleProviders.isEmpty {
                    Text("No tools detected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 9)
                }
                ForEach(visibleProviders, id: \.self) { provider in
                    destinationRow(.provider(provider), title: provider.displayName, icon: nil) {
                        providerGrip(provider)
                    }
                    .overlay(alignment: .top) {
                        if dragTarget == provider {
                            Capsule().fill(.tint).frame(height: 2)
                                .padding(.horizontal, 5)
                                .allowsHitTesting(false)
                        }
                    }
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .named("settings-source-list"))
                    } action: { rowFrames[provider] = $0 }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 11)
            .coordinateSpace(.named("settings-source-list"))
        }
        .scrollIndicators(.never)
        .background(.primary.opacity(0.035))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Settings categories")
    }

    private func destinationRow<Accessory: View>(
        _ item: SettingsDestination, title: String, icon: String?, @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        HStack(spacing: 0) {
            Button {
                guard destination != item else { return }
                if SettingsTabMotion.animates(from: destination, to: item, reduceMotion: reduceMotion) {
                    withAnimation(.smooth(duration: SettingsTabMotion.duration, extraBounce: 0)) {
                        destination = item
                    }
                } else {
                    destination = item
                }
            } label: {
                HStack(spacing: 8) {
                    if let icon {
                        Image(systemName: icon).frame(width: 15)
                    } else if case let .provider(id) = item {
                        ProviderIcon(provider: id, size: 15).frame(width: 15)
                    }
                    Text(title).font(.callout).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 9)
                .padding(.trailing, 4)
                .frame(minHeight: 33)
                .contentShape(Rectangle())
            }
            .buttonStyle(TactileButtonStyle())
            .accessibilityAddTraits(destination == item ? .isSelected : [])
            accessory()
        }
        .background {
            if destination == item {
                let highlight = RoundedRectangle(cornerRadius: 9)
                    .fill(Color.accentColor.opacity(0.22))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                if reduceMotion {
                    highlight
                } else {
                    highlight.matchedGeometryEffect(id: "selected-category", in: selectionHighlight)
                }
            }
        }
    }

    private func providerGrip(_ provider: ProviderID) -> some View {
        Image(systemName: "line.3.horizontal")
            .font(.caption)
            .foregroundStyle(.tertiary)
            .frame(width: 23, height: 33)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .named("settings-source-list"))
                    .onChanged { gesture in
                        draggingProvider = provider
                        dragTarget = ProviderRowDrag.target(of: provider, at: gesture.location.y,
                                                            order: visibleProviders, frames: rowFrames)
                    }
                    .onEnded { _ in
                        if let target = dragTarget {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                                preferences.moveProvider(provider, to: target)
                            }
                        }
                        draggingProvider = nil
                        dragTarget = nil
                    }
            )
            .nativeControlFeedback(draggingProvider == provider, motion: .slider)
            .pointerStyle(draggingProvider == provider ? .grabActive : .grabIdle)
            .help("Drag to reorder \(provider.displayName)")
            .accessibilityLabel("Reorder \(provider.displayName)")
            .accessibilityAction(named: "Move Up") { preferences.moveProvider(provider, by: -1, within: visibleProviders) }
            .accessibilityAction(named: "Move Down") { preferences.moveProvider(provider, by: 1, within: visibleProviders) }
    }

    @ViewBuilder private var detail: some View {
        switch destination {
        case .general: general
        case .tools: UsageToolsView(store: store, preferences: preferences)
        case let .provider(id):
            ProviderDetail(
                store: store, preferences: preferences, id: id
            )
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("General", detail: "Control how usage appears on this Mac.")
            SettingLine("Numbers") {
                Picker("Numbers", selection: $preferences.usageDisplayMode) {
                    ForEach(UsageDisplayMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 116)
                .nativeControlFeedback(preferences.usageDisplayMode)
            }
            Divider()
            SettingLine("Refresh") {
                Picker("Refresh", selection: $preferences.refreshInterval) {
                    ForEach(RefreshIntervalOption.allCases) { option in Text(option.title).tag(option) }
                }
                .labelsHidden().frame(width: 145)
                .nativeControlFeedback(preferences.refreshInterval)
            }
            Divider()
            SettingLine("Liquid Glass") {
                VStack(alignment: .trailing, spacing: 3) {
                    Slider(value: Binding(
                        get: { preferences.liquidGlassLevel.sliderPosition },
                        set: { preferences.liquidGlassLevel = LiquidGlassLevel(sliderPosition: $0) }
                    ), in: LiquidGlassLevel.sliderRange, step: 1,
                           label: { Text("Liquid Glass opacity") }, tick: { SliderTick($0) })
                    .labelsHidden().frame(width: 145)
                    .accessibilityValue(preferences.liquidGlassLevel.title)
                    .nativeControlFeedback(preferences.liquidGlassLevel, motion: .slider)
                    .disabled(reduceTransparency)
                    Text(reduceTransparency ? "Reduce Transparency is on" : preferences.liquidGlassLevel.title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .contentTransition(reduceMotion ? .identity : .opacity)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.16),
                                   value: preferences.liquidGlassLevel)
                        .accessibilityHidden(!reduceTransparency)
                }
            }
            Divider()
            SettingLine("Launch at Login") {
                Toggle("Launch at Login", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                .nativeControlFeedback(launchAtLogin.isEnabled)
            }
            if launchAtLogin.requiresApproval || launchAtLogin.errorMessage != nil {
                Text(launchAtLogin.errorMessage ?? "Approval needed in System Settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            SettingLine("Share with other apps") {
                Toggle("Share with other apps", isOn: $preferences.isUsageSharingEnabled)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    .nativeControlFeedback(preferences.isUsageSharingEnabled)
            }
            sharingDetail
        }
    }

    @ViewBuilder private var sharingDetail: some View {
        if let failure = sharing?.failure {
            Label(failure.summary, systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(.orange)
                .help(failure.reason)
        } else {
            HStack(spacing: 8) {
                Text("Shares limits, not sign-in tokens.").foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if preferences.isUsageSharingEnabled, let sharing {
                    Button("Show File") { Self.reveal(sharing.fileURL) }
                        .buttonStyle(TactileButtonStyle(presentation: .link))
                }
                actionLink("Learn More", to: AppLinks.sharingGuide)
            }
            .font(.caption)
        }
    }

    private static func reveal(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let parent = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) { NSWorkspace.shared.open(parent) }
        }
    }

    private func actionLink(_ title: String, to url: URL) -> some View {
        Button(title) { openURL(url) }
            .buttonStyle(TactileButtonStyle(presentation: .link))
            .accessibilityAddTraits(.isLink)
    }

    private var footer: some View {
        HStack {
            actionLink("Project on GitHub", to: AppLinks.repository)
            Spacer()
            Button("Quit \(AIUsageBrand.name)") { NSApplication.shared.terminate(nil) }
                .glassButtonStyle(solid: reduceTransparency)
        }
        .font(.caption)
        .padding(.horizontal, 20)
        .frame(height: 43)
    }
}

private struct SettingLine<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.callout)
                .layoutPriority(1)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            content
        }
        .frame(minHeight: 31)
    }
}

private func sectionTitle(_ title: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
        Text(detail).font(.caption).foregroundStyle(.secondary)
    }
    .padding(.bottom, 4)
}

private struct ProviderDetail: View {
    @Bindable var store: UsageStore
    @Bindable var preferences: AppPreferences
    let id: ProviderID

    private var state: ProviderState? { store.states[id] }
    private var tracking: Bool { preferences.isTracking(id) }
    private var visible: Bool { preferences.isProviderShownInMenuBar(id) }
    private var metrics: [MenuBarItemID] { store.availableMenuBarItems(for: id) }
    private var selected: [MenuBarMetricID] { preferences.selectedMenuBarMetrics(for: id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProviderIcon(provider: id, size: 27)
                VStack(alignment: .leading, spacing: 3) {
                    Text(id.displayName).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    if tracking {
                        ProviderStatusView(state: state)
                    } else {
                        Text("Not tracked").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 6)

            SettingLine("Track usage") {
                Toggle("Track \(id.displayName)", isOn: Binding(
                    get: { tracking },
                    set: { enabled in
                        preferences.setTracking(enabled, for: id)
                        store.setTrackedProviders(preferences.trackedProviderIDs)
                    }
                ))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                .nativeControlFeedback(tracking)
            }
            Divider()
            SettingLine("Show in menu bar") {
                Toggle("Show \(id.displayName) in menu bar", isOn: Binding(
                    get: { visible },
                    set: { preferences.setMenuBarVisibility($0, for: id, availableItems: metrics) }
                ))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                .nativeControlFeedback(visible)
                .disabled(!tracking || (!visible && selected.isEmpty && metrics.isEmpty))
            }
            Divider()
            if tracking && visible && !metrics.isEmpty {
                Text("Metrics shown in the menu bar").font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(metrics) { item in
                        Toggle(item.metric.title, isOn: Binding(
                            get: { selected.contains(item.metric) },
                            set: { preferences.setMenuBarMetric($0, item: item, availableItems: metrics) }
                        ))
                        .toggleStyle(.checkbox).controlSize(.small)
                        .nativeControlFeedback(selected.contains(item.metric))
                        .padding(.vertical, 3)
                    }
                }
            } else {
                Text(metricsHint).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var metricsHint: String {
        if !tracking { return "Turn on Track usage to start reading this tool’s limits." }
        if metrics.isEmpty {
            if state?.isRefreshing == true { return "Loading available metrics…" }
            if let failure = state?.failure { return failure.message }
            return "No usage metrics returned yet."
        }
        return "Turn on Show in menu bar to choose which metrics appear."
    }
}
/// Where a dragged provider row belongs.
enum ProviderRowDrag {
    /// The provider whose place the dragged row takes, or `nil` to stay.
    ///
    /// A row is passed only once the pointer crosses its middle. Rows differ
    /// in height, so swapping as soon as the pointer entered one would leave
    /// the pointer over the row it had just swapped with, and the two would
    /// trade places on every move. Direction comes from the order rather than
    /// the frames, which still describe the old layout until it is redrawn.
    static func target(
        of provider: ProviderID,
        at y: CGFloat,
        order: [ProviderID],
        frames: [ProviderID: CGRect]
    ) -> ProviderID? {
        guard let index = order.firstIndex(of: provider) else { return nil }
        let passedBelow = order[(index + 1)...].last { below in
            frames[below].map { y > $0.midY } ?? false
        }
        let passedAbove = order[..<index].first { above in
            frames[above].map { y < $0.midY } ?? false
        }
        return passedBelow ?? passedAbove
    }
}

/// Lays out its views in a row and continues on the next line when the
/// row is full, so a provider with many metrics never truncates one.
struct WrappingHStack: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 4

    private struct Line {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let lines = lines(for: subviews, maxWidth: proposal.width ?? .infinity)
        let height = lines.map(\.height).reduce(0, +) +
            lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: lines.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var y = bounds.minY
        for line in lines(for: subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for index in line.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (line.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private func lines(for subviews: Subviews, maxWidth: CGFloat) -> [Line] {
        var lines: [Line] = []
        var current = Line()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !current.indices.isEmpty,
               current.width + spacing + size.width > maxWidth {
                lines.append(current)
                current = Line()
            }
            current.width += (current.indices.isEmpty ? 0 : spacing) + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty {
            lines.append(current)
        }
        return lines
    }
}

private struct ProviderStatusView: View {
    let state: ProviderState?

    var body: some View {
        let presentation = ProviderStatusPresentation(state: state)

        Label(presentation.text, systemImage: presentation.systemImage)
            .font(.caption)
            .foregroundStyle(presentation.color)
            .labelStyle(.titleAndIcon)
            .accessibilityLabel(presentation.text)
    }
}

private struct ProviderStatusPresentation {
    let text: String
    let systemImage: String
    let color: Color

    init(state: ProviderState?) {
        guard let state else {
            text = "Checking…"
            systemImage = "clock"
            color = .secondary
            return
        }

        if let failure = state.failure {
            switch failure.kind {
            case .authentication:
                text = "Not logged in"
                systemImage = "person.crop.circle.badge.exclamationmark"
                color = .orange
            case .rateLimited:
                text = "Rate limited"
                systemImage = "hourglass"
                color = .orange
            case .loginExpired:
                text = state.snapshot == nil
                    ? "Login expired"
                    : "Showing last update"
                systemImage = "exclamationmark.triangle"
                color = .orange
            case .transient, .invalidResponse, .storage:
                text = state.snapshot == nil
                    ? "Temporarily unavailable"
                    : "Showing last update"
                systemImage = "exclamationmark.triangle"
                color = .orange
            }
            return
        }

        if state.snapshot != nil {
            text = "Connected"
            systemImage = "checkmark.circle.fill"
            color = .green
        } else {
            text = state.isRefreshing ? "Checking…" : "Waiting for usage"
            systemImage = "clock"
            color = .secondary
        }
    }
}
