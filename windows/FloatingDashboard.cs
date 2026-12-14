using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Text;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using Win = System.Windows.Forms;

namespace AIUsages.Windows {
    internal static class FloatingProgram {
        [STAThread]
        private static void Main(string[] args) {
            if (Array.IndexOf(args, "--classic") >= 0) { Program.Run(new string[0]); return; }
            if (Array.IndexOf(args, "--classic-smoke-test") >= 0) { Program.Run(new[] { "--smoke-test" }); return; }
            bool test = Array.IndexOf(args, "--smoke-test") >= 0;
            if (test) {
                foreach (bool light in new[] { false, true }) {
                    var panel = new FloatingDashboard(true, light);
                    panel.VerifySmoke();
                    panel.CloseForExit();
                }
                return;
            }

            using (var activate = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\AIUsages.Windows.Reveal"))
            using (var single = new Mutex(false, @"Local\AIUsages.Windows.Tray")) {
                bool owns;
                try { owns = single.WaitOne(0); } catch (AbandonedMutexException) { owns = true; }
                if (!owns) { activate.Set(); return; }
                var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
                var panel = new FloatingDashboard(false, null);
                Win.NotifyIcon icon = null;
                Win.ContextMenuStrip tray = null;
                RegisteredWaitHandle registration = null;
                try {
                    tray = new Win.ContextMenuStrip();
                    tray.Items.Add("Open AI Usages", null, delegate { panel.Reveal(); });
                    tray.Items.Add("Quit", null, delegate { panel.CloseForExit(); app.Shutdown(); });
                    icon = AppIcons.NewTray(tray, true);
                    icon.MouseClick += delegate(object sender, Win.MouseEventArgs e) {
                        if (e.Button == Win.MouseButtons.Left) panel.Reveal();
                    };
                    registration = ThreadPool.RegisterWaitForSingleObject(activate, delegate {
                        if (!app.Dispatcher.HasShutdownStarted)
                            app.Dispatcher.BeginInvoke(new Action(panel.Reveal));
                    }, null, Timeout.Infinite, false);
                    app.Run(panel);
                } finally {
                    if (registration != null) registration.Unregister(null);
                    if (icon != null) { icon.Visible = false; icon.Dispose(); }
                    if (tray != null) tray.Dispose();
                    single.ReleaseMutex();
                }
            }
        }
    }

    internal sealed class FloatingDashboard : Window {
        private readonly bool test;
        private bool light, contrast, exiting, used, refreshing;
        private GlassLevel level;
        private DateTime lastRead;
        private bool localSampling;
        private string providerView;
        private static ControlTemplate scrollbarTemplate;
        private ControlTemplate buttonTemplate;
        private readonly DispatcherTimer timer;
        private readonly DispatcherTimer systemTimer;
        private readonly ScrollViewer scroll;
        private MemoryPanel memory;
        private bool systemView;
        private readonly Border sheet;
        private readonly Grid chrome;
        private readonly StackPanel providers;
        private Button refresh, modeLeft, modeUsed, system;
        private List<Quota> codex = new List<Quota>(), claude = new List<Quota>(), agy = new List<Quota>();
        private string codexStatus = "Checking the local Codex CLI";
        private string agyStatus = "Checking the local Antigravity CLI";
        private HarnessUsage harness;
        private List<string> detected = new List<string>();

