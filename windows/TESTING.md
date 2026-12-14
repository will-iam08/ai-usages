# How I tested AI Usages on Windows

[Windows setup](README.md#install-on-windows) · [Preview 6 source](https://github.com/will-iam08/ai-usages/tree/da850d2a9abedefec471083edf8f257b351416ed/windows) · [Release and checksum](https://github.com/will-iam08/ai-usages/releases/tag/v0.1.0-windows.6)

If a tool reports **35% used**, switching to **Left** should show **65%**. If it reports **100 tokens**, switching modes should still show **100 tokens**. I used those examples to check the dashboard, then tested what happens when a tool sends incomplete data or the user reopens the app mid-animation.

I used AI assistants to help write tests and suggest edge cases. The automated tests compare actual results with expected values in code. For example, if Antigravity sends a valid percentage without a reset time, the [parser test](AntigravityProbe.cs) checks that the app keeps the percentage. The dashboard can then show it without inventing a countdown.

## Run the checks

Use the **source checkout**, not the portable app ZIP. From the repository root on Windows 11 x64 with .NET Framework 4.8 or later, open PowerShell and run:

```powershell
powershell.exe -NoProfile -File .\windows\build.ps1
```

The [build script](build.ps1) compiles the app and test programs into `windows\out`. No provider sign-in is needed. The default run uses synthetic provider readings and a temporary Claude cache. It also checks that Windows can report physical RAM and runs both interfaces, so use a Windows desktop session.

On Preview 6, look for these lines among the results:

```text
PASS total 65536 synthetic cases, seed 621133.
PASS total 8192 synthetic cases, seed 621133.
PASS: floating translucent dashboard and classic Windows regressions.
```

## What the 73,728 cases cover

The [bulk test](BulkRegressionProbe.cs) counts one input per case, even when it checks several outputs. It uses the same seed each time. These are generated inputs, not individual users or app launches.

| Input | Cases | What must hold |
| --- | ---: | --- |
| Installed app names | 32,768 | Check all subsets of 15 names in the expected order, varying aliases and letter case. |
| Antigravity | 8,192 | Convert remaining fractions to percentages, handle missing resets and reject invalid windows. |
| Codex and Claude Code | 8,192 | Check 4,096 cases per tool, including session and weekly limits, out-of-range values and invalid timestamps. |
| Reset countdowns | 4,096 | Switch units at minute, hour and day boundaries. |
| DeepSeek Harness | 4,096 | Add input, output and cache counts without treating them as a plan limit. |
| Physical memory | 4,096 | Check units and percentages, including zero available RAM and fully available RAM. |
| Classic window geometry | 4,096 | Keep rounded paths within bounds, including oversized corner radii. |
| Command names and lookalikes | 4,096 | Ignore unrelated helper apps and count both Harness aliases as one tool. |
| Damaged Harness files | 4,096 | Reject truncated data, invalid counts and unsupported versions. |

The first seven rows make up the baseline. The last two deliberately vary the inputs. After building, rerun the baseline and the input variations separately:

```powershell
.\windows\out\BulkRegressionProbe.exe
.\windows\out\BulkRegressionProbe.exe --mutations
```

For a failure, record the suite, index and seed printed by the test, plus the commit from `git rev-parse HEAD`. Rerun the same group on that commit. Don't attach account files or raw provider responses.

### Other checks in the build

- [Provider and cache checks](Probe.cs) write a temporary file twice, verify that unrelated private fields stay out, and reject stale, future-dated and malformed entries.
- [Floating dashboard](FloatingDashboard.cs) builds light and dark views, switches **Left / Used**, feeds 51 samples into the 45-point RAM graph, and returns from **System** to the provider list.
- [Classic dashboard](Tray.cs) checks pinning, glass levels, quota labels and clipping at the minimum window size.

## Separate checks for Windows Preview 6

These checks ran during release testing. The default build does **not** replay them, and they are separate from the case count above.

| Check | Observed result |
| --- | --- |
| Rendering | 360 automated interactions and 60 image renders exercised the Windows Presentation Foundation (WPF) dashboard with synthetic data. With transparency enabled, a Balanced panel pixel measured 186/255 opacity and the outside corner was transparent. |
| Motion | Five interrupted closes left the reopened panel visible. Twenty directional transitions completed. A normal close hid the panel once. These checks did not measure frame rate. |
| Desktop shortcut | On Windows 11 at 150% scaling, the shortcut restored the same process three times: after closing, minimizing and closing again. |
| Download | The public ZIP's SHA-256 matched the packaged archive. The extracted app passed its startup checks. |

To try the shortcut check yourself, open **AI Usages.exe** and note its process ID in **Task Manager → Details**. Click **X**, open the shortcut, then repeat with **Minimize**. The window should return with the same process ID. **Quit** in the tray menu should end it.

### Provider checks on a configured PC

The Codex CLI returned plan limits, Antigravity CLI 1.5.22 returned four quota windows, and Harness supplied a saved local token count. The Claude Code status line was tested with synthetic input. A live Claude quota was **not** verified in this release check.

To check an existing setup, run only the command for the [source you configured](README.md#connect-usage-sources) after building. The first two query signed-in CLIs. The third reads a local checkpoint.

```powershell
.\windows\out\Probe.exe --live-codex
.\windows\out\AntigravityProbe.exe --live
.\windows\out\Probe.exe --live-harness
```

For Claude Code, wait for a normal session to report usage, then click **Refresh**. Detection alone doesn't mean a quota was available.

## Preview 7 icon checks

The default build now also decodes all 16 icon sizes (16–256 pixels) and checks that both dashboards load their embedded window and tray icons. The release was checked separately with native Windows icon extraction: all 16 sizes kept transparent corners and the three mint bars, and both window types and the notification-area icon loaded the same artwork. The full 73,728-case regression and both startup checks passed again.

## Preview 8 glass and motion checks

On the release build, all 73,728 numeric cases and both startup smoke tests passed again. In addition:

- 2,472 independent synthetic assertions covered both themes, window sizes down to 370 × 360 at 150% Windows scaling, keyboard order and hit targets, stable buttons during System navigation, quota states, and window restore. These were not 2,472 user sessions.
- A separate WPF pixel probe checked 96 combinations of panel size, theme, raster scale, glass level, and accessibility flags. The material was translucent in the 24 standard cases and opaque in the 72 cases with high contrast or transparency disabled. These flags were injected rather than changing Windows settings.
- The WPF dispatcher probe checks interrupted closes, rapid direction changes, meter reversal, button feedback, and the reduced-motion path. It does not measure display frame rate.

After a source build, run the focused dispatcher probe from the repository root:

    powershell.exe -NoProfile -File .\windows\test-motion.ps1

See [design references and limitations](GLASS.md) for the Apple and Windows comparisons.

## Preview 9 agent discovery

All 73,728 existing deterministic cases and both dashboard startup checks passed on the combined build. The Windows build also now checks 16 additional agent signatures (including split-root npm decoys), Hermes local read-only and WAL fixtures, and Devin's link behavior with a fake browser. The separate WPF motion probe still passes. Independent validation passed 2,904 synthetic assertions, including 432 for agent signatures and cards in both themes. No live Hermes or Devin account was used for these tests.
