import AppKit
import SwiftUI

struct UsageToolsView: View {
    @Bindable var store: UsageStore
    @Bindable var preferences: AppPreferences
    @GlassAccessibility private var reduceTransparency
    @State private var projectFolder: URL?
    @State private var previews: [BuildArtifactPreview] = []
    @State private var scanning = false
    @State private var notice: String?
    @State private var scan: Task<[BuildArtifactPreview], Never>?
    @State private var request: Task<Void, Never>?
    @State private var requestID = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Tools").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text("Plan around your limits and inspect generated build files.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            headroom
            Divider()
            cleanup
        }
        .onDisappear {
            scan?.cancel()
            request?.cancel()
        }
    }

    private var headroom: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let age = min(900, Double(preferences.refreshInterval.duration.components.seconds) * 2)
            let readings = LocalQuotaHeadroom.readings(from: Array(store.states.values),
                                                      tracked: preferences.trackedProviderIDs,
                                                      now: context.date, maxAge: age)
            VStack(alignment: .leading, spacing: 8) {
                Label("Quota headroom", systemImage: "gauge.with.dots.needle.50percent")
                    .font(.headline).accessibilityAddTraits(.isHeader)
                if readings.isEmpty {
                    Text("No fresh session, daily or weekly limits to compare.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(readings) { reading in
                        HStack(spacing: 7) {
                            ProviderIcon(provider: reading.provider, size: 14)
                            Text(reading.provider.displayName).font(.callout)
                            Spacer(minLength: 3)
                            Text(reading.kind.title).font(.caption).foregroundStyle(.secondary)
                            Text(reading.remaining / 100, format: .percent.precision(.fractionLength(0)))
                                .font(.callout.monospacedDigit().weight(.semibold))
                                .foregroundStyle(reading.remaining <= 15 ? UsagePalette.warning : Color.primary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Text("Shows the tightest fresh limit per tool. A higher percentage does not mean more tokens or a better model.")
                        .font(.caption2).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var cleanup: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Build cleanup preview", systemImage: "sparkle.magnifyingglass")
                .font(.headline).accessibilityAddTraits(.isHeader)
            Text("Choose one project. This checks known generated folders, not source files or chats. Nothing is deleted.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button { chooseProject() } label: { Label("Choose Project…", systemImage: "folder") }
                    .glassButtonStyle(solid: reduceTransparency)
                if scanning {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("Checking build folders")
                }
                if let projectFolder {
                    Text(projectFolder.lastPathComponent)
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            if let notice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(previews) { item in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.callout)
                        if item.isPartial && item.allocatedBytes == 0 {
                            Text("Size not available").font(.caption2).foregroundStyle(.secondary)
                        } else {
                            let bytes = ByteCountFormatter.string(fromByteCount: item.allocatedBytes, countStyle: .file)
                            Text(item.isPartial ? "\(bytes) measured (partial)" : "\(bytes) measured")
                                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Show in Finder") {
                        guard let projectFolder, BuildCleanupPreview.revealable(item, inside: projectFolder) else {
                            notice = "This folder moved or changed. Choose the project again."
                            return
                        }
                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                    }
                    .buttonStyle(TactileButtonStyle(presentation: .link))
                    .help("Reveal the folder without removing it.")
                }
            }
        }
    }

    private func chooseProject() {
        let picker = NSOpenPanel()
        picker.title = "Choose a project folder"
        picker.prompt = "Preview"
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = false
        picker.canCreateDirectories = false
        picker.resolvesAliases = false
        guard let parent = NSApp.keyWindow else {
            notice = "Reopen AI Usages, then choose a project."
            return
        }
        picker.beginSheetModal(for: parent) { result in
            guard result == .OK, let folder = picker.url else { return }
            preview(project: folder)
        }
    }

    private func preview(project: URL) {
        scan?.cancel()
        request?.cancel()
        let token = UUID()
        requestID = token
        projectFolder = project
        previews = []
        notice = nil
        scanning = true
        let worker = Task.detached(priority: .utility) { BuildCleanupPreview.scan(folder: project) }
        scan = worker
        request = Task { @MainActor in
            let result = await worker.value
            guard !Task.isCancelled, requestID == token else { return }
            scanning = false
            previews = result
            notice = result.isEmpty ? "No supported build folders found in this project." :
                "Folder sizes are estimates, not guaranteed space savings."
        }
    }
}
