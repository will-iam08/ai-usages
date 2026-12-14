import AppKit
import Observation
import SwiftUI

@MainActor
protocol ApplicationActivating: AnyObject {
    func activate()
}

extension NSApplication: ApplicationActivating {}

@MainActor
enum MenuBarStatusImageRenderer {
    private static let iconSize: CGFloat = 15
    private static let iconTextSpacing: CGFloat = 3
    private static let labelValueSpacing: CGFloat = 1
    private static let separatorSpacing: CGFloat = 3
    private static let staleSpacing: CGFloat = 1
    private static let suffixSpacing: CGFloat = 1
    private static let microLabelRaise: CGFloat = 2
    private static let providerSpacing: CGFloat = 9

    private struct TextRun {
        let text: String
        let size: NSSize

        var width: CGFloat { ceil(size.width) }
    }

    private struct MetricRun {
        let label: TextRun?
        let value: TextRun
        let staleIndicator: TextRun?
        let riskIndicator: NSImage?
        let width: CGFloat
    }

    /// The widest the label may be. The menu bar is shared with the notch and
    /// the person's other status items, so the label gives way, not them.
    static let maxWidth: CGFloat = 160

    /// How much of the label survives, from everything to the icons alone.
    /// Each step keeps the cuts of the one before it.
    enum Compactness: Int, CaseIterable, Sendable {
        case full
        case withoutLabels
        case firstMetricOnly
        case iconsOnly
    }

    /// What `image(for:font:)` draws.
    struct Fit: Equatable, Sendable {
        let compactness: Compactness
        /// The providers drawn, leading ones first.
        let providers: [ProviderID]
        let width: CGFloat
    }

    private struct Entry {
        let provider: ProviderID
        let metrics: [MetricRun]
        let suffix: TextRun?
        let width: CGFloat
    }

    @MainActor
    private struct Layout {
        let compactness: Compactness
        let entries: [Entry]

        var width: CGFloat {
            entries.map(\.width).reduce(0, +) +
                MenuBarStatusImageRenderer.providerSpacing *
                CGFloat(max(entries.count - 1, 0))
        }
    }

    static func fit(
        for groups: [MenuBarProviderReadings],
        font: NSFont
    ) -> Fit {
        let layout = fittingLayout(for: groups, font: font)
        return Fit(
            compactness: layout.compactness,
            providers: layout.entries.map(\.provider),
            width: ceil(layout.width)
        )
    }

    /// The width of the whole label at one level, before anything is dropped
    /// for want of room.
    static func width(
        for groups: [MenuBarProviderReadings],
        compactness: Compactness,
        font: NSFont
    ) -> CGFloat {
        ceil(layout(for: groups, compactness: compactness, font: font).width)
    }

    static func image(
        for groups: [MenuBarProviderReadings],
        font: NSFont
    ) -> NSImage {
        let microFont = microFont(for: font)
        let separator = textRun("·", font: microFont)
        let layout = fittingLayout(for: groups, font: font)
        let entries = layout.entries
        let valueAttributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black
        ]
        let microAttributes: [NSAttributedString.Key: Any] = [
            .font: microFont,
            .foregroundColor: NSColor.black
        ]
        let width = layout.width
        let height = max(
            iconSize,
            ceil(font.ascender - font.descender + font.leading),
            ceil(
                microFont.ascender -
                    microFont.descender +
                    microFont.leading +
                    microLabelRaise
            )
        )

