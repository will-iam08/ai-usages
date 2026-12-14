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
        private readonly PanelMaterial sheet;
        private readonly Grid chrome;
        private readonly StackPanel providers;
        private Button refresh, modeLeft, modeUsed, system;
        private List<Quota> codex = new List<Quota>(), claude = new List<Quota>(), agy = new List<Quota>();
        private string codexStatus = "Checking the local Codex CLI";
        private string agyStatus = "Checking the local Antigravity CLI";
        private HarnessUsage harness;
        private HermesUsage hermes;
        private bool hermesReading, hermesTried;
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

            sheet = new PanelMaterial();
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
                else if (IsVisible && !test) OpenAnimated();
            };
            IsVisibleChanged += delegate {
                SyncSystemSampling();
                if (IsVisible && !test) OpenAnimated();
            };
            Closed += delegate { timer.Stop(); systemTimer.Stop(); };
            if (!test) Activated += delegate { RefreshMaterial(); };
            KeyDown += delegate(object sender, KeyEventArgs e) { if (e.Key == Key.Escape && !test) HideAnimated(); };
        }

        private Brush Ink { get { return contrast ? SystemColors.WindowTextBrush : Solid(light ? "#101A2C" : "#F9FCFF"); } }
        private Brush Quiet { get { return contrast ? SystemColors.WindowTextBrush : Solid(light ? "#29384D" : "#E9EFF9"); } }
        private Brush Accent { get { return contrast ? SystemColors.HighlightBrush : Solid(light ? "#006D83" : "#34DEF6"); } }
        private Brush Pill { get { return contrast ? SystemColors.WindowBrush : Solid(light ? "#66FFFFFF" : "#19E4F3FF"); } }
        private Brush Edge { get { return contrast ? SystemColors.WindowTextBrush : Solid(light ? "#3909213A" : "#46DCEAFF"); } }
        private Brush Selected { get { return contrast ? SystemColors.HighlightBrush : Solid(light ? "#0861D6" : "#0962D5"); } }
        private Brush SelectedInk { get { return contrast ? SystemColors.HighlightTextBrush : Brushes.White; } }
        private static SolidColorBrush Solid(string hex) { return new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex)); }

        private bool TranslucencyAllowed() {
            if (contrast) return false;
            try {
                return Convert.ToInt32(Microsoft.Win32.Registry.GetValue(
                    @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                    "EnableTransparency", 1)) != 0;
            } catch { return false; }
        }
        private void RefreshMaterial() {
            bool nextLight = Glass.Light, nextContrast = SystemParameters.HighContrast;
            if (nextLight == light && nextContrast == contrast) {
                if (sheet.IsGlass != TranslucencyAllowed())
                    sheet.SetMaterial(light, contrast, !sheet.IsGlass, level);
                return;
            }
            light = nextLight; contrast = nextContrast;
            Foreground = Ink;
            buttonTemplate = null;
            providerView = null;
            PaintShell(); PaintProviders();
            if (memory != null) {
                memory.Recolor(Ink,Quiet,Accent,Edge,ActionButton("Open Task Manager",145,false));
                foreach (var card in memory.Children.OfType<Border>()) StyleInlay(card);
            }
        }
        private void PaintShell() {
            sheet.SetMaterial(light, contrast, TranslucencyAllowed(), level);
            scroll.Resources[typeof(ScrollBar)] = SmallScrollBar();
            for (int i = chrome.Children.Count - 1; i >= 0; i--)
                if (!(chrome.Children[i] is ScrollViewer)) chrome.Children.RemoveAt(i);
            var header = new Grid { Margin = new Thickness(24, 7, 19, 0), Background = Brushes.Transparent };
            header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            var title = Line("AI Usages", 20, Ink, true);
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
            var segments = new StackPanel { Orientation = Orientation.Horizontal };
            foreach (var mode in new[] { left, consumed }) {
                mode.Margin = new Thickness(0);
                mode.Height = 26;
                mode.BorderThickness = new Thickness(0);
                segments.Children.Add(mode);
            }
            UpdateModeButton(left, !used); UpdateModeButton(consumed, used);
            caption.Children.Add(new Border { Child = segments, CornerRadius = new CornerRadius(16),
                Padding = new Thickness(2), Margin = new Thickness(0,0,10,0),
                Background = contrast ? SystemColors.WindowBrush : Solid(light ? "#1B273B54" : "#273C5573"),
                BorderBrush = Edge, BorderThickness = new Thickness(1) });
            caption.Children.Add(minimize); caption.Children.Add(close);
            Grid.SetColumn(caption, 1); header.Children.Add(caption);
            // Keep keyboard traversal in the same order as the visible rows.
            chrome.Children.Insert(0, header);

            var tools = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(6,0,0,7),
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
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
            var rail = new Border { Margin = new Thickness(12,3,12,10), BorderThickness = new Thickness(1), IsHitTestVisible=false };
            StyleInlay(rail);
            Grid.SetRow(rail,2); chrome.Children.Add(rail);
            Grid.SetRow(tools, 2); chrome.Children.Add(tools);
        }
        internal void SetSystemView(bool value) {
            if (systemView == value) return;
            systemView = value;
            if (value) {
                if (memory == null) memory = new MemoryPanel(Ink,Quiet,Accent,Edge,ActionButton("Open Task Manager", 145, false)) { Margin=new Thickness(17,2,17,5) };
                foreach (var card in memory.Children.OfType<Border>()) StyleInlay(card);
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
                        <Grid Background=""Transparent"">
                          <Border Width=""5"" CornerRadius=""2.5""
                            Background=""{Binding Foreground, RelativeSource={RelativeSource AncestorType={x:Type ScrollBar}}}"" />
                        </Grid>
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
                Foreground = selected ? SelectedInk : Ink, Background = selected ? Selected : Pill,
                BorderBrush = Edge, BorderThickness = new Thickness(1), FontSize = 13, FontWeight = FontWeights.SemiBold,
                Cursor = Cursors.Hand };
            if (buttonTemplate == null) {
                var border = new FrameworkElementFactory(typeof(Border),"edge");
                border.SetValue(Border.CornerRadiusProperty, new CornerRadius(15));
                border.SetBinding(Border.BackgroundProperty, new System.Windows.Data.Binding("Background") {
                    RelativeSource = new System.Windows.Data.RelativeSource(System.Windows.Data.RelativeSourceMode.TemplatedParent) });
                border.SetBinding(Border.BorderBrushProperty, new System.Windows.Data.Binding("BorderBrush") {
                    RelativeSource = new System.Windows.Data.RelativeSource(System.Windows.Data.RelativeSourceMode.TemplatedParent) });
                border.SetBinding(Border.BorderThicknessProperty, new System.Windows.Data.Binding("BorderThickness") {
                    RelativeSource = new System.Windows.Data.RelativeSource(System.Windows.Data.RelativeSourceMode.TemplatedParent) });
                var face = new FrameworkElementFactory(typeof(Border),"tactile");
                face.SetValue(Border.CornerRadiusProperty,new CornerRadius(14));
                face.SetValue(Border.BorderThicknessProperty,new Thickness(1.5));
                face.SetValue(Border.BorderBrushProperty,Brushes.Transparent);
                var textPresenter = new FrameworkElementFactory(typeof(ContentPresenter));
                textPresenter.SetValue(HorizontalAlignmentProperty, HorizontalAlignment.Center);
                textPresenter.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
                face.AppendChild(textPresenter);
                border.AppendChild(face);
                var template = new ControlTemplate(typeof(Button)) { VisualTree = border };
                var disabled = new Trigger { Property = IsEnabledProperty, Value = false };
                disabled.Setters.Add(new Setter(Border.BackgroundProperty,Pill,"edge"));
                disabled.Setters.Add(new Setter(System.Windows.Documents.TextElement.ForegroundProperty,
                    contrast ? SystemColors.GrayTextBrush : Ink,"tactile"));
                template.Triggers.Add(disabled);
                var hovering = new Trigger { Property = IsMouseOverProperty, Value = true };
                var pressed = new Trigger { Property = ButtonBase.IsPressedProperty, Value = true };
                if (!contrast) {
                    hovering.Setters.Add(new Setter(Border.BackgroundProperty,Solid("#12000000"),"tactile"));
                    pressed.Setters.Add(new Setter(Border.BackgroundProperty,Solid("#24000000"),"tactile"));
                } else {
                    hovering.Setters.Add(new Setter(Border.BorderBrushProperty,Accent,"tactile"));
                }
                template.Triggers.Add(hovering); template.Triggers.Add(pressed);
                var focus = new Trigger { Property = IsKeyboardFocusedProperty, Value = true };
                focus.Setters.Add(new Setter(Border.BorderBrushProperty,Ink,"tactile"));
                template.Triggers.Add(focus);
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
        private void StyleInlay(Border card) {
            card.CornerRadius = new CornerRadius(25);
            card.BorderBrush = contrast ? (Brush)SystemColors.WindowTextBrush :
                new LinearGradientBrush(light ? Color.FromArgb(72,255,255,255) : Color.FromArgb(77,242,251,255),
                    light ? Color.FromArgb(41,9,23,42) : Color.FromArgb(30,206,232,255), 84);
            card.Background = contrast ? SystemColors.WindowBrush : Solid(light ? "#47FFFFFF" : "#15FFFFFF");
        }

        private StackPanel Section(string name, string source) {
            var rows = new StackPanel();
            var block = new Border { Child = rows, Margin = new Thickness(0,0,0,8),
                Padding = new Thickness(15,10,15,11), BorderThickness = new Thickness(1) };
            StyleInlay(block);
            var head = new DockPanel { Margin = new Thickness(0, 0, 0, 7) };
            var tag = new Border { Child = Line(source, 11, Ink, true),
                Background = contrast || light ? Pill : Solid("#24212B39"), BorderBrush = Edge,
                BorderThickness = new Thickness(.5), CornerRadius = new CornerRadius(11),
                Padding = new Thickness(8,1,8,2), VerticalAlignment = VerticalAlignment.Center };
            DockPanel.SetDock(tag, Dock.Right); head.Children.Add(tag);
            var mark = ProviderMarks.Create(name, Ink);
            if (mark != null) head.Children.Add(mark);
            head.Children.Add(Line(name, 16, Ink, true));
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
            for (int i = 0; i < values.Count; i += 2) {
                var pair = new Grid();
                if (i > 0) {
                    rows.Children.Add(new Border { Height = 1, Margin = new Thickness(0,8,0,7), Background = Edge });
                }
                var first = MeterTile(values[i], now);
                pair.Children.Add(first);
                if (i + 1 < values.Count) {
                    pair.ColumnDefinitions.Add(new ColumnDefinition());
                    pair.ColumnDefinitions.Add(new ColumnDefinition());
                    first.Margin = new Thickness(0,0,10,0);
                    var divide = new Border { Width = 1, Background = Edge, HorizontalAlignment = HorizontalAlignment.Right };
                    pair.Children.Add(divide);
                    var second = MeterTile(values[i+1], now);
                    second.Margin = new Thickness(10,0,0,0);
                    Grid.SetColumn(second,1); pair.Children.Add(second);
                }
                rows.Children.Add(pair);
            }
        }
        private StackPanel MeterTile(Quota q, long now) {
            bool fresh = q.Reset <= 0 || q.Reset > now;
            double percent = used ? q.Used : 100 - q.Used;
            string display = fresh ? String.Format(CultureInfo.CurrentCulture, "{0:0.#}%", percent) : "-";
            string timing = fresh ? (q.Reset > 0 ? Dashboard.ResetIn(q.Reset - now) : "") : "Waiting for fresh reading";
            var tile = new StackPanel();
            AutomationProperties.SetName(tile, q.Name + ", " + display + (fresh ? (used ? " used, " : " left, ") : ", ") + timing);
            if (q.Reset > now) tile.ToolTip = DateTimeOffset.FromUnixTimeSeconds(q.Reset).LocalDateTime.ToString("f");

            var measure = new DockPanel();
            if (fresh && q.Name.Length <= 10) {
                var mode = Line(used ? "used" : "left", 11, Quiet, true);
                mode.Margin = new Thickness(3,3,0,0);
                DockPanel.SetDock(mode,Dock.Right); measure.Children.Add(mode);
            }
            var value = Line(display, 16, Ink, true);
            DockPanel.SetDock(value,Dock.Right); measure.Children.Add(value);
            var label = Line(q.Name, 12, Ink, true);
            label.Margin = new Thickness(0,2,3,0);
            label.TextWrapping = TextWrapping.Wrap;
            measure.Children.Add(label);
            tile.Children.Add(measure);

            var track = new Grid { Height = 4, Margin = new Thickness(0,4,0,4) };
            track.Children.Add(new Border { Background = contrast ? Edge : Solid(light ? "#200B2033" : "#2CDEEEFF"),
                CornerRadius = new CornerRadius(2) });
            if (fresh) {
                var fill = new Border { CornerRadius = new CornerRadius(2),
                    Background = q.Used >= 80 && !contrast ? Solid(light ? "#A84A06" : "#FFB254") : Accent };
                PanelMotion.Meter(fill, q, percent, !test && !systemView);
                track.Children.Add(fill);
            }
            tile.Children.Add(track);
            if (timing.Length > 0) {
                var hint = Line(timing, 11, Quiet, false);
                hint.TextWrapping = TextWrapping.Wrap;
                tile.Children.Add(hint);
            }
            return tile;
        }
        private void PaintHermes() {
            var card = Section("Hermes Agent", "Local session");
            if (hermes != null) {
                card.Children.Add(Line(String.Format("{0:N0} tokens", hermes.Total), 17, Ink, true));
                var line = Line(String.Format("Input {0:N0}  ·  Output {1:N0}  ·  Cache {2:N0}",
                    hermes.Input, hermes.Output, hermes.Cache), 12, Quiet, false);
                line.TextWrapping = TextWrapping.Wrap;
                card.Children.Add(line);
                var timing = Line(String.Format("Started {0:g}  ·  Read {1:t}  ·  Not a quota",
                    hermes.StartedUtc.ToLocalTime(), hermes.ReadUtc.ToLocalTime()), 11, Quiet, false);
                timing.TextWrapping = TextWrapping.Wrap;
                card.Children.Add(timing);
            } else {
                var note = Line(hermesTried ?
                    "No compatible local reading. Start a Hermes session, then try again." :
                    "Read the newest session’s token counts and start time from local state.db. No messages or account quota.",
                    12, Quiet, false);
                note.TextWrapping = TextWrapping.Wrap;
                card.Children.Add(note);
            }
            var actions = new StackPanel {Orientation = Orientation.Horizontal, Margin = new Thickness(0,8,0,0)};
            var load = ActionButton(hermesReading ? "Reading..." : hermes == null ? "Read counts" : "Read again", 110, false);
            load.IsEnabled = !hermesReading;
            AutomationProperties.SetName(load, "Read token counts from the latest local Hermes session");
            load.Click += async delegate {
                if (test || hermesReading || exiting) return;
                hermesReading = true;
                load.IsEnabled = false; load.Content = "Reading...";
                try {
                    hermes = await Task.Run(() => HermesUsage.ReadLatest(HermesUsage.Home()));
                    hermesTried = true;
                } finally {
                    hermesReading = false;
                    if (!exiting) { providerView = null; PaintProviders(); }
                }
            };
            actions.Children.Add(load);
            if (hermes != null) {
                var clear = ActionButton("Clear", 74, false);
                clear.IsEnabled = !hermesReading;
                AutomationProperties.SetName(clear, "Forget the displayed Hermes counts without changing Hermes");
                clear.Click += delegate {
                    if (hermesReading) return;
                    hermes = null; hermesTried = false; providerView = null; PaintProviders();
                };
                actions.Children.Add(clear);
            }
            card.Children.Add(actions);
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
            if (detected.Contains("Hermes Agent")) PaintHermes();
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
            if (detected.Contains("Devin")) DevinSection(url => {
                if (test) return;
                var process = System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(url) { UseShellExecute = true });
                if (process != null) process.Dispose();
            });
            var extra=detected.Where(x => x != "Claude Code" && x != "Antigravity" && x != "DeepSeek Harness"
                && x != "Devin" && x != "Hermes Agent").ToArray();
            if (extra.Length > 0) {
                var inventory=Section("Also detected", "No quota reader");
                var list=Line(String.Join("  •  ",extra), 12, Quiet, false);
                list.TextWrapping=TextWrapping.Wrap;
                inventory.Children.Add(list);
            }
            if (!systemView) scroll.ScrollToVerticalOffset(offset);
        }
        private Button DevinSection(Action<string> browse) {
            // Account usage is only opened at the user's request. Local detection is not a sign-in.
            const string address = "https://app.devin.ai/settings/usage";
            var rows = Section("Devin", "Detected");
            var body = new DockPanel();
            var usage = ActionButton("View usage", 105, false);
            usage.Margin = new Thickness(10,0,0,0);
            usage.ToolTip = address;
            AutomationProperties.SetName(usage, "Open Devin usage and limits in your browser");
            DockPanel.SetDock(usage, Dock.Right);
            body.Children.Add(usage);
            var hint = Line("No live quota here. Use /stats in Devin CLI for session totals.", 12, Quiet, false);
            hint.TextWrapping = TextWrapping.Wrap;
            body.Children.Add(hint);
            rows.Children.Add(body);
            usage.Click += delegate {
                try { browse(address); }
                catch (System.ComponentModel.Win32Exception) { hint.Text = "Open in a browser: " + address; }
                catch (InvalidOperationException) { hint.Text = "Open in a browser: " + address; }
            };
            return usage;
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
            if (!test) OpenAnimated();
            if (DateTime.UtcNow - lastRead >= TimeSpan.FromMinutes(5)) {
                var ignored = Reload();
            } else {
                var ignored = ReadLocalSamples();
            }
        }
        public void CloseForExit() { exiting=true; Close(); }
        private void OpenAnimated() {
            if (sheet.IsGlass) PanelMotion.Open(sheet, chrome);
            else PanelMotion.Reset(sheet);
        }
        private void HideAnimated() {
            if (exiting || !IsVisible) return;
            if (sheet.IsGlass) PanelMotion.Close(sheet, Hide, chrome);
            else { PanelMotion.Reset(sheet); Hide(); }
        }
        private void UpdateModeButton(Button button, bool selected) {
            button.Foreground = selected ? SelectedInk : Ink;
            button.Background = selected ? Selected : ((button == modeLeft || button == modeUsed) && !contrast ? Brushes.Transparent : Pill);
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
            var proof = new PanelMaterial();
            int lastAlpha = 0;
            foreach (var setting in new[] { GlassLevel.Clear, GlassLevel.Balanced, GlassLevel.Frosted }) {
                proof.SetMaterial(light, false, true, setting);
                int alpha = ((SolidColorBrush)proof.Background).Color.A;
                if (!proof.IsGlass || alpha <= lastAlpha || alpha == 255)
                    throw new Exception("Glass levels must progressively strengthen the backdrop");
                lastAlpha = alpha;
                proof.SetMaterial(light, false, false, setting);
                if (proof.IsGlass || ((SolidColorBrush)proof.Background).Color.A != 255)
                    throw new Exception("Reduced transparency must be opaque");
                proof.SetMaterial(light, true, true, setting);
                if (proof.IsGlass || ((SolidColorBrush)proof.Background).Color.A != 255)
                    throw new Exception("High contrast must be opaque");
            }
            if (Icon == null) throw new Exception("Missing dashboard icon");
            VerifyDevin();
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
            detected.Add("Hermes Agent"); PaintProviders();
            if (VisualText(providers).Count(text => text.Contains("Hermes Agent")) != 1)
                throw new Exception("Hermes duplicated or missing");
            hermes = new HermesUsage { Input = 8, Output = 2, Cache = 1, Total = 11, StartedUtc=DateTime.UtcNow, ReadUtc=DateTime.UtcNow };
            providerView=null; PaintProviders();
            if (!VisualText(providers).Contains("11 tokens")) throw new Exception("Hermes session counters");
            hermes=null; detected.Remove("Hermes Agent"); PaintProviders();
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
        private void VerifyDevin() {
            var names = new HashSet<string>(new[] { "Devin Helper", "Windsurf", "Devin Desktop Beta" }, StringComparer.OrdinalIgnoreCase);
            if (ToolInventory.Match(names, name => name == "windsurf").Contains("Devin"))
                throw new Exception("False positive Devin detection");
            names.Clear();
            if (!ToolInventory.Match(names, name => name == "devin").SequenceEqual(new[] { "Devin" }))
                throw new Exception("Missing standalone Devin CLI");
            names.Add("DEVIN DESKTOP (user)");
            if (!ToolInventory.Match(names, name => false).SequenceEqual(new[] { "Devin" }))
                throw new Exception("Missing standalone Devin Desktop");
            var original = detected;
            detected = ToolInventory.Match(names, name => name == "devin");
            PaintProviders();
            var labels = VisualText(providers).ToArray();
            if (labels.Count(x => x == "Devin") != 1 || !labels.Any(x => x.Contains("/stats")) || labels.Contains("Also detected"))
                throw new Exception("Devin needs a single card with a session usage hint");
            var mark = ProviderMarks.Create("Devin", Ink) as System.Windows.Shapes.Path;
            if (mark == null || mark.Data.Bounds.Width < 20 || mark.Data.Bounds.Height < 23)
                throw new Exception("Missing or incomplete Devin mark");
            detected = original;
            PaintProviders();
            if (VisualText(providers).Contains("Devin")) throw new Exception("Stale Devin card");

            // Exercise click routing and browser failure without launching a browser.
            int clicks = 0;
            var button = DevinSection(url => {
                if (url != "https://app.devin.ai/settings/usage") throw new Exception("Unexpected Devin destination");
                if (++clicks > 1) throw new System.ComponentModel.Win32Exception();
            });
            if (clicks != 0) throw new Exception("Passive Devin access");
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if (clicks != 1) throw new Exception("Missing Devin click action");
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if (!VisualText(providers).Any(x => x.Contains("https://app.devin.ai/settings/usage")))
                throw new Exception("Missing Devin browser fallback");
            providers.Children.RemoveAt(providers.Children.Count - 1);
        }

        private static IEnumerable<string> VisualText(DependencyObject root) {
            var line=root as TextBlock;
            if (line != null) yield return line.Text;
            int n=VisualTreeHelper.GetChildrenCount(root);
            for(int i=0;i<n;i++) foreach(string text in VisualText(VisualTreeHelper.GetChild(root,i))) yield return text;
        }
    }
}
