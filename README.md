<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/app-icon-dark.png">
    <img src="docs/images/app-icon-light.png" width="112" alt="AI Usages app icon: three usage bars">
  </picture>
</p>

<h1 align="center">AI Usages</h1>

<p align="center">
  <b>Check your AI coding limits without leaving your editor.</b><br>
  On Mac, see what’s left across 11 tools from the menu bar.<br>
  On Windows, check Codex, Claude Code, and DeepSeek Harness from the system tray.
</p>

<p align="center">
  <a href="https://github.com/will-iam08/ai-usages/releases/latest/download/AI-Usages-macOS-arm64.zip"><img src="docs/images/download-button.png" width="259" alt="Download for Mac (Apple silicon, macOS 26 or later, ZIP)"></a>
  <a href="https://github.com/will-iam08/ai-usages/releases/download/v0.1.0-windows.9/AI-Usages-Windows-x64.zip"><img src="docs/images/download-windows.svg" width="259" alt="Download for Windows 11 x64 (Preview 9, ZIP)"></a><br>
  <sub><a href="#install-on-mac">macOS 26+ · Apple silicon</a> &nbsp; / &nbsp; <a href="#windows-preview">Windows 11 x64 · Preview 9</a> &nbsp; / &nbsp; <a href="https://github.com/will-iam08/ai-usages/releases">Release notes</a></sub>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/hero-dark.webp">
    <img src="docs/images/hero-light.webp" width="880" alt="AI Usages open below its menu bar item. Claude Code has 62% of its session and 36% of its weekly limit left, with extra usage and two banked resets. Codex has 88% and 74% left with three banked resets.">
  </picture>
</p>

Coding agents stop mid-task when a limit runs out. On Mac, AI Usages keeps the numbers
one glance away: what's left of every session and weekly limit, when each one
resets, and how many banked resets you can still spend. It reuses the logins
your tools already have, so there is nothing to set up.

- **Nothing to set up.** No account, API key, or password. If you're signed in
  to a tool, AI Usages can read its limits.
- **Private.** It talks only to each provider's own usage endpoint. No
  analytics, no servers of ours, no usage history.
- **Light.** Measured under 1% CPU between refreshes. The panel is released as
  soon as it closes.
- **Native.** SwiftUI and Liquid Glass in light and dark. There is no updater;
  download the new version when you want to update.

## Install on Mac

