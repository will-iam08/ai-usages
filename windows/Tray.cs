using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Timer = System.Windows.Forms.Timer;

namespace AIUsages.Windows {
    // Read the shell's large and small frames from the executable itself. No loose
    // icon files or duplicate managed resources are needed in the portable ZIP.
    internal static class AppIcons {
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        private static extern uint ExtractIconEx(string file, int index, out IntPtr large, out IntPtr small, uint count);
        [DllImport("user32.dll")]
        private static extern bool DestroyIcon(IntPtr icon);

        internal static readonly Icon Window;
        internal static readonly Icon Tray;

        static AppIcons() {
            IntPtr large, small;
            ExtractIconEx(typeof(AppIcons).Assembly.Location, 0, out large, out small, 1);
            Window = Take(large);
            Tray = Take(small);
        }

        private static Icon Take(IntPtr handle) {
            if (handle == IntPtr.Zero) return SystemIcons.Application;
            try { return (Icon)Icon.FromHandle(handle).Clone(); }
            finally { DestroyIcon(handle); }
        }

        internal static NotifyIcon NewTray(ContextMenuStrip menu, bool visible) {
            return new NotifyIcon { Icon = Tray, Text = "AI Usages", ContextMenuStrip = menu, Visible = visible };
        }

        internal static void VerifySmoke() {
            if (Window == SystemIcons.Application || Tray == SystemIcons.Application ||
                Window.Size != SystemInformation.IconSize || Tray.Size != SystemInformation.SmallIconSize)
                throw new Exception("Missing app icon or incorrect Windows icon dimensions");
        }
    }

