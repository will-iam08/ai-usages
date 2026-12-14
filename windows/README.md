# AI Usages for Windows

A native Windows notification-area app for Codex, Claude Code, and DeepSeek Harness. This preview supports x64 Windows 11 with .NET Framework 4.8 or later; it was tested on Windows 11 x64. The dashboard follows the Windows app theme, opting for a system-color fallback with Windows Contrast themes. It uses a Liquid Glass-inspired material drawn inside the app and respects the Windows animation setting. It does not apply desktop refraction or use the native Apple material. The macOS Tools panel and additional providers are not included.

## Use the portable build

1. Download **AI-Usages-Windows-x64.zip** from the Windows release and extract all files into a folder you plan to keep.
2. Open **AI Usages.exe**. Closing the dashboard hides it by the clock, possibly behind the notification-area overflow arrow. Right-click its icon to open it or quit. No administrator install or automatic startup is needed.
3. Codex reads quota from the installed Windows Codex CLI via its app-server. Use a ChatGPT sign-in with plan limits. The app does not start a Codex conversation or make an inference call.
4. For Claude Code, click **Connect Claude Code**. Copy and merge the displayed statusLine entry into the user settings. If you already have a custom status line, don't overwrite it unless you want to replace it. Launch Claude Code normally and wait for it to report plan limits during regular use. The bridge saves only the 5-hour/7-day percentages, reset times and observation time. It does not read login tokens or Claude conversation files. Old observations expire after a day; a passed reset is shown as waiting for an update.

5. **DeepSeek Harness** appears automatically when the app finds a supported saved session checkpoint in the Windows Harness home (custom DSH_HOME is supported). It shows the latest usable saved session's token totals and last-prompt context when available, with the checkpoint time. This is neither live streaming usage, account balance, nor a quota. Other provider models used inside Harness may contribute to the session totals. No API key or Harness plugin is required. The app reads only numerical fields from the local checkpoint and never opens chat logs or credential files.

This preview is not Authenticode signed; Windows SmartScreen may warn about the download. The release includes a SHA-256 checksum. Keep the bridge executable alongside the app. No account information is sent to an AI Usages server.

- [Codex app-server protocol](https://github.com/openai/codex/blob/main/codex-rs/app-server/README.md)
- [Claude Code status-line setup](https://code.claude.com/docs/en/statusline)

## Dashboard controls

- **Glass**: choose Clear, Balanced, or Frosted. The choice is saved on this PC. The desktop and other windows are never captured.
- **Pin / Unpin**: temporarily keep the dashboard above other apps until you unpin it or quit.
- **Left / Used**: compare the same Codex and Claude Code percentages. The reset countdown appears next to each valid quota; hover over the card text to see the exact local reset times. Harness still shows its saved-checkpoint time, not a quota reset.

## Build and test

From this directory, run `.\build.ps1` in PowerShell on an x64 Windows computer with .NET Framework 4.8 or later. Outputs are placed under `out`. Pass `-LiveCodex` to also validate quota using the locally installed and signed-in CLI. Pass -LiveHarness to additionally check the local numeric Harness snapshot. The default build uses synthetic data only.