        let image = NSImage(
            size: NSSize(width: ceil(width), height: ceil(height)),
            flipped: false
        ) { destination in
            var x = destination.minX

            for (index, entry) in entries.enumerated() {
                let icon = icon(for: entry.provider)
                icon.draw(
                    in: NSRect(
                        x: x,
                        y: destination.midY - iconSize / 2,
                        width: iconSize,
                        height: iconSize
                    ),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1
                )
                x += iconSize

                if !entry.metrics.isEmpty {
                    x += iconTextSpacing
                }
                for (metricIndex, metric) in entry.metrics.enumerated() {
                    if metricIndex > 0 {
                        x += separatorSpacing
                        (separator.text as NSString).draw(
                            at: NSPoint(
                                x: x,
                                y: destination.midY -
                                    separator.size.height / 2
                            ),
                            withAttributes: microAttributes
                        )
                        x += separator.width + separatorSpacing
                    }

                    if let label = metric.label {
                        (label.text as NSString).draw(
                            at: NSPoint(
                                x: x,
                                y: destination.midY -
                                    label.size.height / 2 +
                                    microLabelRaise
                            ),
                            withAttributes: microAttributes
                        )
                        x += label.width + labelValueSpacing
                    }

                    (metric.value.text as NSString).draw(
                        at: NSPoint(
                            x: x,
                            y: destination.midY -
                                metric.value.size.height / 2
                        ),
                        withAttributes: valueAttributes
                    )
                    x += metric.value.width

                    if metricIndex == entry.metrics.count - 1,
                       let suffix = entry.suffix {
                        x += suffixSpacing
                        (suffix.text as NSString).draw(
                            at: NSPoint(
                                x: x,
                                y: destination.midY -
                                    suffix.size.height / 2
                            ),
                            withAttributes: microAttributes
                        )
                        x += suffix.width
                    }

                    if let staleIndicator = metric.staleIndicator {
                        x += staleSpacing
                        (staleIndicator.text as NSString).draw(
                            at: NSPoint(
                                x: x,
                                y: destination.midY -
                                    staleIndicator.size.height / 2
                            ),
                            withAttributes: microAttributes
                        )
                        x += staleIndicator.width
                    }

                    if let riskIndicator = metric.riskIndicator {
                        x += staleSpacing
                        riskIndicator.draw(
                            in: NSRect(
                                x: x,
                                y: destination.midY -
                                    riskIndicator.size.height / 2,
                                width: riskIndicator.size.width,
                                height: riskIndicator.size.height
                            ),
                            from: .zero,
                            operation: .sourceOver,
                            fraction: 1
                        )
                        x += ceil(riskIndicator.size.width)
                    }
                }

                if index < entries.count - 1 {
                    x += providerSpacing
                }
            }

            return true
        }
        image.isTemplate = true
        return image
    }

    private static func microFont(for font: NSFont) -> NSFont {
        NSFont.systemFont(
            ofSize: max(8, floor(font.pointSize * 0.62)),
            weight: .semibold
        )
    }

    /// The least compact layout that fits `maxWidth`. When even the icons are
    /// too wide, trailing providers are dropped, and the first one stays.
    private static func fittingLayout(
        for groups: [MenuBarProviderReadings],
        font: NSFont
    ) -> Layout {
        for compactness in Compactness.allCases {
            let candidate = layout(
                for: groups,
                compactness: compactness,
                font: font
            )
            if ceil(candidate.width) <= maxWidth { return candidate }
        }
        var kept = layout(for: groups, compactness: .iconsOnly, font: font)
        while kept.entries.count > 1 && ceil(kept.width) > maxWidth {
            kept = Layout(
                compactness: kept.compactness,
                entries: Array(kept.entries.dropLast())
            )
        }
        return kept
    }

    private static func layout(
        for groups: [MenuBarProviderReadings],
        compactness: Compactness,
        font: NSFont
    ) -> Layout {
        let microFont = microFont(for: font)
        let separator = textRun("·", font: microFont)
        let entries = groups.map { group in
            let presentation = MenuBarProviderPresentation(group: group)
            let shown: [MenuBarMetricPresentation] = switch compactness {
            case .full, .withoutLabels:
                presentation.metrics
            case .firstMetricOnly:
                Array(presentation.metrics.prefix(1))
            case .iconsOnly:
                []
            }
            let metrics = shown.map { metric in
                let label = compactness == .full
                    ? metric.label.map { textRun($0, font: microFont) }
                    : nil
                let value = textRun(metric.valueText, font: font)
                let staleIndicator = metric.showsStaleIndicator
                    ? textRun("⚠︎", font: microFont)
                    : nil
                // Stale data makes the pace doubtful, so stale wins.
                let riskIndicator = metric.showsRiskIndicator && staleIndicator == nil
                    ? riskImage(font: microFont)
                    : nil
                return MetricRun(
                    label: label,
                    value: value,
                    staleIndicator: staleIndicator,
                    riskIndicator: riskIndicator,
                    width:
                        (label?.width ?? 0) +
                        (label == nil ? 0 : labelValueSpacing) +
                        value.width +
                        (staleIndicator == nil ? 0 : staleSpacing) +
                        (staleIndicator?.width ?? 0) +
                        (riskIndicator == nil ? 0 : staleSpacing) +
                        ceil(riskIndicator?.size.width ?? 0)
                )
            }
            let separatorsWidth =
                (separator.width + separatorSpacing * 2) *
                CGFloat(max(metrics.count - 1, 0))
            let suffix = metrics.isEmpty
                ? nil
                : presentation.sharedSuffix.map {
                    textRun($0, font: microFont)
                }
            let valuesWidth =
                metrics.map(\.width).reduce(0, +) +
                separatorsWidth +
                (suffix == nil ? 0 : suffixSpacing) +
                (suffix?.width ?? 0)
            let width = iconSize + (
                metrics.isEmpty ? 0 : iconTextSpacing + ceil(valuesWidth)
            )
            return Entry(
                provider: group.provider,
                metrics: metrics,
                suffix: suffix,
                width: width
            )
        }
        return Layout(compactness: compactness, entries: entries)
    }

    private static func textRun(_ text: String, font: NSFont) -> TextRun {
        TextRun(
            text: text,
            size: (text as NSString).size(withAttributes: [
                .font: font
            ])
        )
    }

    /// The same hourglass the panel shows on a session that runs out before
    /// its reset.
    private static func riskImage(font: NSFont) -> NSImage? {
        NSImage(
            systemSymbolName: "hourglass",
            accessibilityDescription: nil
        )?.withSymbolConfiguration(
            NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .semibold)
        )
    }

    private static func icon(for provider: ProviderID) -> NSImage {
        ProviderIcon.templateImage(for: provider, size: iconSize)
    }
}

