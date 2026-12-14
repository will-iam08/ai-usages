# AI Usages for Windows

A native Windows notification-area app with Codex, Claude Code, Antigravity, and DeepSeek Harness readings. Windows 11 x64 and .NET Framework 4.8 or later. The floating window is genuinely translucent; it does not capture, blur, or refract the desktop. Windows high-contrast and disabled transparency use opaque surfaces.

## Install on Windows

1. Download **AI-Usages-Windows-x64.zip** from the [Windows release](https://github.com/will-iam08/ai-usages/releases/tag/v0.1.0-windows.9). To verify the ZIP, compare its SHA-256 hash with the checksum file on the same release. In PowerShell: `Get-FileHash -Algorithm SHA256 .\AI-Usages-Windows-x64.zip`
2. Right-click the ZIP, choose **Extract All**, and keep the extracted folder somewhere permanent. For a per-user install, you can use **%LOCALAPPDATA%\Programs\AI Usages Windows**. Keep **AI Usages.exe** and **ClaudeQuotaBridge.exe** together. Do not run the app from inside the ZIP.
3. Open **AI Usages.exe**. To find it again quickly, create a shortcut to the executable. Press **Win+R**, enter **shell:programs**, then place the shortcut in that folder. Search **AI Usages** in Start.
4. Minimizing keeps the dashboard in the taskbar. Closing moves it to the notification area by the clock. To reopen it, use the desktop or Start menu shortcut, run AI Usages.exe again, or click the tray icon. Right-click it and select **Quit** to exit. No admin rights or automatic startup are required.

The Windows preview is unsigned, so SmartScreen may warn. Download only from the project’s GitHub release and verify the checksum if unsure. Do not turn off Windows security settings.

## Connect usage sources

| Source | Setup | What to expect |
| --- | --- | --- |
| **Codex** | Install the Windows Codex CLI and sign in with ChatGPT. Click **Refresh**. | Plan quota and reset times, if reported by the account. AI Usages reads from the local CLI app-server without starting an inference request. |
| **Devin** | Install Devin Desktop or put the Devin CLI on PATH. Click **Refresh**. | **View usage** opens [Devin's usage page](https://app.devin.ai/settings/usage) in your browser only on click. For session totals, run [**/stats** in Devin CLI](https://docs.devin.ai/cli/reference/commands#session-statistics). AI Usages does not read Devin credentials, conversations or live quotas. |
| **Claude Code** | Click **Connect Claude Code**. Copy the generated entry and merge just the statusLine key into **%USERPROFILE%\.claude\settings.json**. Open Claude Code normally so it can produce a fresh status line. | The bridge stores only percentages, reset times, and the observation time on this PC. Observations expire after a day. After a reset, the app waits for a new reading. |
| **Antigravity** | Detected automatically when the supported signed-in Google CLI is installed (agy 1.5.22+). | Official Gemini and shared third-party quota windows, when available. The query does not start an inference request. |
| **DeepSeek Harness** | Use Harness normally and click **Refresh** after it saves a compatible checkpoint. A custom DSH_HOME is supported. | The latest compatible saved session’s token counts and checkpoint time. This is not a live quota, balance, or streaming counter. No API key is needed. |

| **Hermes Agent** | Detects the supported local Windows installation. Choose **Read counts** to read the newest local session. | Only input, output and cached token counts and the session start time. **Clear** removes the displayed snapshot, not the Hermes session. No background scan, WSL discovery or account quota. |

**Automatic discovery:** The app checks known executable names and Windows installed-app names. Tools such as Cursor, Windsurf, Ollama, LM Studio, Gemini CLI and OpenCode may appear under **Also detected** without a quota reader. It does not scan chat logs or read login tokens.

**Already use a custom Claude status line?** Claude Code uses one statusLine entry. Leave yours in place unless you want to replace it or deliberately combine the two commands. Do not paste the example over the whole settings file. If you move the app folder, copy a fresh entry so it points to the new bridge path.

- [Codex app-server protocol](https://github.com/openai/codex/blob/main/codex-rs/app-server/README.md)
- [Claude Code status-line setup](https://code.claude.com/docs/en/statusline)

**Additional detection-only tools:** Cline, OpenClaw, Qwen Code, Kiro CLI, JetBrains Junie, Qoder, Augment Auggie, LLxprt Code, Freebuff, CodeBuddy, QwenPaw, plus recognized Windows global npm shims for Pi, Kilo, Continue, Amp and Crush. These checks do not launch the apps or read provider quotas.

## Update or remove

To update, quit from the tray, extract the new ZIP, and replace the app files together. Using the same folder keeps your shortcut and Claude bridge path working. To remove it, quit and delete only the extracted app folder and its shortcut. If you configured Claude for AI Usages, remove that statusLine entry or restore your earlier one; leave your other Claude settings untouched.

## Dashboard controls

- **Glass**: choose Clear, Balanced, or Frosted. The choice is saved on this PC. The desktop and other windows are never captured.
- **Pin / Unpin**: temporarily keep the dashboard above other apps until you unpin it or quit.
- **Left / Used**: compare the same Codex, Claude Code and Antigravity percentages. The reset countdown appears next to each valid quota; hover over a quota row to see the exact local reset times. Harness still shows its saved-checkpoint time, not a quota reset.

- **System** opens a live physical-memory graph and shows large process working sets. Sampling stops when hidden or minimized, and the page never kills processes or clears memory.

## Build and test

From the repository root on Windows 11 x64 with .NET Framework 4.8 or later, run:

```powershell
powershell.exe -NoProfile -File .\windows\build.ps1
```

The default build uses synthetic provider data, checks the Windows memory API and tests both dashboards. It writes to `windows\out`. Add `-LiveCodex` or `-LiveHarness` only to check a configured CLI or local checkpoint.

[Windows testing guide](TESTING.md) · Case counts, expected output, optional provider checks and desktop results.
