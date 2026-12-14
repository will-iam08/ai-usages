using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Timer = System.Windows.Forms.Timer;

namespace AIUsages.Windows {
    internal static class Program {
        [STAThread]
        private static void Main(string[] args) {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            if (Array.IndexOf(args, "--smoke-test") >= 0) {
                using (var form = new Dashboard(true)) {
                    form.Show(); Application.DoEvents(); form.VerifySmoke();
                }
                return;
            }
            using (var single = new Mutex(false, "Local\\AIUsages.Windows.Tray")) {
                bool owns;
                try { owns = single.WaitOne(0); } catch (AbandonedMutexException) { owns = true; }
                if (!owns) {
                    MessageBox.Show("AI Usages is already open in the notification area by the clock.", "AI Usages");
                    return;
                }
                try { using (var form = new Dashboard(false)) Application.Run(form); }
                finally { single.ReleaseMutex(); }
            }
        }
    }
    internal sealed class Dashboard : Form {
        private readonly bool smoke;
        private readonly NotifyIcon tray;
        private readonly ContextMenuStrip trayMenu;
        private readonly Timer timer;
        private readonly Button refresh, left, used;
        private readonly Label codex, claude, harness;
        private HarnessUsage harnessUsage;
        private bool harnessBusy;
        private bool quitting, busy, showingUsed;
        private DateTime lastAttempt;
        private List<Quota> codexLimits = new List<Quota>(), claudeLimits = new List<Quota>();
        private string codexMessage = "Checking the installed Codex CLI...";
        private static Color Canvas { get { return SystemInformation.HighContrast ? SystemColors.Window : Color.FromArgb(21, 26, 35); } }
        private static Color Surface { get { return SystemInformation.HighContrast ? SystemColors.Window : Color.FromArgb(34, 42, 55); } }
        private static Color Ink { get { return SystemInformation.HighContrast ? SystemColors.WindowText : Color.FromArgb(247, 249, 252); } }
        private static Color Muted { get { return SystemInformation.HighContrast ? SystemColors.WindowText : Color.FromArgb(177, 194, 214); } }
        private static Color Accent { get { return SystemInformation.HighContrast ? SystemColors.Highlight : Color.FromArgb(42, 69, 110); } }

