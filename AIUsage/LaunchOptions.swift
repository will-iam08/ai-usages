import AppKit

/// Arguments the app understands at launch, for trying it without clicking:
/// `--show-panel` opens the dashboard once, `--show-settings` opens Settings
/// once instead, \`--show-tools\` opens Tools, and `--appearance light|dark` sets this app's own
/// appearance, never the system's.
struct LaunchOptions: Equatable {
    enum Appearance: String, Equatable {
        case light, dark

        var name: NSAppearance.Name {
            switch self {
            case .light: .aqua
            case .dark: .darkAqua
            }
        }
    }

    var showPanel = false
    var showSettings = false
    var showTools = false
    var appearance: Appearance?

    init() {}

    /// `arguments` is `CommandLine.arguments`: the program name comes first
    /// and is never an option. Anything not understood is ignored.
    init(arguments: [String]) {
        var index = 1
        while index < arguments.count {
            switch arguments[index] {
            case "--show-panel":
                showPanel = true
                index += 1
            case "--show-settings":
                showSettings = true
                index += 1
            case "--show-tools":
                showTools = true
                index += 1
            case "--appearance":
                if index + 1 < arguments.count,
                   let value = Appearance(rawValue: arguments[index + 1]) {
                    appearance = value
                    index += 2
                } else {
                    index += 1
                }
            default:
                index += 1
            }
        }
    }
}