        internal FloatingDashboard(bool test, bool? testLight) {
            this.test = test;
            light = testLight ?? Glass.Light;
            contrast = SystemParameters.HighContrast;
            level = test ? GlassLevel.Balanced : Glass.ReadLevel();
            Title = "AI Usages";
            Icon = System.Windows.Interop.Imaging.CreateBitmapSourceFromHIcon(
                AppIcons.Window.Handle, Int32Rect.Empty, System.Windows.Media.Imaging.BitmapSizeOptions.FromEmptyOptions());
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ResizeMode = ResizeMode.NoResize;
            ShowInTaskbar = !test;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Width = 466; Height = 640; MinWidth = 370; MinHeight = 360;
            FontFamily = new FontFamily("Segoe UI");
            Foreground = Ink;
            UseLayoutRounding = true;
            TextOptions.SetTextFormattingMode(this, TextFormattingMode.Display);
            if (SystemParameters.WorkArea.Height < Height + 24)
                Height = Math.Max(MinHeight, SystemParameters.WorkArea.Height - 24);

            sheet = new Border { CornerRadius = new CornerRadius(24), BorderThickness = new Thickness(1) };
            chrome = new Grid();
            chrome.RowDefinitions.Add(new RowDefinition { Height = new GridLength(66) });
            chrome.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            chrome.RowDefinitions.Add(new RowDefinition { Height = new GridLength(58) });
            sheet.Child = chrome;
            Content = sheet;
            providers = new StackPanel { Margin = new Thickness(17, 2, 17, 5) };
            scroll = new ScrollViewer { Content = providers, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Focusable = false };
            chrome.ClipToBounds = true; // Keep sliding page edges inside the panel.
            Grid.SetRow(scroll, 1);
            chrome.Children.Add(scroll);
            PaintShell();
            PaintProviders();
            timer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(15) };
            timer.Tick += async delegate {
                if (!IsVisible || WindowState == WindowState.Minimized) return;
                if (DateTime.UtcNow - lastRead >= TimeSpan.FromMinutes(5)) await Reload();
                else await ReadLocalSamples();
            };
            Loaded += async delegate { if (!test) { timer.Start(); await Reload(); } };
            Closing += delegate(object sender, System.ComponentModel.CancelEventArgs e) {
                if (test || exiting || (Application.Current != null && Application.Current.Dispatcher.HasShutdownStarted)) return;
                e.Cancel = true; HideAnimated();
            };
            systemTimer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(2) };
            systemTimer.Tick += delegate {
                if (systemView && IsVisible && WindowState != WindowState.Minimized && memory != null)
                    memory.Sample();
            };
            StateChanged += delegate {
                SyncSystemSampling();
                if (WindowState == WindowState.Minimized) PanelMotion.Reset(sheet);
                else if (IsVisible && !test) PanelMotion.Open(sheet, chrome);
            };
            IsVisibleChanged += delegate {
                SyncSystemSampling();
                if (IsVisible && !test) PanelMotion.Open(sheet, chrome);
            };
            Closed += delegate { timer.Stop(); systemTimer.Stop(); };
            KeyDown += delegate(object sender, KeyEventArgs e) { if (e.Key == Key.Escape && !test) HideAnimated(); };
        }