enum MenuBarPanelRoute: Equatable {
    case dashboard
    case settings
    case tools

    var width: CGFloat {
        switch self {
        case .dashboard:
            392
        case .settings, .tools:
            560
        }
    }
}

// Separate geometry from AppKit so it can be exercised on a single display.
enum MenuBarPanelPlacement {
    static let screenInset: CGFloat = 8
    static let anchorGap: CGFloat = 5

    static func top(in visibleFrame: CGRect, anchor: CGRect?) -> CGFloat {
        min(visibleFrame.maxY - screenInset, (anchor?.minY ?? visibleFrame.maxY) - anchorGap)
    }

    static func availableHeight(in visibleFrame: CGRect, anchor: CGRect?) -> CGFloat {
        max(1, top(in: visibleFrame, anchor: anchor) - visibleFrame.minY - screenInset)
    }

    static func frame(size: CGSize, visibleFrame: CGRect, anchor: CGRect?) -> CGRect {
        let width = min(max(1, size.width), max(1, visibleFrame.width - 2 * screenInset))
        let height = min(max(1, size.height), availableHeight(in: visibleFrame, anchor: anchor))
        // Keep every route at the screen's right edge. The status item
        // still supplies the display and vertical clearance, not the x position.
        let rightAlignedX = max(visibleFrame.minX + screenInset, visibleFrame.maxX - screenInset - width)
        return CGRect(
            x: rightAlignedX,
            y: top(in: visibleFrame, anchor: anchor) - height,
            width: width,
            height: height
        )
    }

    static func usableAnchor(
        _ anchor: CGRect?, in screenFrame: CGRect, notch: ClosedRange<CGFloat>?
    ) -> CGRect? {
        guard let anchor, !anchor.isEmpty, screenFrame.contains(CGPoint(x: anchor.midX, y: anchor.midY)),
              notch?.contains(anchor.midX) != true else { return nil }
        return anchor
    }
}

enum GlassPanelMotion {
    static let openingDuration: TimeInterval = 0.25
    static let closingDuration: TimeInterval = 0.18
    static let routeDuration: TimeInterval = 0.25
    static func routeOffset(from previous: MenuBarPanelRoute, to next: MenuBarPanelRoute) -> CGFloat {
        if previous == next { return 0 }
        return next == .dashboard ? -32 : 32
    }
    static let openingLift: CGFloat = 6
    static let closingLift: CGFloat = 4