1. [Download the ZIP](https://github.com/will-iam08/ai-usages/releases/latest/download/AI-Usages-macOS-arm64.zip) and unzip it.
2. Quit any running copy of AI Usages, then drag the extracted app to **Applications** and open it. Use your existing install location if you're replacing an older copy.

This preview is ad hoc signed, not notarized. macOS may block it on first launch.
See [Apple’s instructions for safely opening downloaded apps](https://support.apple.com/en-us/102445), or build from source below.

Intel Macs are not supported.

## Windows preview

[Download the portable ZIP](https://github.com/will-iam08/ai-usages/releases/download/v0.1.0-windows.9/AI-Usages-Windows-x64.zip) for Windows 11 x64 with .NET Framework 4.8 or later. Extract the whole folder, then open **AI Usages.exe**. No installer or administrator access required.

The floating Windows dashboard has a genuinely translucent background. It discovers supported tools on the PC and shows quota meters and reset times when available. The System page graphs physical RAM use without changing Windows settings or closing programs.

<p align="center">
  <img src="docs/images/windows-preview.png" width="404" alt="Translucent Windows dashboard showing Codex, Claude Code and Antigravity quotas plus DeepSeek Harness tokens over a synthetic pattern."><br>
  <sub>Windows 11 · Preview 8 · Synthetic demo data · <a href="docs/images/windows-preview-light.png">Light appearance</a> &nbsp; / &nbsp; <a href="docs/images/windows-system.png">System memory</a></sub>
</p>

**Try it from the tray.** Close the dashboard, then click its icon by the clock to bring it back. Switch from **Left** to **Used**. In the example above, Codex changes from **65% left** to **35% used**. The reset time and the **12,840** saved Harness tokens stay the same.

| Tool | What to look for |
| --- | --- |
| **Codex** | Sign in to the Codex CLI with ChatGPT, then click **Refresh** to check session and weekly limits. |
| **Claude Code** | Choose **Connect Claude Code** for the optional status line setup. Once Claude reports usage, the dashboard shows five-hour and weekly limits. |
| **DeepSeek Harness** | See input, output, and cache tokens from the latest saved session, plus the last prompt’s context when available. These counts aren’t a quota or a balance. |

**More local agents.** Hermes Agent offers opt-in local session counts. Devin links to its official usage page. Other detected agents are explicitly labeled as detection-only. [Supported tools](windows/README.md#connect-usage-sources)

**How I tested it.** Windows Preview 6 passed **73,728 synthetic cases**. I also checked the installed app: after closing or minimizing the window, the desktop shortcut brought back the same process. [See the results and rerun the tests](windows/TESTING.md).

[Glass design notes and references](windows/GLASS.md)

The Windows preview is unsigned. SmartScreen may show a warning. [Install and connect providers](windows/README.md#install-on-windows) · [Release notes and SHA-256 checksum](https://github.com/will-iam08/ai-usages/releases/tag/v0.1.0-windows.9)

## Fork notes

This is a fork of [burakgon/ai-usage-menubar](https://github.com/burakgon/ai-usage-menubar) v0.6.1 (MIT), changed to build and run on Apple Silicon Macs with nothing but the Command Line Tools.

### Build and install

```bash
scripts/build_app.sh
```

Builds with SwiftPM, packs `AI Usages.app` (menu bar only, signed ad hoc, not notarized), checks it, and installs it to `~/Applications`. It never quits a running copy: quit AI Usages first. Pass `--package-only` to build the app without installing it.

### What changed from upstream

- One native Liquid Glass panel, with quiet provider groups and orange or red limit warnings. Use Settings → Liquid Glass to choose one of seven stops from Crystal to Deep Frost. macOS Reduce Transparency keeps the panel opaque and disables the slider.
- Shows the tools it finds on this Mac (an app or command-line tool); track or hide others in Settings.
- Read-only: no token refresh, no writes to any agent's credential store. An expired login shows "Open <tool> to refresh."
- Refreshes every 5 minutes, and not at all in Low Power Mode, under thermal pressure, or while the display sleeps.
- The menu bar label never exceeds 160 pt: it drops labels, then extra metrics, then providers.
- Removed: the Sparkle updater, the login-item auto-enable, and the signed-release tooling.
- Keychain reads wait up to 120 s so you can approve the first-run prompt, and each provider's card updates as soon as it arrives.
- Tests moved to Swift Testing in `Tests/AIUsageTests/`. Upstream's XCTest suites remain in `AIUsageTests/` and do not run on Command Line Tools; two of them (the store and the menu-bar label) are ported.
- Every provider talks to a fixed host that `SourceHygieneTests` checks, except Devin, which sends its key to the server named in its own `credentials.toml`.

On a Mac with a notch, macOS hides any menu bar item that does not fit. If AI Usages is missing from the bar, make room (hold Command and drag another icon out) or run `open "$HOME/Applications/AI Usages.app" --args --show-panel`.

### Tools
The dashboard’s wrench button or Settings → Tools compares fresh session, daily, and weekly readings you already track. Build cleanup preview accepts a project folder and reports only recognized build products or caches. It does not read chats or source files, remove files, or estimate how many tokens a provider will accept.

### Launch arguments

| Argument | Effect |
| --- | --- |
| `--show-panel` | Opens the dashboard once at launch. |
| `--show-settings` | Opens Settings once at launch. |
| `--show-tools` | Opens Tools once at launch. |
| `--appearance light\|dark` | Sets this app's own appearance. Nothing system-wide changes. |

```bash
open "$HOME/Applications/AI Usages.app" --args --show-panel --appearance dark
```

## Supported tools

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/providers-dark.webp">
    <img src="docs/images/providers-light.webp" width="880" alt="Usage cards for all nine supported tools: Claude Code, Codex, Cursor, Antigravity, GitHub Copilot, Devin, Grok, Kiro, and Z.ai, each with its limits, plan, and reset times.">
  </picture>
</p>

| Tool | What you see | Where the login comes from |
| --- | --- | --- |
| **Claude Code** | Session, weekly, Sonnet, and Fable limits, extra usage in your billing currency, banked resets | Claude Code's saved login |
| **Codex** | Session, weekly, and Spark limits, credits, banked resets | Codex's ChatGPT login |
| **Cursor** | Total, Auto, and API usage, on-demand spend | The Cursor CLI's login (`agent login`), or the editor's before Cursor 3.27 |
| **Antigravity** | Gemini session and weekly limits, Argon, Claude pool | Antigravity's Google login, or the running app or `agy` |
| **GitHub Copilot** | Credits, chat, and completions | Copilot's editor sign-in or the GitHub CLI |
| **Devin** | Daily and weekly quota | Devin's login |
| **Grok** | Weekly quota | Grok CLI's login |
| **Kiro** | Credits, free-trial credits, and overage spend | Kiro's or `kiro-cli`'s sign-in, or `KIRO_API_KEY` |
| **Z.ai** | GLM Coding Plan session, weekly, and web search limits | The key Claude Code or OpenCode uses, or `ZAI_API_KEY` |
| **Command Code** | Five-hour and weekly limits | Command Code's login (`cmd login`), or `COMMAND_CODE_API_KEY` |
| **Token Harbor** | Weekly allowance of your Pass or the free models | `tokenharbor connect`, Claude Code pointed at Token Harbor, or `TOKENHARBOR_API_KEY` |

Only tools installed on your Mac get a card. A tool that's signed out stays
visible and tells you what to do.

## Choose what the menu bar shows

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/menubar-dark.webp">
    <img src="docs/images/menubar-light.webp" width="880" alt="Four menu bar setups: one Claude Code limit, Claude Code's session and weekly limits with tiny labels, four tools side by side, and Codex's weekly limit with three banked resets.">
  </picture>
</p>

Show any tool and any limit it reports. A single limit shows just its number,
several get tiny labels, and `↻3` counts the resets you have banked. Switch
between what's left and what's used right in the panel.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-dark.webp">
    <img src="docs/images/settings-light.webp" width="880" alt="AI Usages settings in the menu bar panel: a switch to track each tool, a switch to show it in the menu bar, and checkboxes for its limits, followed by number, refresh, and startup options.">
  </picture>
</p>

Track every tool you use and choose exactly what reaches the menu bar. Usage
refreshes every 1, 5, 15, 30, or 60 minutes, and the refresh button works any
time.

<details>
<summary><b>How the menu bar decides what to show</b></summary>

- **Weekly** is selected for Claude Code and Codex at first, and **Left** is
  the default number mode.
- When a selected limit is missing, such as Claude's session window on
  accounts that have none, the tool's default limit is shown instead.
- The panel lists when each banked reset expires and turns the next one orange
  in its final 24 hours.
- When a session is on pace to run out before it resets, its card shows when
  that will be, and an hourglass marks it in the panel and the menu bar. The
  pace is the average since the session started, worked out from the current
  reading, so nothing is stored between refreshes. Weekly and monthly limits
  get no estimate, because their pace depends on when you work.
- Percentages are shown exactly as the provider reports them. Only the bars are
  clamped to `0...100`, and a remaining percentage never goes below zero.

</details>

## Share with other apps

<p align="center">
  <img src="integrations/herdr/preview.png" width="880" alt="AI Usages's limits in Herdr: a Usage section in the sidebar lists Claude, Codex and Antigravity, each with its plan and a line per limit showing a small bar, when it resets and the percent left. Beside it, a dialog shows every limit with larger percentages and reset times.">
</p>

Turn on **Share with other apps** in Settings and AI Usages saves the limits
it shows to a private file on your Mac. Shell prompts, status bars, widgets
and terminals can read it without ever touching your sign-ins. The
[AI Usage Plasma widget](https://github.com/burakgon/ai-usage-kde-widget)
writes the same file on Linux. The [Herdr](https://herdr.dev) mod in
[integrations/herdr](integrations/herdr) puts the limits of whichever
computer the selected space runs on in its sidebar.

The file and its format are documented in [docs/sharing.md](docs/sharing.md).

## Privacy

- AI Usages reads the credentials your tools already saved on this Mac. It never
  asks for a key, a password, or an account.
- Requests go only to each provider's own usage endpoint. There is no AI Usages
  server, analytics, or telemetry.
- Tokens are never printed, logged, or sent anywhere else.
- It's read-only. Resets are shown but never redeemed, and nothing in your
  accounts changes.
- Usage lives in memory and isn't kept across launches. When a refresh fails,
  the last values stay visible and are marked stale.
- **Share with other apps** is off until you turn it on. Then the latest
  reading is also saved to a file only your user can read, without any token,
  and removed when you turn sharing off or quit AI Usages.

The exact provider contracts are documented in
[docs/provider-contracts.md](docs/provider-contracts.md).

## Install

Download [AI Usages for Mac](#install-on-mac) or the [Windows preview](#windows-preview).
To build the Mac app yourself, run `scripts/build_app.sh` (see [Fork notes](#fork-notes)). It needs macOS 26 on Apple silicon and the Xcode
Command Line Tools. The app is signed ad hoc, lives in the menu bar (no Dock
icon), and never updates itself.

## FAQ

<details>
<summary><b>Which plans work?</b></summary>

Whatever plan you're on. AI Usages shows the limits each provider reports for
your account and names the plan when the provider does.

</details>

<details>
<summary><b>Codex shows no usage.</b></summary>

Sign in to Codex with ChatGPT. API-key-only authentication can't read ChatGPT
subscription usage.

</details>

<details>
<summary><b>Why isn't <code>CLAUDE_CODE_OAUTH_TOKEN</code> used?</b></summary>

Setup tokens don't include the profile scope Claude's usage endpoint requires.
Sign in to Claude Code normally and AI Usages picks up that login.

</details>

<details>
<summary><b>Cursor says its editor login is encrypted.</b></summary>

Cursor 3.27 and later encrypt the editor's saved login with a key only Cursor
can read, and AI Usages doesn't open another app's private storage. It reads the
Cursor CLI's login instead: install the
[Cursor CLI](https://cursor.com/docs/cli/installation) and run `agent login`
once.

</details>

<details>
<summary><b>Antigravity shows no quota.</b></summary>

Google doesn't share the quota of some accounts. Open Antigravity or run `agy`,
and AI Usages reads the quota from it instead.

</details>

<details>
<summary><b>Can I redeem a reset from AI Usages?</b></summary>

No. Resets are shown read-only. Redeem them in the provider's own app.

</details>

## Build from source

```bash
scripts/test.sh          # Swift Testing suites, runs on Command Line Tools
scripts/build_app.sh     # release build, bundle, checks, install to ~/Applications
```

The app is SwiftUI and AppKit, with a small provider layer and an in-memory
store. It has no third-party dependencies.

- `scripts/render_app_icon.swift` draws the app icon.
- `Package.swift` is the build; the upstream Xcode project was removed.

## Contributing

Bug reports, provider fixes, and pull requests are welcome. Please read
[CONTRIBUTING.md](CONTRIBUTING.md) first, and report security issues privately
as described in [SECURITY.md](SECURITY.md).

## Credits

Provider contracts and parts of the system-boundary implementation were adapted
from [OpenUsage](https://github.com/robinebers/openusage), using stable tag
`v0.7.6`, local language-server discovery from tag `v0.7.16`, provider
updates through commit `fdf7a234b76b6a71522880cc9ab5b38044471698`, and the
Antigravity quota host order and client identity from commits `ee98159` and
`e1ffa57`. See [NOTICE](NOTICE) for attribution. Provider names and marks
belong to their owners and don't imply endorsement.

## License

AI Usages is available under the [MIT License](LICENSE). Changes in this fork use the same license.

---