        public Dashboard(bool test) {
            smoke = test;
            Text = "AI Usages";
            Icon = SystemIcons.Application;
            AutoScaleMode = AutoScaleMode.Dpi;
            Size = new Size(510, 665);
            MinimumSize = new Size(455, 610);
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Canvas; ForeColor = Ink; Font = new Font("Segoe UI", 10);
            KeyPreview = true;
            KeyDown += delegate(object sender, KeyEventArgs e) { if (e.KeyCode == Keys.Escape && !smoke) Hide(); };

            var layout = new TableLayoutPanel { ColumnCount = 1, RowCount = 6, Dock = DockStyle.Fill, Padding = new Padding(18) };
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 65));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 30));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 30));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 40));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 50));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 22));

            var header = new TableLayoutPanel { ColumnCount = 3, RowCount = 1, Dock = DockStyle.Fill, Margin = Padding.Empty };
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 68));
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 68));
            var title = new Label { Text = "AI Usages", Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft,
                Font = new Font("Segoe UI", 21, FontStyle.Bold), AutoEllipsis = true };
            left = ButtonFor("Left"); used = ButtonFor("Used");
            left.Click += delegate { ShowMode(false); }; used.Click += delegate { ShowMode(true); };
            header.Controls.Add(title, 0, 0); header.Controls.Add(left, 1, 0); header.Controls.Add(used, 2, 0);
            layout.Controls.Add(header, 0, 0);

            codex = AddCard(layout, "Codex", 1); claude = AddCard(layout, "Claude Code", 2);
            harness = AddCard(layout, "DeepSeek Harness", 3);
            var actions = new FlowLayoutPanel { Dock = DockStyle.Fill, Margin = Padding.Empty, WrapContents = false, Padding = new Padding(0, 7, 0, 0) };
            refresh = ButtonFor("Refresh"); refresh.Width = 100;
            refresh.Click += async delegate { await RefreshQuotas(); };
            var setup = ButtonFor("Connect Claude Code"); setup.Width = 166;
            setup.Click += delegate { ClaudeHelp(); };
            actions.Controls.Add(refresh); actions.Controls.Add(setup); layout.Controls.Add(actions, 0, 4);
            layout.Controls.Add(new Label { Dock = DockStyle.Fill, AutoEllipsis = true, ForeColor = Muted,
                Text = "Windows preview  |  No usage data sent by this app" }, 0, 5);
            Controls.Add(layout);

            trayMenu = new ContextMenuStrip();
            trayMenu.Items.Add("Open AI Usages", null, delegate { Reveal(); });
            trayMenu.Items.Add("Quit", null, delegate { quitting = true; Close(); });
            tray = new NotifyIcon { Icon = Icon, Text = "AI Usages", ContextMenuStrip = trayMenu, Visible = !test };
            tray.MouseClick += delegate(object sender, MouseEventArgs e) { if (e.Button == MouseButtons.Left) Reveal(); };
            timer = new Timer { Interval = 15000 };
            timer.Tick += async delegate {
                if (!Visible) return;
                claudeLimits = Data.ReadClaude(Data.ClaudePath); PaintData();
                if (DateTime.UtcNow - lastAttempt >= TimeSpan.FromMinutes(5)) await RefreshQuotas();
                else await RefreshHarness();
            };
            Shown += async delegate { if (!smoke) { timer.Start(); await RefreshQuotas(); } };
            Resize += delegate { if (WindowState == FormWindowState.Minimized && !smoke) Hide(); };
            FormClosing += delegate(object sender, FormClosingEventArgs e) {
                if (!smoke && !quitting && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); }
            };
            ShowMode(false);
        }

        private static Label AddCard(TableLayoutPanel into, string title, int row) {
            var card = new Panel { Dock = DockStyle.Fill, Padding = new Padding(14, 8, 14, 10),
                Margin = new Padding(0, 0, 0, 10), BackColor = Surface };
            var name = new Label { Text = title, Font = new Font("Segoe UI", 14, FontStyle.Bold),
                Dock = DockStyle.Top, Height = 35, ForeColor = Ink };
            var state = new Label { Dock = DockStyle.Fill, ForeColor = Muted, AutoEllipsis = true, AccessibleName = title + " quota" };
            card.Controls.Add(state); card.Controls.Add(name); into.Controls.Add(card, 0, row);
            return state;
        }
        private static Button ButtonFor(string name) {
            var button = new Button { Text = name, FlatStyle = FlatStyle.Flat, BackColor = Surface, ForeColor = Ink,
                Height = 36, Anchor = AnchorStyles.Left, Margin = new Padding(0, 0, 6, 0) };
            button.FlatAppearance.BorderColor = SystemInformation.HighContrast ? SystemColors.WindowText : Color.FromArgb(84, 104, 133);
            return button;
        }
        private async void Reveal() {
            Show(); WindowState = FormWindowState.Normal; Activate();
            if (DateTime.UtcNow - lastAttempt >= TimeSpan.FromMinutes(5)) await RefreshQuotas();
            else { claudeLimits = Data.ReadClaude(Data.ClaudePath); PaintData(); await RefreshHarness(); }
        }
        private void ShowMode(bool value) {
            showingUsed = value;
            left.BackColor = !value ? Accent : Surface; used.BackColor = value ? Accent : Surface;
            left.ForeColor = !value && SystemInformation.HighContrast ? SystemColors.HighlightText : Ink;
            used.ForeColor = value && SystemInformation.HighContrast ? SystemColors.HighlightText : Ink;
            left.AccessibleDescription = !value ? "Selected" : "Show percentage left";
            used.AccessibleDescription = value ? "Selected" : "Show percentage used";
            PaintData();
        }
        private async Task RefreshQuotas() {
            if (busy || smoke) return;
            busy = true; lastAttempt = DateTime.UtcNow; refresh.Enabled = false; refresh.Text = "Refreshing";
            claudeLimits = Data.ReadClaude(Data.ClaudePath); PaintData();
            var harnessRead = RefreshHarness();
            try {
                var executable = Codex.Find();
                if (executable == null) {
                    codexLimits.Clear(); codexMessage = "Install the Windows Codex CLI and sign in with ChatGPT.";
                } else {
                    codexLimits = await Task.Run(() => Codex.Read(executable));
                    codexMessage = "Codex did not report plan limits. Check your ChatGPT sign-in.";
                }
            } catch (Exception e) {
                if (!(e is IOException || e is InvalidOperationException || e is TimeoutException ||
                      e is ArgumentException || e is System.ComponentModel.Win32Exception ||
                      e is UnauthorizedAccessException || e is AggregateException)) throw;
                codexLimits.Clear(); codexMessage = "Could not read Codex quotas. Check sign-in, then refresh.";
            } finally {
                busy = false;
                if (!IsDisposed) { refresh.Enabled = true; refresh.Text = "Refresh"; PaintData(); }
            }
            await harnessRead;
        }
        private async Task RefreshHarness() {
            if (smoke || harnessBusy) return;
            harnessBusy = true;
            try { harnessUsage = await Task.Run(() => HarnessUsage.ReadLatest(HarnessUsage.Home())); }
            finally {
                harnessBusy = false;
                if (!IsDisposed) PaintData();
            }
        }
        private void PaintData() {
            codex.Text = Summary(codexLimits, codexMessage, showingUsed);
            claude.Text = Summary(claudeLimits, "No recent reading. Connect the Claude Code status line.", showingUsed);
            harness.Text = HarnessSummary(harnessUsage);
        }
        private static string HarnessSummary(HarnessUsage usage) {
            if (usage == null) return "No local checkpoint with token usage yet. Use DeepSeek Harness normally, then refresh.";
            var rows = new List<string> {
                String.Format("Latest recorded session   |   {0:N0} tokens", usage.Total),
                String.Format("Input {0:N0}   |   Output {1:N0}   |   Cache {2:N0}", usage.Input, usage.Output, usage.Cached + usage.Written)
            };
            if (usage.Prompt >= 0 && usage.Capacity > 0)
                rows.Add(String.Format("Last prompt: {0:N0} / {1:N0} context tokens", usage.Prompt, usage.Capacity));
            rows.Add("Saved " + usage.UpdatedUtc.ToLocalTime().ToString("g"));
            return String.Join(Environment.NewLine, rows);
        }
        private static string Summary(List<Quota> limits, string empty, bool used) {
            var now = Quota.Now();
            return limits.Count == 0 ? empty : String.Join(Environment.NewLine, limits.Select(q => {
                if (q.Reset <= now) return q.Name + "   |   Window reset. Waiting for an update.";
                double percent = used ? q.Used : 100 - q.Used;
                var local = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(q.Reset).ToLocalTime();
                return String.Format("{0}   |   {1:0.#}% {2}   |   {3:g}", q.Name, percent, used ? "used" : "left", local);
            }));
        }
        private void ClaudeHelp() {
            string exe = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "ClaudeQuotaBridge.exe");
            if (!File.Exists(exe)) {
                MessageBox.Show(this, "Keep ClaudeQuotaBridge.exe next to the app. Extract both files from the ZIP.", "Connect Claude Code");
                return;
            }
            if (exe.IndexOfAny(new[] { '%', '!', '$', (char)96 }) >= 0) {
                MessageBox.Show(this, "Move the extracted folder to a simple path without %, !, $ or backtick before connecting.", "Connect Claude Code");
                return;
            }
            string snippet = "{\r\n  \"statusLine\": " +
                Data.Encode(new { type = "command", command = "\"" + exe.Replace('\\', '/') + "\"" }) + "\r\n}";
            using (var help = new Form { Text = "Connect Claude Code", StartPosition = FormStartPosition.CenterParent,
                Width = 570, Height = 325, MinimizeBox = false, MaximizeBox = false, ShowInTaskbar = false, Font = Font }) {
                var message = new Label { Text = "Merge this statusLine entry into ~/.claude/settings.json. Do not replace other settings or an existing custom status line without checking it. Open Claude Code normally; after it reports quota, the app will pick it up. The bridge stores only percentages and reset times on this PC.",
                    Dock = DockStyle.Top, Height = 100, Padding = new Padding(12) };
                var box = new TextBox { Text = snippet, Multiline = true, Dock = DockStyle.Fill, ReadOnly = true, ScrollBars = ScrollBars.Vertical };
                var copy = new Button { Text = "Copy configuration", Dock = DockStyle.Bottom, Height = 42 };
                copy.Click += delegate { try { Clipboard.SetText(snippet); copy.Text = "Copied"; } catch (System.Runtime.InteropServices.ExternalException) { box.SelectAll(); box.Focus(); } };
                help.Controls.Add(box); help.Controls.Add(copy); help.Controls.Add(message); help.ShowDialog(this);
            }
        }
        public void VerifySmoke() {
            codexLimits.Add(new Quota { Name = "Session", Used = 35, Reset = Quota.Now() + 400 });
            claudeLimits.Add(new Quota { Name = "Weekly", Used = 20, Reset = Quota.Now() + 800 });
            harnessUsage = new HarnessUsage { Input = 90, Output = 5, Cached = 4, Written = 1,
                Prompt = 20, Capacity = 50, UpdatedUtc = DateTime.UtcNow };
            PaintData();
            if (!harness.Text.Contains("100 tokens") || !harness.Text.Contains("20 / 50")) throw new Exception("Harness dashboard");
            if (!codex.Text.Contains("65% left") || !claude.Text.Contains("80% left")) throw new Exception("Left view");
            used.PerformClick(); Application.DoEvents();
            if (!codex.Text.Contains("35% used") || !claude.Text.Contains("20% used")) throw new Exception("Used view");
            if (!harness.Text.Contains("100 tokens") || harness.Text.Contains("% used")) throw new Exception("Harness is not a quota");
            if (trayMenu.Items.Count != 2) throw new Exception("Tray actions");
        }
        protected override void Dispose(bool disposing) {
            if (disposing) {
                if (timer != null) timer.Dispose();
                if (tray != null) { tray.Visible = false; tray.Dispose(); }
                if (trayMenu != null) trayMenu.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}