    static func shouldAnimate(requested: Bool, reduceMotion: Bool) -> Bool {
        requested && !reduceMotion
    }
}

@MainActor
final class UsageGlassPanel: NSPanel {
    var onDismiss: (() -> Void)?
    private(set) var isTransitioningRoute = false
    private var routeGeneration = 0

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        // The SwiftUI glass supplies its own depth. AppKit's cached
        // window shadow can still draw a rectangular rim around that glass.
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        isExcludedFromWindowsMenu = true
        hidesOnDeactivate = false
        setAccessibilityLabel(AIUsageBrand.name)
    }

    func present(animate: Bool, isOpening: Bool = false) {
        let usesMotion = GlassPanelMotion.shouldAnimate(
            requested: animate, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
        if !usesMotion {
            alphaValue = 1
            makeKeyAndOrderFront(nil)
            return
        }
        let curve = CAMediaTimingFunction(controlPoints: 0.18, 0.84, 0.36, 1.0)
        let duration = isOpening ? GlassPanelMotion.openingDuration : GlassPanelMotion.routeDuration
        alphaValue = isOpening ? 0.32 : 0.86
        if isOpening {
            animateContentLift(from: GlassPanelMotion.openingLift, to: 0, duration: duration, curve: curve)
        }
        makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = curve
            animator().alphaValue = 1
        }
    }

    func presentRoute(
        destination frame: CGRect, entranceOffset: CGFloat, settled: @escaping @MainActor @Sendable () -> Void
    ) {
        routeGeneration += 1
        let generation = routeGeneration
        guard GlassPanelMotion.shouldAnimate(requested: entranceOffset != 0,
                reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) else {
            isTransitioningRoute = false
            setFrame(frame, display: true)
            present(animate: false)
            settled()
            return
        }
        isTransitioningRoute = true
        let curve = CAMediaTimingFunction(controlPoints: 0.20, 0.80, 0.30, 1.0)
        if let layer = contentView?.layer {
            let slide = CABasicAnimation(keyPath: "transform.translation.x")
            slide.fromValue = entranceOffset
            slide.toValue = 0
            slide.duration = GlassPanelMotion.routeDuration
            slide.timingFunction = curve
            slide.isAdditive = true
            layer.add(slide, forKey: "settings-route-slide")
        }
        alphaValue = 0.62
        makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = GlassPanelMotion.routeDuration
            context.timingFunction = curve
            animator().setFrame(frame, display: true)
            animator().alphaValue = 1
        } completionHandler: { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.routeGeneration == generation else { return }
                self.isTransitioningRoute = false
                settled()
            }
        }
    }

    func animateOut(_ done: @escaping @MainActor @Sendable () -> Void) {
        routeGeneration += 1
        isTransitioningRoute = false
        ignoresMouseEvents = true
        guard GlassPanelMotion.shouldAnimate(requested: isVisible,
                reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) else {
            done()
            return
        }
        let curve = CAMediaTimingFunction(controlPoints: 0.35, 0, 0.7, 1)
        let duration = GlassPanelMotion.closingDuration
        animateContentLift(from: 0, to: GlassPanelMotion.closingLift, duration: duration, curve: curve)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = curve
            animator().alphaValue = 0
        } completionHandler: {
            DispatchQueue.main.async { done() }
        }
    }

    private func animateContentLift(
        from: CGFloat, to: CGFloat, duration: TimeInterval, curve: CAMediaTimingFunction
    ) {
        // Keep the real window frame fixed so page changes and data updates
        // can resize normally while the decorative translation is playing.
        guard let contentView, let layer = contentView.layer else { return }
        let direction: CGFloat = layer.isGeometryFlipped ? -1 : 1
        let lift = CABasicAnimation(keyPath: "transform.translation.y")
        lift.fromValue = from * direction
        lift.toValue = to * direction
        lift.duration = duration
        lift.timingFunction = curve
        lift.isAdditive = true
        layer.add(lift, forKey: "glass-panel-lift")
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onDismiss?() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            cancelOperation(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}

@MainActor
private final class PanelHostingController: NSHostingController<AnyView> {
    var onSizeChange: (() -> Void)?

    override var preferredContentSize: NSSize {
        didSet {
            if oldValue != preferredContentSize { onSizeChange?() }
        }
    }
}

@MainActor
final class MenuBarController: NSObject, NSWindowDelegate {
    private let store: UsageStore
    private let preferences: AppPreferences
    private let launchAtLogin: LaunchAtLoginController
    private let sharing: UsageSharingController?
    private let statusBar: NSStatusBar
    private let application: any ApplicationActivating

    private var statusItem: NSStatusItem?
    private var panel: UsageGlassPanel?
    private var closingPanel: UsageGlassPanel?
    private var closingCompletion: (@MainActor @Sendable () -> Void)?
    private var isQuitting = false
    private var panelHost: PanelHostingController?
    private var panelRoute: MenuBarPanelRoute = .dashboard
    private var isStarted = false
    private var outsideClickMonitor: Any?
    private var lostFocusObserver: NSObjectProtocol?
    private var isLayingOut = false

    init(
        store: UsageStore,
        preferences: AppPreferences,
        launchAtLogin: LaunchAtLoginController,
        sharing: UsageSharingController? = nil,
        statusBar: NSStatusBar = .system,
        application: any ApplicationActivating = NSApplication.shared
    ) {
        self.store = store
        self.preferences = preferences
        self.launchAtLogin = launchAtLogin
        self.sharing = sharing
        self.statusBar = statusBar
        self.application = application
        super.init()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        let item = statusBar.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        if let button = item.button {
            button.target = self
            button.action = #selector(togglePanel(_:))
            button.imagePosition = .imageLeading
            button.imageScaling = .scaleProportionallyDown
            button.font = .monospacedDigitSystemFont(
                ofSize: NSFont.systemFontSize,
                weight: .regular
            )
        }

        trackMenuBarState()
        store.start()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        store.stop()
        dismissPanel(animated: false)
        finishClosingPanel()

        if let statusItem {
            statusBar.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    private func animateStatusItemFeedback() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let button = statusItem?.button else { return }
        button.wantsLayer = true
        // Accent the click without shifting or scaling the notch-constrained item.
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 0.70
        pulse.toValue = 1.0
        pulse.duration = 0.17
        pulse.timingFunction = CAMediaTimingFunction(name: .easeOut)
        button.layer?.add(pulse, forKey: "statusItemControlFeedback")
    }

    @objc
    private func togglePanel(_ sender: Any?) {
        animateStatusItemFeedback()
        if panel?.isVisible == true {
            dismissPanel()
        } else {
            showPanel(route: .dashboard)
        }
    }

    func showSettings() {
        guard isStarted else { return }
        preferences.markInitialSetupCompleted()
        showPanel(route: .settings)
    }

    func showDashboard() {
        showPanel(route: .dashboard)
    }

    func showTools() {
        showPanel(route: .tools)
    }

    private func showPanel(route: MenuBarPanelRoute) {
        guard isStarted, !isQuitting, placement != nil else { return }
        finishClosingPanel()
        if let panel, panel.isVisible {
            let previous = panelRoute
            guard previous != route else { return }
            installContent(for: route, in: panel, resizeImmediately: false)
            let frame = fittedPanelFrame() ?? panel.frame
            panel.presentRoute(destination: frame,
                               entranceOffset: GlassPanelMotion.routeOffset(from: previous, to: route)) { [weak self, weak panel] in
                guard let self, let panel, self.panel === panel else { return }
                self.updatePanelFrame()
            }
            return
        }

        let panel = UsageGlassPanel()
        // Nil keeps system appearance. Explicit overrides are only for preview.
        panel.appearance = NSApp.appearance
        panel.delegate = self
        panel.onDismiss = { [weak self] in self?.dismissPanel() }
        self.panel = panel

        application.activate()
        installContent(for: route, in: panel)
        panel.present(animate: true, isOpening: true)
        // The menu bar item may be hidden by the notch; reopen still comes here.
        installDismissalObservers()
    }

    private func installContent(
        for route: MenuBarPanelRoute, in panel: UsageGlassPanel, resizeImmediately: Bool = true
    ) {
        let rootView: AnyView
        switch route {
        case .dashboard:
            rootView = AnyView(DashboardRootView(
                store: store, launchAtLogin: launchAtLogin, preferences: preferences,
                maxHeight: panelMaxHeight, openSettings: { [weak self] in self?.showSettings() },
                openTools: { [weak self] in self?.showTools() }
            ))
        case .settings, .tools:
            rootView = AnyView(SettingsRootView(
                store: store, preferences: preferences, launchAtLogin: launchAtLogin,
                sharing: sharing, initialDestination: route == .tools ? .tools : .general,
                showDashboard: { [weak self] in self?.showDashboard() }
            ))
        }

        panelRoute = route
        let host = PanelHostingController(rootView: rootView)
        host.sizingOptions = [.preferredContentSize]
        // The glass renderer can paint faint pixels beyond its SwiftUI clip.
        // Mask the complete hosting layer, not just the view under the glass.
        host.view.wantsLayer = true
        host.view.layer?.cornerCurve = .continuous
        host.view.layer?.cornerRadius = GlassCorners.panelRadius
        host.view.layer?.masksToBounds = true
        panelHost?.onSizeChange = nil
        panelHost = host
        panel.contentViewController = host
        if resizeImmediately { updatePanelFrame() }
        host.onSizeChange = { [weak self, weak host] in
            // AppKit may report during layout. Resize only on the next turn
            // and do not let a notification from an old page resize the panel.
            DispatchQueue.main.async { [weak self, weak host] in
                guard let self, let host, self.panelHost === host else { return }
                self.updatePanelFrame()
            }
        }
    }

    private var placement: (screen: NSScreen, anchor: CGRect?)? {
        let button = statusItem?.button
        let statusWindow = button?.window
        guard let screen = statusWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first else { return nil }
        let candidate = statusWindow.flatMap { window in
            button.map { window.convertToScreen($0.convert($0.bounds, to: nil)) }
        }
        var notch: ClosedRange<CGFloat>?
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           left.maxX < right.minX {
            notch = left.maxX...right.minX
        }
        return (screen, MenuBarPanelPlacement.usableAnchor(candidate, in: screen.frame, notch: notch))
    }

    private var panelMaxHeight: CGFloat? {
        guard let (screen, anchor) = placement else { return nil }
        return MenuBarPanelPlacement.availableHeight(in: screen.visibleFrame, anchor: anchor)
    }

    private func fittedPanelFrame() -> CGRect? {
        guard let host = panelHost, let (screen, anchor) = placement else { return nil }
        let proposed = NSSize(width: panelRoute.width,
                              height: MenuBarPanelPlacement.availableHeight(in: screen.visibleFrame, anchor: anchor))
        let measured = host.sizeThatFits(in: proposed)
        return MenuBarPanelPlacement.frame(
            size: CGSize(width: proposed.width, height: ceil(measured.height)),
            visibleFrame: screen.visibleFrame, anchor: anchor
        )
    }

    private func updatePanelFrame() {
        guard !isLayingOut, let panel, !panel.isTransitioningRoute else { return }
        isLayingOut = true
        defer { isLayingOut = false }
        if let frame = fittedPanelFrame(), panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    private func installDismissalObservers() {
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel,
                      !panel.frame.contains(NSEvent.mouseLocation) else { return }
                self.dismissPanel()
            }
        }
        lostFocusObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: NSApp, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismissPanel() }
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let source = notification.object as? UsageGlassPanel, source === panel else { return }
        releasePanel()
    }

    var canAnimateQuit: Bool {
        GlassPanelMotion.shouldAnimate(
            requested: panel?.isVisible == true || closingPanel?.isVisible == true,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
    }

    func animateQuit(completion: @escaping @MainActor @Sendable () -> Void) {
        isQuitting = true
        dismissPanel(completion: completion)
    }

    private func dismissPanel(
        animated: Bool = true, completion: (@MainActor @Sendable () -> Void)? = nil
    ) {
        guard let closing = panel else {
            if closingPanel != nil, let completion {
                closingCompletion = completion
            } else {
                completion?()
            }
            return
        }
        finishClosingPanel()
        releasePanel(keepContent: animated)
        closingPanel = closing
        closingCompletion = completion
        if animated {
            closing.animateOut { [weak self, weak closing] in
                guard let self, let closing, self.closingPanel === closing else { return }
                self.finishClosingPanel()
            }
        } else {
            finishClosingPanel()
        }
    }

    private func finishClosingPanel() {
        let closing = closingPanel
        let completion = closingCompletion
        closingPanel = nil
        closingCompletion = nil
        closing?.contentViewController = nil
        closing?.close()
        completion?()
    }

    private func releasePanel(keepContent: Bool = false) {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let lostFocusObserver { NotificationCenter.default.removeObserver(lostFocusObserver) }
        outsideClickMonitor = nil
        lostFocusObserver = nil
        panelHost?.onSizeChange = nil
        panel?.delegate = nil
        panel?.onDismiss = nil
        if !keepContent { panel?.contentViewController = nil }
        panelHost = nil
        panel = nil
        panelRoute = .dashboard
    }

    private func trackMenuBarState() {
        guard isStarted else { return }

        store.setTrackedProviders(preferences.trackedProviderIDs)
        let state = withObservationTracking {
            (
                groups: store.menuBarProviderReadings(
                    for: preferences.menuBarProviderConfigurations,
                    displayMode: preferences.usageDisplayMode
                ),
                trackedProviders: preferences.trackedProviderIDs,
                refreshInterval: preferences.refreshInterval
            )
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.trackMenuBarState()
            }
        }

        store.setTrackedProviders(state.trackedProviders)
        store.setRefreshInterval(state.refreshInterval)
        updateStatusItem(with: state.groups)
    }

    private func updateStatusItem(with groups: [MenuBarProviderReadings]) {
        guard let button = statusItem?.button else { return }

        let collectionPresentation = MenuBarReadingsPresentation(
            groups: groups
        )
        button.toolTip = collectionPresentation.accessibilityLabel
        button.setAccessibilityLabel(collectionPresentation.accessibilityLabel)

        guard !groups.isEmpty else {
            button.attributedTitle = NSAttributedString()
            button.image = statusImage(for: nil)
            button.title = ""
            return
        }

        button.attributedTitle = NSAttributedString()
        button.image = nil
        button.title = ""
        button.image = MenuBarStatusImageRenderer.image(
            for: groups,
            font: button.font ?? NSFont.menuBarFont(ofSize: 0)
        )
    }

    private func statusImage(for provider: ProviderID?) -> NSImage {
        if let provider {
            return ProviderIcon.templateImage(for: provider, size: 15)
        }

        guard let source = NSImage(
            systemSymbolName: "gauge.with.dots.needle.50percent",
            accessibilityDescription: nil
        ), let image = source.copy() as? NSImage else {
            return NSImage(size: NSSize(width: 15, height: 15))
        }
        image.size = NSSize(width: 15, height: 15)
        image.isTemplate = true
        return image
    }
}

private struct DashboardRootView: View {
    let store: UsageStore
    let launchAtLogin: LaunchAtLoginController
    @Bindable var preferences: AppPreferences
    let maxHeight: CGFloat?
    let openSettings: @MainActor () -> Void
    let openTools: @MainActor () -> Void

    var body: some View {
        DashboardView(
            store: store,
            launchAtLogin: launchAtLogin,
            usageDisplayMode: $preferences.usageDisplayMode,
            liquidGlassLevel: preferences.liquidGlassLevel,
            refreshInterval: $preferences.refreshInterval,
            openSettings: openSettings,
            openTools: openTools,
            providerOrder: preferences.providerOrder,
            maxHeight: maxHeight
        )
    }
}

private struct SettingsRootView: View {
    let store: UsageStore
    @Bindable var preferences: AppPreferences
    @Bindable var launchAtLogin: LaunchAtLoginController
    let sharing: UsageSharingController?
    let initialDestination: SettingsDestination
    let showDashboard: @MainActor () -> Void

    var body: some View {
        SettingsView(
            store: store,
            preferences: preferences,
            launchAtLogin: launchAtLogin,
            sharing: sharing,
            initialDestination: initialDestination,
            showDashboard: showDashboard
        )
    }
}
