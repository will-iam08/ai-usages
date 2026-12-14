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
                foreach (bool light in new[] { false, true }) {
                    using (var form = new Dashboard(true, light)) {
                        form.ShowInTaskbar = false;
                        form.Opacity = 0;
                        form.Show(); Application.DoEvents(); form.VerifySmoke();
                    }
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
        private readonly Button refresh;
        private readonly GlassButton left, used;
        private readonly bool light;
        private readonly Label codex, claude, harness;
        private HarnessUsage harnessUsage;
        private bool harnessBusy;
        private bool quitting, busy, showingUsed;
        private DateTime lastAttempt;
        private List<Quota> codexLimits = new List<Quota>(), claudeLimits = new List<Quota>();
        private string codexMessage = "Checking the installed Codex CLI...";
        private Color Ink { get { return SystemInformation.HighContrast ? SystemColors.WindowText : Glass.Ink(light); } }
        private Color Muted { get { return SystemInformation.HighContrast ? SystemColors.WindowText : Glass.Muted(light); } }

        public Dashboard(bool test, bool? palette = null) {
            smoke = test; light = palette ?? Glass.Light;
            Text = "AI Usages";
            Icon = SystemIcons.Application;
            AutoScaleMode = AutoScaleMode.Dpi;
            ClientSize = new Size(476, 614);
            MinimumSize = new Size(440, 620);
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = SystemInformation.HighContrast ? SystemColors.Window : Glass.Base(light);
            ForeColor = Ink; Font = new Font("Segoe UI", 10);
            DoubleBuffered = true;
            KeyPreview = true;
            KeyDown += delegate(object sender, KeyEventArgs e) { if (e.KeyCode == Keys.Escape && !smoke) Hide(); };

            var layout = new GlassCanvas(light) { ColumnCount = 1, RowCount = 6, Dock = DockStyle.Fill, Padding = new Padding(19, 14, 19, 10) };
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 79));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 31));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 31));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 38));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 55));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 26));

            var header = new TableLayoutPanel { ColumnCount = 2, RowCount = 2, Dock = DockStyle.Fill,
                BackColor = Color.Transparent, Margin = new Padding(5, 0, 3, 9) };
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 148));
            header.RowStyles.Add(new RowStyle(SizeType.Absolute, 21));
            header.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            var eyebrow = new Label { Text = "USAGE OVERVIEW", Dock = DockStyle.Fill, ForeColor = Muted,
                Margin = Padding.Empty, Font = new Font("Segoe UI Semibold", 8), TextAlign = ContentAlignment.BottomLeft };
            var title = new Label { Text = "AI Usages", Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft,
                Margin = Padding.Empty, Font = new Font("Segoe UI Variable Display", 24, FontStyle.Bold), AutoEllipsis = true };
            var toggle = new GlassGroup(light) { ColumnCount = 2, RowCount = 1, Height = 42,
                Dock = DockStyle.Bottom, Margin = new Padding(0, 0, 0, 9), Padding = new Padding(4) };
            toggle.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50)); toggle.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50));
            left = ButtonFor("Left"); used = ButtonFor("Used");
            left.Dock = used.Dock = DockStyle.Fill;
            left.Margin = used.Margin = Padding.Empty;
            left.Click += delegate { ShowMode(false); }; used.Click += delegate { ShowMode(true); };
            toggle.Controls.Add(left, 0, 0); toggle.Controls.Add(used, 1, 0);
            header.Controls.Add(eyebrow, 0, 0); header.Controls.Add(title, 0, 1); header.Controls.Add(toggle, 1, 0);
            header.SetRowSpan(toggle, 2); layout.Controls.Add(header, 0, 0);

            codex = AddCard(layout, "Codex", 1, light ? Color.FromArgb(40, 114, 125) : Color.FromArgb(132, 234, 225));
            claude = AddCard(layout, "Claude Code", 2, light ? Color.FromArgb(170, 74, 53) : Color.FromArgb(255, 180, 152));
            harness = AddCard(layout, "DeepSeek Harness", 3, light ? Color.FromArgb(81, 74, 164) : Color.FromArgb(183, 179, 255));
            var actions = new FlowLayoutPanel { Dock = DockStyle.Fill, BackColor = Color.Transparent, Margin = Padding.Empty,
                WrapContents = false, Padding = new Padding(0, 5, 0, 0) };
            var refreshButton = ButtonFor("Refresh"); refreshButton.Selected = true;
            refresh = refreshButton; refresh.Width = 116;
            refresh.Click += async delegate { await RefreshQuotas(); };
            var setup = ButtonFor("Connect Claude Code"); setup.Width = 173;
            setup.Click += delegate { ClaudeHelp(); };
            actions.Controls.Add(refresh); actions.Controls.Add(setup); layout.Controls.Add(actions, 0, 4);
            layout.Controls.Add(new Label { Dock = DockStyle.Fill, BackColor = Color.Transparent, AutoEllipsis = true, ForeColor = Muted,
                Font = new Font("Segoe UI", 9), TextAlign = ContentAlignment.MiddleLeft, Margin = new Padding(5, 0, 0, 0),
                Text = "WINDOWS PREVIEW   /   Usage stays on this PC" }, 0, 5);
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

        protected override void OnHandleCreated(EventArgs e) {
            base.OnHandleCreated(e);
            Glass.Frame(Handle, light);
        }
        private Label AddCard(TableLayoutPanel into, string title, int row, Color hue) {
            var card = new GlassCard(light, hue) { Dock = DockStyle.Fill, Padding = new Padding(33, 8, 16, 10),
                Margin = new Padding(0, 0, 0, 12) };
            var name = new Label { Text = title, Font = new Font("Segoe UI Semibold", 13),
                Dock = DockStyle.Top, Height = 35, ForeColor = Ink };
            var state = new Label { Dock = DockStyle.Fill, ForeColor = Muted, AutoEllipsis = true, AccessibleName = title + " usage" };
            card.Controls.Add(state); card.Controls.Add(name); into.Controls.Add(card, 0, row);
            return state;
        }
        private GlassButton ButtonFor(string name) {
            return new GlassButton(name, light) { Height = 39, Anchor = AnchorStyles.Left,
                Font = new Font("Segoe UI Semibold", 10), Margin = new Padding(0, 0, 8, 0) };
        }
        private async void Reveal() {
            Show(); WindowState = FormWindowState.Normal; Activate();
            if (DateTime.UtcNow - lastAttempt >= TimeSpan.FromMinutes(5)) await RefreshQuotas();
            else { claudeLimits = Data.ReadClaude(Data.ClaudePath); PaintData(); await RefreshHarness(); }
        }
        private void ShowMode(bool value) {
            showingUsed = value;
            left.Selected = !value; used.Selected = value;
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
            if (left.Bounds.IntersectsWith(used.Bounds) || !left.TabStop || !used.TabStop ||
                used.AccessibleDescription != "Selected") throw new Exception("Glass mode selector");
            left.PerformClick(); Application.DoEvents();
            if (left.AccessibleDescription != "Selected" || !codex.Text.Contains("65% left"))
                throw new Exception("Return to left mode");
            Size = MinimumSize; Application.DoEvents();
            foreach (var label in new[] { codex, claude, harness }) {
                int required = 0;
                foreach (var row in label.Text.Split(new[] { Environment.NewLine }, StringSplitOptions.None))
                    required += TextRenderer.MeasureText(row, label.Font, new Size(label.Width, 0), TextFormatFlags.WordBreak).Height;
                if (required > label.Height) throw new Exception("Dashboard data clips at minimum size");
            }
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