    internal static class Program {
        [STAThread]
        internal static void Run(string[] args) {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            if (Array.IndexOf(args, "--smoke-test") >= 0) {
                try {
                    foreach (bool light in new[] { false, true }) {
                        using (var form = new Dashboard(true, light)) {
                            form.ShowInTaskbar = false;
                            form.Opacity = 0;
                            form.Show(); Application.DoEvents(); form.VerifySmoke();
                        }
                    }
                } catch (Exception error) {
                    Console.Error.WriteLine(error);
                    Environment.ExitCode = 1;
                }
                return;
            }
            using (var activate = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\AIUsages.Windows.Reveal"))
            using (var single = new Mutex(false, "Local\\AIUsages.Windows.Tray")) {
                bool owns;
                try { owns = single.WaitOne(0); } catch (AbandonedMutexException) { owns = true; }
                if (!owns) {
                    activate.Set();
                    return;
                }
                try {
                    using (var form = new Dashboard(false)) {
                        // Create the UI-thread handle before a second launch can queue work for it.
                        var handle = form.Handle;
                        var registration = ThreadPool.RegisterWaitForSingleObject(activate,
                            delegate { form.RequestReveal(); }, null, Timeout.Infinite, false);
                        try { Application.Run(form); }
                        finally { registration.Unregister(null); }
                    }
                } finally { single.ReleaseMutex(); }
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
        private bool light;
        private readonly bool? fixedPalette;
        private bool highContrast;
        private readonly float uiScale;
        private GlassLevel glassLevel;
        private readonly GlassCanvas dashboardLayout;
        private readonly GlassGroup toggle;
        private readonly GlassButton pin, glassButton;
        private readonly ContextMenuStrip glassMenu;
        private readonly ToolTip details;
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
            smoke = test; fixedPalette = palette; light = palette ?? Glass.Light;
            highContrast = SystemInformation.HighContrast;
            glassLevel = smoke ? GlassLevel.Balanced : Glass.ReadLevel();
            Text = "AI Usages";
            Icon = AppIcons.Window;
            AutoScaleMode = AutoScaleMode.None;
            using (var display = Graphics.FromHwnd(IntPtr.Zero)) uiScale = display.DpiX / 96f;
            ClientSize = new Size(D(476), D(614));
            MinimumSize = new Size(D(440), D(620));
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = SystemInformation.HighContrast ? SystemColors.Window : Glass.Base(light);
            ForeColor = Ink; Font = new Font("Segoe UI", 10);
            DoubleBuffered = true;
            KeyPreview = true;
            KeyDown += delegate(object sender, KeyEventArgs e) { if (e.KeyCode == Keys.Escape && !smoke) Hide(); };

            var layout = dashboardLayout = new GlassCanvas(light) { ColumnCount = 1, RowCount = 6, Dock = DockStyle.Fill, Padding = new Padding(D(19), D(14), D(19), D(10)) };
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, D(79)));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 31));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 31));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 38));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, D(55)));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, D(26)));

            var header = new TableLayoutPanel { ColumnCount = 2, RowCount = 2, Dock = DockStyle.Fill,
                BackColor = Color.Transparent, Margin = new Padding(D(5), 0, D(3), D(9)) };
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, D(148)));
            header.RowStyles.Add(new RowStyle(SizeType.Absolute, D(21)));
            header.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            var eyebrow = new Label { Text = "USAGE OVERVIEW", Dock = DockStyle.Fill, ForeColor = Muted,
                Margin = Padding.Empty, Font = new Font("Segoe UI Semibold", 8), TextAlign = ContentAlignment.BottomLeft };
            var title = new Label { Text = "AI Usages", Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft,
                Margin = Padding.Empty, Font = new Font("Segoe UI Variable Display", 24, FontStyle.Bold), AutoEllipsis = true };
            toggle = new GlassGroup(light) { ColumnCount = 2, RowCount = 1, Height = D(42),
                Dock = DockStyle.Bottom, Margin = new Padding(0, 0, 0, D(9)), Padding = new Padding(D(4)) };
            toggle.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50)); toggle.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50));
            left = ButtonFor("Left"); used = ButtonFor("Used");
            left.GroupMember = used.GroupMember = true;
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
                WrapContents = false, Padding = new Padding(0, D(5), 0, 0) };
            var refreshButton = ButtonFor("Refresh"); refreshButton.Selected = true;
            refresh = refreshButton; refresh.Width = D(84);
            refresh.Click += async delegate { await RefreshQuotas(); };
            var setup = ButtonFor("Connect Claude Code"); setup.Width = D(151);
            setup.Click += delegate { ClaudeHelp(); };
            glassButton = ButtonFor("Glass"); glassButton.Width = D(63);
            glassMenu = new ContextMenuStrip();
            foreach (GlassLevel level in Enum.GetValues(typeof(GlassLevel))) {
                var item = new ToolStripMenuItem(level.ToString()) { Tag = level };
                item.Click += delegate { SetGlassLevel((GlassLevel)item.Tag, true); };
                glassMenu.Items.Add(item);
            }
            glassButton.Click += delegate { glassMenu.Show(glassButton, new Point(0, glassButton.Height)); };
            pin = ButtonFor("Pin"); pin.Width = D(61);
            pin.Click += delegate { SetPinned(!TopMost); };
            actions.Controls.Add(refresh); actions.Controls.Add(setup); actions.Controls.Add(glassButton); actions.Controls.Add(pin);
            layout.Controls.Add(actions, 0, 4);
            details = new ToolTip { ShowAlways = true, AutoPopDelay = 12000 };
            details.SetToolTip(pin, "Keep AI Usages above other windows");
            details.SetToolTip(glassButton, "Choose Clear, Balanced, or Frosted");
            layout.Controls.Add(new Label { Dock = DockStyle.Fill, BackColor = Color.Transparent, AutoEllipsis = true, ForeColor = Muted,
                Font = new Font("Segoe UI", 9), TextAlign = ContentAlignment.MiddleLeft, Margin = new Padding(D(5), 0, 0, 0),
                Text = "WINDOWS PREVIEW   /   Usage stays on this PC" }, 0, 5);
            Controls.Add(layout);
            trayMenu = new ContextMenuStrip();
            trayMenu.Items.Add("Open AI Usages", null, delegate { Reveal(); });
            trayMenu.Items.Add("Quit", null, delegate { quitting = true; Close(); });
            tray = AppIcons.NewTray(trayMenu, !test);
            tray.MouseClick += delegate(object sender, MouseEventArgs e) { if (e.Button == MouseButtons.Left) Reveal(); };
            timer = new Timer { Interval = 15000 };
            timer.Tick += async delegate {
                if (!Visible) return;
                claudeLimits = Data.ReadClaude(Data.ClaudePath); PaintData();
                if (DateTime.UtcNow - lastAttempt >= TimeSpan.FromMinutes(5)) await RefreshQuotas();
                else await RefreshHarness();
            };
            Shown += async delegate { if (!smoke) { timer.Start(); await RefreshQuotas(); } };
            FormClosing += delegate(object sender, FormClosingEventArgs e) {
                if (!smoke && !quitting && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); }
            };
            SetGlassLevel(glassLevel, false);
            ShowMode(false);
        }

        internal float DisplayScale { get { return uiScale; } }
        private int D(int pixels) { return (int)Math.Round(pixels * uiScale, MidpointRounding.AwayFromZero); }
        protected override void OnHandleCreated(EventArgs e) {
            base.OnHandleCreated(e);
            Glass.Frame(Handle, light);
        }
        protected override void WndProc(ref Message message) {
            base.WndProc(ref message);
            if (dashboardLayout == null || IsDisposed || Disposing) return;
            if (message.Msg != 0x001A && message.Msg != 0x0015 && message.Msg != 0x031A) return;
            bool newLight = fixedPalette ?? Glass.Light;
            bool contrast = SystemInformation.HighContrast;
            if (newLight == light && contrast == highContrast) return;
            light = newLight; highContrast = contrast;
            BackColor = contrast ? SystemColors.Window : Glass.Base(light);
            ForeColor = Ink;
            Glass.Frame(Handle, light);
            ApplyAppearance(dashboardLayout);
            Invalidate(true);
        }
        private void ApplyAppearance(Control control) {
            var material = control as IGlassSurface;
            if (material != null) material.SetAppearance(light, glassLevel);
            var label = control as Label;
            if (label != null) {
                bool heading = label.Text == "AI Usages" ||
                    label.Parent is GlassCard && label != codex && label != claude && label != harness;
                label.ForeColor = heading ? Ink : Muted;
            }
            foreach (Control child in control.Controls) ApplyAppearance(child);
        }
        private void SetGlassLevel(GlassLevel level, bool persist) {
            glassLevel = level;
            foreach (ToolStripMenuItem item in glassMenu.Items)
                item.Checked = (GlassLevel)item.Tag == glassLevel;
            glassButton.AccessibleDescription = "Current glass density: " + glassLevel.ToString();
            ApplyAppearance(dashboardLayout);
            dashboardLayout.Invalidate(true);
            if (persist && !smoke) Glass.SaveLevel(level);
        }
        private void SetPinned(bool value) {
            TopMost = value;
            pin.Text = value ? "Unpin" : "Pin";
            pin.AccessibleName = value ? "Turn off always on top" : "Keep window on top";
            pin.Selected = value;
            details.SetToolTip(pin, value ? "Stop keeping AI Usages on top" : "Keep AI Usages above other windows");
        }
        private Label AddCard(TableLayoutPanel into, string title, int row, Color hue) {
            var card = new GlassCard(light, hue) { Dock = DockStyle.Fill, Padding = new Padding(D(33), D(8), D(16), D(10)),
                Margin = new Padding(0, 0, 0, D(12)) };
            var name = new Label { Text = title, Font = new Font("Segoe UI Semibold", 13),
                Dock = DockStyle.Top, Height = D(35), ForeColor = Ink };
            var state = new Label { Dock = DockStyle.Fill, ForeColor = Muted, AutoEllipsis = true, AccessibleName = title + " usage" };
            card.Controls.Add(state); card.Controls.Add(name); into.Controls.Add(card, 0, row);
            return state;
        }
        private GlassButton ButtonFor(string name) {
            return new GlassButton(name, light) { Height = D(39), Anchor = AnchorStyles.Left,
                Font = new Font("Segoe UI Semibold", 10), Margin = new Padding(0, 0, D(8), 0) };
        }
        internal void RequestReveal() {
            try {
                BeginInvoke((MethodInvoker)delegate {
                    if (!IsDisposed && !Disposing) Reveal();
                });
            } catch (InvalidOperationException) {
                // The original window closed while another launcher was exiting.
            }
        }
        private async void Reveal() {
            WindowState = FormWindowState.Normal;
            var visibleArea = Screen.FromRectangle(Bounds).WorkingArea;
            if (!visibleArea.IntersectsWith(Bounds) || !visibleArea.Contains(new Point(Left + 30, Top + 12)))
                Location = new Point(visibleArea.Left + Math.Max(0, (visibleArea.Width - Width) / 2),
                    visibleArea.Top + Math.Max(0, (visibleArea.Height - Height) / 2));
            Show(); WindowState = FormWindowState.Normal; BringToFront(); Activate();
            if (DateTime.UtcNow - lastAttempt >= TimeSpan.FromMinutes(5)) await RefreshQuotas();
            else { claudeLimits = Data.ReadClaude(Data.ClaudePath); PaintData(); await RefreshHarness(); }
        }
        private void ShowMode(bool value) {
            showingUsed = value;
            left.Selected = !value; used.Selected = value; toggle.SelectMode(value);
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
            SetUsage(codex, Summary(codexLimits, codexMessage, showingUsed), ResetTimes(codexLimits));
            SetUsage(claude, Summary(claudeLimits, "No recent reading. Connect the Claude Code status line.", showingUsed), ResetTimes(claudeLimits));
            SetUsage(harness, HarnessSummary(harnessUsage), "");
        }
        private void SetUsage(Label label, string current, string hover) {
            if (label.Text != current) {
                label.Text = current;
                label.AccessibleDescription = current;
            }
            if (details.GetToolTip(label) != hover) details.SetToolTip(label, hover);
        }
        private static string ResetTimes(List<Quota> limits) {
            long now = Quota.Now();
            return String.Join(Environment.NewLine, limits.Where(q => q.Reset > now)
                .Select(q => q.Name + " resets " + ResetLocal(q.Reset).ToString("f")));
        }
        private static DateTime ResetLocal(long seconds) {
            return new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(seconds).ToLocalTime();
        }
        internal static string ResetIn(long seconds) {
            if (seconds <= 0) return "Reset";
            if (seconds < 60) return "Resets in <1m";
            var span = TimeSpan.FromSeconds(seconds);
            string remaining = span.Days > 0 ? String.Format("{0}d {1}h", span.Days, span.Hours)
                : span.Hours > 0 ? String.Format("{0}h {1}m", span.Hours, span.Minutes)
                : String.Format("{0}m", span.Minutes);
            return "Resets in " + remaining;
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
                return String.Format("{0}   |   {1:0.#}% {2}   |   {3}", q.Name, percent, used ? "used" : "left", ResetIn(q.Reset - now));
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
            using (var help = new Form { Text = "Connect Claude Code", Icon = Icon, StartPosition = FormStartPosition.CenterParent,
                Width = D(570), Height = D(325), MinimizeBox = false, MaximizeBox = false, ShowInTaskbar = false, Font = Font }) {
                var message = new Label { Text = "Merge this statusLine entry into ~/.claude/settings.json. Do not replace other settings or an existing custom status line without checking it. Open Claude Code normally; after it reports quota, the app will pick it up. The bridge stores only percentages and reset times on this PC.",
                    Dock = DockStyle.Top, Height = D(100), Padding = new Padding(D(12)) };
                var box = new TextBox { Text = snippet, Multiline = true, Dock = DockStyle.Fill, ReadOnly = true, ScrollBars = ScrollBars.Vertical };
                var copy = new Button { Text = "Copy configuration", Dock = DockStyle.Bottom, Height = D(42) };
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
            AppIcons.VerifySmoke();
            if (Icon != AppIcons.Window || tray.Icon != AppIcons.Tray) throw new Exception("Window and tray icons");
            if (trayMenu.Items.Count != 2) throw new Exception("Tray actions");
            if (left.Bounds.IntersectsWith(used.Bounds) || !left.TabStop || !used.TabStop ||
                used.AccessibleDescription != "Selected") throw new Exception("Glass mode selector");
            left.PerformClick(); Application.DoEvents();
            if (left.AccessibleDescription != "Selected" || !codex.Text.Contains("65% left"))
                throw new Exception("Return to left mode");
            if (ResetIn(0) != "Reset" || ResetIn(34) != "Resets in <1m" ||
                ResetIn(90) != "Resets in 1m" || ResetIn(3750) != "Resets in 1h 2m" ||
                ResetIn(90000) != "Resets in 1d 1h" || !codex.Text.Contains("Resets in") ||
                !details.GetToolTip(codex).Contains("Session resets")) throw new Exception("Quota reset countdown");
            pin.PerformClick();
            if (!TopMost || pin.Text != "Unpin") throw new Exception("Pin");
            pin.PerformClick();
            if (TopMost || pin.Text != "Pin") throw new Exception("Unpin");
            foreach (ToolStripMenuItem item in glassMenu.Items) {
                item.PerformClick();
                if ((GlassLevel)item.Tag != glassLevel || !item.Checked ||
                    glassMenu.Items.Cast<ToolStripMenuItem>().Count(x => x.Checked) != 1)
                    throw new Exception("Glass density settings");
            }
            SetGlassLevel(GlassLevel.Balanced, false);
            Size = MinimumSize; Application.DoEvents();
            foreach (Control action in pin.Parent.Controls)
                if (TextRenderer.MeasureText(action.Text, action.Font).Width > action.Width)
                    throw new Exception("Action text clips: " + action.Text);
            foreach (Control action in pin.Parent.Controls)
                if (!pin.Parent.ClientRectangle.Contains(action.Bounds)) throw new Exception("Actions clip");
            foreach (var label in new[] { codex, claude, harness }) {
                int required = 0;
                foreach (var row in label.Text.Split(new[] { Environment.NewLine }, StringSplitOptions.None))
                    required += TextRenderer.MeasureText(row, label.Font, new Size(label.Width, 0), TextFormatFlags.WordBreak).Height;
                if (required > label.Height) throw new Exception(String.Format("{0}: dashboard data clips at {1}; required {2}, height {3}; current DPI {4}", label.AccessibleName, MinimumSize, required, label.Height, uiScale));
            }
        }
        protected override void Dispose(bool disposing) {
            if (disposing) {
                if (timer != null) timer.Dispose();
                if (tray != null) { tray.Visible = false; tray.Dispose(); }
                if (trayMenu != null) trayMenu.Dispose();
                if (glassMenu != null) glassMenu.Dispose();
                if (details != null) details.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}