        private Brush Ink { get { return contrast ? SystemColors.WindowTextBrush : Solid(light ? "#17201D" : "#F1F6F3"); } }
        private Brush Quiet { get { return contrast ? SystemColors.WindowTextBrush : Solid(light ? "#303B37" : "#C8D6D0"); } }
        private Brush Accent { get { return contrast ? SystemColors.HighlightBrush : Solid(light ? "#008369" : "#80E6BE"); } }
        private Brush Pill { get { return contrast ? SystemColors.WindowBrush : Solid(light ? "#68FFFFFF" : "#363A4640"); } }
        private Brush Edge { get { return contrast ? SystemColors.WindowTextBrush : Solid(light ? "#46001811" : "#71CBDDD5"); } }
        private static SolidColorBrush Solid(string hex) { return new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex)); }
        private bool TranslucencyAllowed() {
            if (contrast) return false;
            try {
                return Convert.ToInt32(Microsoft.Win32.Registry.GetValue(
                    @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                    "EnableTransparency", 1)) != 0;
            } catch { return false; }
        }
        private void PaintShell() {
            int alpha = !TranslucencyAllowed() ? 255 :
                level == GlassLevel.Clear ? 143 : level == GlassLevel.Frosted ? 228 : 186;
            sheet.Background = contrast ? SystemColors.WindowBrush :
                new SolidColorBrush(light ? Color.FromArgb((byte)alpha, 248, 251, 247) : Color.FromArgb((byte)alpha, 19, 26, 23));
            sheet.BorderBrush = Edge;
            scroll.Resources[typeof(ScrollBar)] = SmallScrollBar();
            for (int i = chrome.Children.Count - 1; i >= 0; i--)
                if (!(chrome.Children[i] is ScrollViewer)) chrome.Children.RemoveAt(i);
            var header = new Grid { Margin = new Thickness(19, 8, 12, 0), Background = Brushes.Transparent };
            header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            var title = Line("AI Usages", 24, Ink, true);
            title.VerticalAlignment = VerticalAlignment.Center;
            header.Children.Add(title);
            header.MouseLeftButtonDown += delegate(object s, MouseButtonEventArgs e) {
                if (!test && e.LeftButton == MouseButtonState.Pressed && e.OriginalSource is TextBlock) {
                    try { DragMove(); } catch (InvalidOperationException) { }
                }
            };
            var caption = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var left = modeLeft = ActionButton("Left", 48, !used);
            var consumed = modeUsed = ActionButton("Used", 51, used);
            AutomationProperties.SetHelpText(left, !used ? "Selected" : "Show percentage left");
            AutomationProperties.SetHelpText(consumed, used ? "Selected" : "Show percentage used");
            left.Click += delegate { SetMode(false); }; consumed.Click += delegate { SetMode(true); };
            var minimize = ActionButton("–", 30, false);
            AutomationProperties.SetName(minimize, "Minimize AI Usages");
            minimize.Click += delegate { WindowState = WindowState.Minimized; };
            var close = ActionButton("×", 30, false);
            AutomationProperties.SetName(close, "Hide AI Usages");
            close.Click += delegate { HideAnimated(); };
            caption.Children.Add(left); caption.Children.Add(consumed);
            caption.Children.Add(minimize); caption.Children.Add(close);
            Grid.SetColumn(caption, 1); header.Children.Add(caption);
            chrome.Children.Add(header);

            var tools = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(17, 10, 0, 0) };
            refresh = ActionButton(refreshing ? "Reading..." : "Refresh", 94, true);
            refresh.IsEnabled = !refreshing;
            refresh.Click += async delegate {
                if (systemView) memory.Sample();
                else await Reload();
            };
            if (systemView) { refresh.Content = "Sample"; refresh.IsEnabled = true; }
            var glass = ActionButton(level.ToString(), 86, false);
            AutomationProperties.SetName(glass, "Glass level: " + level);
            var menu = new System.Windows.Controls.ContextMenu();
            foreach (GlassLevel next in Enum.GetValues(typeof(GlassLevel))) {
                var item = new System.Windows.Controls.MenuItem { Header = next.ToString(), IsCheckable = true, IsChecked = next == level };
                item.Click += delegate(object sender, RoutedEventArgs e) {
                    var chosen = (System.Windows.Controls.MenuItem)sender;
                    level = (GlassLevel)Enum.Parse(typeof(GlassLevel), chosen.Header.ToString());
                    if (!test) Glass.SaveLevel(level);
                    PaintShell(); PaintProviders();
                };
                menu.Items.Add(item);
            }
            glass.ContextMenu = menu;
            glass.Click += delegate { menu.PlacementTarget = glass; menu.IsOpen = true; };
            var pin = ActionButton(Topmost ? "Unpin" : "Pin", 65, Topmost);
            pin.Click += delegate { Topmost = !Topmost; PaintShell(); };
            tools.Children.Add(refresh);
            tools.Children.Add(glass);
            tools.Children.Add(pin);
            system = ActionButton(systemView ? "AI Usage" : "System", 80, systemView);
            AutomationProperties.SetName(system, systemView ? "Return to AI usage" : "Show system memory monitor");
            system.Click += delegate { SetSystemView(!systemView); };
            tools.Children.Add(system);
            Grid.SetRow(tools, 2); chrome.Children.Add(tools);
        }
        internal void SetSystemView(bool value) {
            if (systemView == value) return;
            systemView = value;
            if (value) {
                if (memory == null) memory = new MemoryPanel(Ink,Quiet,Accent,Edge,ActionButton("Open Task Manager", 145, false)) { Margin=new Thickness(17,2,17,5) };
                scroll.Content = memory;
                if (!test) memory.Sample();
            } else {
                scroll.Content = providers;
            }
            scroll.ScrollToTop();
            // Keep the actual controls alive so pointer capture, keyboard focus
            // and the in-flight release animation survive the route change.
            refresh.Content = value ? "Sample" : refreshing ? "Reading..." : "Refresh";
            refresh.IsEnabled = value || !refreshing;
            system.Content = value ? "AI Usage" : "System";
            AutomationProperties.SetName(system, value ? "Return to AI usage" : "Show system memory monitor");
            UpdateModeButton(system, value);
            if (!test) PanelMotion.Switch(scroll, value);
            SyncSystemSampling();
        }

        private void SyncSystemSampling() {
            if (systemTimer == null || test) return;
            if (IsVisible && WindowState != WindowState.Minimized && systemView) systemTimer.Start();
            else systemTimer.Stop();
        }

        private Style SmallScrollBar() {
            const string source = @"<ControlTemplate xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation""
                xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml"" TargetType=""{x:Type ScrollBar}"">
              <Track x:Name=""PART_Track"" IsDirectionReversed=""True"" Orientation=""{TemplateBinding Orientation}""
                Minimum=""{TemplateBinding Minimum}"" Maximum=""{TemplateBinding Maximum}"" ViewportSize=""{TemplateBinding ViewportSize}""
                Value=""{Binding Value, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}"">
                <Track.Thumb>
                  <Thumb>
                    <Thumb.Template>
                      <ControlTemplate TargetType=""{x:Type Thumb}"">
                        <Border Margin=""1,0"" CornerRadius=""3""
                          Background=""{Binding Foreground, RelativeSource={RelativeSource AncestorType={x:Type ScrollBar}}}"" />
                      </ControlTemplate>
                    </Thumb.Template>
                  </Thumb>
                </Track.Thumb>
              </Track>
            </ControlTemplate>";
            var style = new Style(typeof(ScrollBar));
            style.Setters.Add(new Setter(WidthProperty, 8.0));
            style.Setters.Add(new Setter(ForegroundProperty, Edge));
            if (scrollbarTemplate == null)
                scrollbarTemplate=(ControlTemplate)System.Windows.Markup.XamlReader.Parse(source);
            style.Setters.Add(new Setter(TemplateProperty, scrollbarTemplate));
            return style;
        }
        private Button ActionButton(string text, double width, bool selected) {
            var b = new Button { Content = text, Width = width, Height = 30, Margin = new Thickness(0, 0, 6, 0),
                Foreground = selected && contrast ? SystemColors.HighlightTextBrush : Ink,
                Background = selected ? (contrast ? SystemColors.HighlightBrush : Solid(light ? "#A4CBE6D9" : "#79628270")) : Pill,
                BorderBrush = Edge, BorderThickness = new Thickness(1), FontSize = 13, FontWeight = FontWeights.SemiBold,
                Cursor = Cursors.Hand };
            if (buttonTemplate == null) {
                var border = new FrameworkElementFactory(typeof(Border));
                border.SetValue(Border.CornerRadiusProperty, new CornerRadius(15));
                border.SetBinding(Border.BackgroundProperty, new System.Windows.Data.Binding("Background") {
                    RelativeSource = new System.Windows.Data.RelativeSource(System.Windows.Data.RelativeSourceMode.TemplatedParent) });
                border.SetBinding(Border.BorderBrushProperty, new System.Windows.Data.Binding("BorderBrush") {
                    RelativeSource = new System.Windows.Data.RelativeSource(System.Windows.Data.RelativeSourceMode.TemplatedParent) });
                border.SetValue(Border.BorderThicknessProperty, new Thickness(1));
                var textPresenter = new FrameworkElementFactory(typeof(ContentPresenter));
                textPresenter.SetValue(HorizontalAlignmentProperty, HorizontalAlignment.Center);
                textPresenter.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
                border.AppendChild(textPresenter);
                var template = new ControlTemplate(typeof(Button)) { VisualTree = border };
                var disabled = new Trigger { Property = IsEnabledProperty, Value = false };
                disabled.Setters.Add(new Setter(OpacityProperty, .64)); template.Triggers.Add(disabled);
                var hovering = new Trigger { Property = IsMouseOverProperty, Value = true };
                hovering.Setters.Add(new Setter(BorderBrushProperty, Accent)); template.Triggers.Add(hovering);
                buttonTemplate = template;
            }
            b.Template = buttonTemplate;
            PanelMotion.Attach(b);
            return b;
        }

        private static TextBlock Line(string text, double size, Brush ink, bool strong) {
            return new TextBlock { Text = text, FontSize = size, Foreground = ink,
                FontWeight = strong ? FontWeights.SemiBold : FontWeights.Normal,
                TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center };
        }
        private StackPanel Section(string name, string source) {
            var rows = new StackPanel();
            var block = new Border { Child = rows, CornerRadius = new CornerRadius(14), Margin = new Thickness(0,0,0,7),
                Padding = new Thickness(12,7,12,8), BorderThickness = new Thickness(1),
                BorderBrush = contrast ? Edge : Solid(light ? "#34001811" : "#40CBDDD5"),
                Background = contrast ? SystemColors.WindowBrush :
                    Solid(light ? "#64FFFFFF" : "#62141917") };
            var head = new DockPanel { Margin = new Thickness(0, 0, 0, 5) };
            var tag = Line(source, 11, Quiet, false);
            DockPanel.SetDock(tag, Dock.Right); head.Children.Add(tag);
            head.Children.Add(Line(name, 15, Ink, true));
            rows.Children.Add(head);
            providers.Children.Add(block);
            return rows;
        }
        private void QuotaSection(string name, string source, List<Quota> values, string empty) {
            var rows = Section(name, source);
            if (values.Count == 0) {
                var note = Line(empty, 12, Quiet, false);
                note.TextWrapping = TextWrapping.Wrap;
                rows.Children.Add(note);
                return;
            }
            long now = Quota.Now();
            foreach (var q in values) {
                var row = new DockPanel { Margin = new Thickness(0, 2, 0, 1) };
                var fresh = q.Reset <= 0 || q.Reset > now;
                var percent = used ? q.Used : 100 - q.Used;
                var display = fresh ? String.Format(CultureInfo.CurrentCulture, "{0:0.#}%", percent) : "—";
                var value = Line(display, 14, Ink, true);
                DockPanel.SetDock(value, Dock.Right);
                row.Children.Add(value);
                var hint = Line(fresh ? (q.Reset > 0 ? Dashboard.ResetIn(q.Reset - now) : "") : "Waiting for fresh reading", 11, Quiet, false);
                hint.Margin = new Thickness(6, 0, 12, 0);
                DockPanel.SetDock(hint, Dock.Right); row.Children.Add(hint);
                row.Children.Add(Line(q.Name, 12, Ink, false));
                AutomationProperties.SetName(row, q.Name + ", " + display + (fresh ? (used ? " used, " : " left, ") : ", ") + hint.Text);
                if (q.Reset > now)
                    row.ToolTip = DateTimeOffset.FromUnixTimeSeconds(q.Reset).LocalDateTime.ToString("f");
                rows.Children.Add(row);
                var track = new Grid { Height = 4, Margin = new Thickness(0, 0, 0, 3) };
                track.Children.Add(new Border { Background = Edge, CornerRadius = new CornerRadius(2) });
                if (fresh && percent > 0) {
                    track.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(percent, GridUnitType.Star) });
                    track.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(100-percent, GridUnitType.Star) });
                    Grid.SetColumnSpan(track.Children[0], 2);
                    track.Children.Add(new Border { CornerRadius = new CornerRadius(2),
                        Background = q.Used >= 80 && !contrast ? Solid(light ? "#9E321F" : "#FFAE90") : Accent });
                }
                rows.Children.Add(track);
            }
        }
        private string ProviderViewKey() {
            long now=Quota.Now();
            var key=new StringBuilder(256).Append(used).Append('|').Append(codexStatus).Append('|').Append(agyStatus);
            foreach (var list in new[] { codex, claude, agy }) {
                key.Append('|');
                foreach (var quota in list) {
                    key.Append(quota.Name).Append('=').Append(quota.Used).Append(':').Append(quota.Reset)
                        .Append(':').Append(quota.Reset > now ? Dashboard.ResetIn(quota.Reset-now) : String.Empty).Append(';');
                }
            }
            foreach(string name in detected) key.Append('|').Append(name);
            if (harness != null) key.Append('|').Append(harness.Input).Append('|').Append(harness.Output)
                .Append('|').Append(harness.Cached).Append('|').Append(harness.Written).Append('|').Append(harness.Prompt)
                .Append('|').Append(harness.Capacity).Append('|').Append(harness.UpdatedUtc.Ticks);
            return key.ToString();
        }
        private void PaintProviders() {
            var view=ProviderViewKey();
            if (view == providerView) return;
            providerView=view;
            double offset = scroll.VerticalOffset;
            providers.Children.Clear();
            QuotaSection("Codex", codex.Count > 0 ? "Official CLI" : "Automatic", codex, codexStatus);
            QuotaSection("Claude Code", claude.Count > 0 ? "Local status line" : "Automatic detection", claude,
                detected.Contains("Claude Code") ? "Detected. Waiting for a fresh status-line reading." : "Claude Code not detected on this PC.");
            QuotaSection("Antigravity", agy.Count > 0 ? "Official CLI" : "Automatic", agy, detected.Contains("Antigravity") && agyStatus != null && agyStatus.Contains("not detected") ? "Detected. The standalone usage CLI is unavailable." : agyStatus);
            var sample = Section("DeepSeek Harness", "Saved session");
            if (harness == null) {
                var hint = Line(detected.Contains("DeepSeek Harness") ?
                    "Detected. Waiting for a saved session with usage." :
                    "No supported local session has reported usage.", 12, Quiet, false);
                hint.TextWrapping = TextWrapping.Wrap; sample.Children.Add(hint);
            } else {
                sample.Children.Add(Line(String.Format("{0:N0} tokens", harness.Total), 17, Ink, true));
                sample.Children.Add(Line(String.Format("Input {0:N0}  •  Output {1:N0}  •  Cache {2:N0}",
                    harness.Input, harness.Output, harness.Cached + harness.Written), 12, Quiet, false));
                if (harness.Prompt >= 0 && harness.Capacity > 0)
                    sample.Children.Add(Line(String.Format("Last prompt {0:N0} / {1:N0} context", harness.Prompt, harness.Capacity),
                        11, Quiet, false));
                sample.Children.Add(Line("Saved " + harness.UpdatedUtc.ToLocalTime().ToString("g"), 11, Quiet, false));
            }
            var extra=detected.Where(x => x != "Claude Code" && x != "Antigravity" && x != "DeepSeek Harness").ToArray();
            if (extra.Length > 0) {
                var inventory=Section("Also detected", "No quota reader");
                var list=Line(String.Join("  •  ",extra), 12, Quiet, false);
                list.TextWrapping=TextWrapping.Wrap;
                inventory.Children.Add(list);
            }
            if (!systemView) scroll.ScrollToVerticalOffset(offset);
        }
        private async Task ReadLocalSamples() {
            if (test || refreshing || exiting || localSampling) return;
            localSampling=true;
            try {
                var readings=await Task.Run(() => Tuple.Create(Data.ReadClaude(Data.ClaudePath),HarnessUsage.ReadLatest(HarnessUsage.Home())));
                if (!exiting) { claude=readings.Item1; harness=readings.Item2; PaintProviders(); }
            } finally { localSampling=false; }
        }
        private async Task Reload() {
            if (test || refreshing || exiting) return;
            refreshing = true;
            lastRead = DateTime.UtcNow;
            refresh.IsEnabled = false; refresh.Content = "Reading...";
            var codexTask = Task.Run(() => {
                try {
                    string command = Codex.Find();
                    if (command == null) return Tuple.Create(new List<Quota>(), "Codex CLI not detected");
                    var quota = Codex.Read(command);
                    return Tuple.Create(quota, quota.Count == 0 ? "Detected. No plan quota reported." : null);
                } catch (Exception e) {
                    if (!(e is IOException || e is InvalidOperationException || e is TimeoutException ||
                        e is ArgumentException || e is System.ComponentModel.Win32Exception || e is UnauthorizedAccessException || e is AggregateException))
                        throw;
                    return Tuple.Create(new List<Quota>(), "Detected. Could not read quota; try Refresh.");
                }
            });
            var agyTask = Task.Run(() => {
                string status;
                var quota = Antigravity.Read(out status);
                return Tuple.Create(quota, status);
            });
            var localTask = Task.Run(() => Tuple.Create(Data.ReadClaude(Data.ClaudePath), HarnessUsage.ReadLatest(HarnessUsage.Home()), ToolInventory.Detect()));
            try {
                var local = await localTask; claude=local.Item1; harness=local.Item2; detected=local.Item3; PaintProviders();
                var account = await codexTask; codex=account.Item1; codexStatus=account.Item2; PaintProviders();
                var google = await agyTask; agy=google.Item1; agyStatus=google.Item2;
            } finally {
                refreshing=false;
                if (!exiting) { refresh.IsEnabled = true; refresh.Content = systemView ? "Sample" : "Refresh"; PaintProviders(); }
            }
        }
        public void Reveal() {
            if (exiting) return;
            if (!IsVisible) Show();
            WindowState = WindowState.Normal;
            Activate();
            if (!test) PanelMotion.Open(sheet, chrome);
            if (DateTime.UtcNow - lastRead >= TimeSpan.FromMinutes(5)) {
                var ignored = Reload();
            } else {
                var ignored = ReadLocalSamples();
            }
        }
        public void CloseForExit() { exiting=true; Close(); }
        private void HideAnimated() {
            if (exiting || !IsVisible) return;
            PanelMotion.Close(sheet, Hide, chrome);
        }
        private void UpdateModeButton(Button button, bool selected) {
            button.Foreground = selected && contrast ? SystemColors.HighlightTextBrush : Ink;
            button.Background = selected ? (contrast ? SystemColors.HighlightBrush : Solid(light ? "#A4CBE6D9" : "#79628270")) : Pill;
        }
        private void SetMode(bool showUsed) {
            if (used == showUsed) return;
            used=showUsed;
            UpdateModeButton(modeLeft,!used);
            UpdateModeButton(modeUsed,used);
            AutomationProperties.SetHelpText(modeLeft,!used ? "Selected" : "Show percentage left");
            AutomationProperties.SetHelpText(modeUsed,used ? "Selected" : "Show percentage used");
            PaintProviders();
        }
        internal void VerifySmoke() {
            AppIcons.VerifySmoke();
            if (Icon == null) throw new Exception("Missing dashboard icon");
            codex.Add(new Quota {Name="Session",Used=35,Reset=Quota.Now()+400});
            agy.Add(new Quota {Name="Gemini 5h",Used=20,Reset=0});
            harness=new HarnessUsage {Input=90, Output=5,Cached=4,Written=1,Prompt=20,Capacity=50,UpdatedUtc=DateTime.UtcNow};
            PaintProviders();
            var all = VisualText(providers).ToArray();
            if (!all.Contains("65%") || !all.Contains("80%") || !all.Contains("100 tokens") || !all.Contains("Antigravity"))
                throw new Exception("Floating dashboard usage");
            var first=providers.Children[0];
            PaintProviders();
            if (!ReferenceEquals(first,providers.Children[0])) throw new Exception("Stable provider rows must not redraw");
            SetMode(true); all=VisualText(providers).ToArray();
            if (!all.Contains("35%") || !all.Contains("20%") || !all.Contains("100 tokens"))
                throw new Exception("Floating dashboard Used");
            var matches=ToolInventory.Match(new HashSet<string>(new[] {"Cursor (User)", "Generic AI viewer"},StringComparer.OrdinalIgnoreCase),
                name => name == "ollama" || name == "agy");
            if (!matches.SequenceEqual(new[] {"Antigravity","Cursor","Ollama"}))
                throw new Exception("Local tool detection incorrectly inferred an unsupported app");
            var navigation = system; var action = refresh;
            SetSystemView(true);
            var ram = SystemMemory.Read();
            if (ram == null || ram.Total == 0 || ram.Available > ram.Total || ram.Percent < 0 || ram.Percent > 100)
                throw new Exception("Windows memory statistics unavailable");
            for (int i=0;i<51;i++) memory.Add(new SystemMemory.Reading {Total=100,Available=(ulong)(100-i)});
            if (new SystemMemory.Reading { Total=100,Available=0 }.Percent != 100 ||
                new SystemMemory.Reading { Total=100,Available=100 }.Percent != 0)
                throw new Exception("Memory boundary values");
            if (memory.SampleCount != 45 || !VisualText(memory).Contains("50% in use"))
                throw new Exception("Memory history and presentation");
            memory.ShowWorkingSets(new List<Tuple<string,long>>() { Tuple.Create("Sample process", 104857600L) });
            if (!VisualText(memory).Contains("100 MB")) throw new Exception("Working-set presentation");
            SetSystemView(false);
            if (!ReferenceEquals(scroll.Content,providers)) throw new Exception("Return to AI usage tab");
            if (navigation != system || action != refresh) throw new Exception("Route replaced live controls");
            if (TranslucencyAllowed() && ((SolidColorBrush)sheet.Background).Color.A >= 255)
                throw new Exception("Floating backdrop must be translucent");
        }
        private static IEnumerable<string> VisualText(DependencyObject root) {
            var line=root as TextBlock;
            if (line != null) yield return line.Text;
            int n=VisualTreeHelper.GetChildrenCount(root);
            for(int i=0;i<n;i++) foreach(string text in VisualText(VisualTreeHelper.GetChild(root,i))) yield return text;
        }
    }
}
