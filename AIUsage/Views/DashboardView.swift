import AppKit
import SwiftUI

struct DashboardView: View {
    @Bindable var store: UsageStore
    @Bindable var launchAtLogin: LaunchAtLoginController
    @Binding var usageDisplayMode: UsageDisplayMode
    @Binding var glassStyle: GlassStyleOption
    @Binding var refreshInterval: RefreshIntervalOption
    var openSettings: @MainActor () -> Void = {}
    var providerOrder: [ProviderID] = ProviderID.allCases
    var maxHeight: CGFloat?

    var body: some View {
        // The provider cards share a container inside the scroll content, so
        // their glass scrolls and clips with them. The footer has its own.
        DashboardContentView(
            store: store,
            usageDisplayMode: $usageDisplayMode,
            glassStyle: $glassStyle,
            providerOrder: providerOrder
        )
        .safeAreaBar(edge: .bottom, spacing: 0) {
            GlassEffectContainer(spacing: 10) {
                footer
            }
        }
        .frame(width: 392)
        // Size to the provider list and scroll only once it would outgrow
        // the space the screen leaves for the panel.
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            store.setRefreshInterval(refreshInterval)
            store.start()
            launchAtLogin.synchronize()
        }
        .onChange(of: refreshInterval) { _, interval in
            store.setRefreshInterval(interval)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: freshnessSymbol)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(freshnessTint)

                Group {
                    if let updated = store.lastSuccessfulRefreshAt {
                        HStack(spacing: 3) {
                            Text("Updated")
                            Text(updated, style: .relative)
                        }
                    } else if store.lastAttemptAt != nil {
                        Text("Not updated")
                    } else {
                        Text("Waiting to refresh")
                    }
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)

            Spacer()
            HStack(spacing: 0) {
                Button {
                    store.refreshNow()
                } label: {
                    RefreshButtonLabel(isRefreshing: isRefreshing)
                }
                .help(isRefreshing ? "Refreshing usage" : "Refresh now")
                .disabled(isRefreshing)

                Button(action: openSettings) {
                    SettingsButtonLabel()
                }
                .help("Settings")
                .accessibilityLabel("Settings")
                .accessibilityHint("Shows settings in the menu bar panel")
            }
            .buttonStyle(.plain)
            .glassEffect(.regular, in: .capsule)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .padding(.bottom, 7)
    }

    private var freshnessSymbol: String {
        store.lastSuccessfulRefreshAt == nil ? "clock" : "checkmark.circle.fill"
    }

    private var freshnessTint: Color {
        store.lastSuccessfulRefreshAt == nil ? .secondary : UsagePalette.success
    }

    private var isRefreshing: Bool {
        store.states.values.contains(where: \.isRefreshing)
    }
}

struct SettingsButtonLabel: View {
    var body: some View {
        Image(systemName: "gearshape")
            .font(.system(size: RefreshButtonLabel.symbolSize, weight: .medium))
            .frame(width: RefreshButtonLabel.size, height: RefreshButtonLabel.size)
            .contentShape(Circle())
    }
}

struct RefreshButtonLabel: View {
    static let size: CGFloat = 28
    static let symbolSize: CGFloat = 14

    let isRefreshing: Bool

    var body: some View {
        ZStack {
            if isRefreshing {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Image(systemName: "arrow.clockwise")
            }
        }
        .font(.system(size: Self.symbolSize, weight: .medium))
        .frame(width: Self.size, height: Self.size)
        .contentShape(Circle())
        .accessibilityLabel(isRefreshing ? "Refreshing usage" : "Refresh now")
    }
}

struct DashboardContentView: View {
    @Bindable var store: UsageStore
    @Binding var usageDisplayMode: UsageDisplayMode
    @Binding var glassStyle: GlassStyleOption
    var providerOrder: [ProviderID] = ProviderID.allCases

    var body: some View {
        VStack(spacing: 8) {
            header
            providerRows
        }
        .padding([.horizontal, .top], 10)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var providerRows: some View {
        if visibleProviders.count > 2 {
            ScrollView {
                providerRowsContent
            }
            .scrollIndicators(.hidden)
        } else {
            providerRowsContent
        }
    }

    private var providerRowsContent: some View {
        // Ten points between cards is wider than the container's spacing, so
        // neighbouring glass does not merge.
        GlassEffectContainer(spacing: 6) {
            LazyVStack(spacing: 10) {
                ForEach(visibleProviders) { provider in
                    if let state = store.states[provider] {
                        ProviderSectionView(
                            state: state,
                            displayMode: usageDisplayMode,
                            glassStyle: glassStyle
                        )
                    }
                }
            }
        }
    }

    private var visibleProviders: [ProviderID] {
        providerOrder.filter(store.isProviderVisibleInDashboard)
    }

    private var header: some View {
        HStack {
            Text("AI Usage")
                .font(.headline.weight(.semibold))
            Spacer()
            Picker("Numbers", selection: $usageDisplayMode) {
                ForEach(UsageDisplayMode.allCases) { mode in
                    Text(mode.title)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 112)
            .accessibilityLabel("Usage numbers")
            .accessibilityHint("Choose whether percentages show usage left or used")
        }
        .padding(.horizontal, 4)
        .frame(height: 28)
    }
}
