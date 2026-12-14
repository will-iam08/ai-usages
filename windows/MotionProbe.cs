using System;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

namespace AIUsages.Windows {
    // Standalone WPF dispatcher check. This process never opens a provider, reads a
    // cache, registers a tray icon, captures the desktop or changes system settings.
    internal static class MotionProbe {
        private sealed class Control : Button {
            public void Press(bool value) { IsPressed = value; }
        }
        private static void Check(bool ok, string message) {
            if (!ok) throw new Exception(message);
        }
        private static void Pump(int ms) {
            var frame = new DispatcherFrame();
            var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(ms) };
            timer.Tick += delegate { timer.Stop(); frame.Continue = false; };
            timer.Start();
            Dispatcher.PushFrame(frame);
        }
        private static void Wait(Func<bool> condition, string message) {
            var time = Stopwatch.StartNew();
            while (!condition() && time.ElapsedMilliseconds < 2000) Pump(12);
            Check(condition(), message);
        }

        [STAThread]
        private static int Main() {
            var button = new Control { Content = "Switch" };
            var page = new Border { Child = button };
            var body = new Grid();
            body.Children.Add(page);
            var sheet = new Border { Child = body };
            var window = new Window { ShowActivated = false, ShowInTaskbar = false, WindowStyle = WindowStyle.None,
                Left = SystemParameters.VirtualScreenLeft - 400, Top = SystemParameters.VirtualScreenTop - 400,
                Height = 160, Width = 220, Content = sheet };
            try {
                PanelMotion.Attach(button);
                window.Show();
                Pump(80);
                int hides = 0;
                Action hide = delegate { hides++; };
                var reading = new object();
                var meter = new Border();
                Func<bool> settled = () => sheet.Opacity == 1 && body.RenderTransform.Value.OffsetY == 0;

                PanelMotion.ReduceMotion = true;
                PanelMotion.Open(sheet, body);
                PanelMotion.Switch(page, true);
                PanelMotion.Meter(meter, reading, 100, true);
                PanelMotion.Meter(meter, reading, 0, true);
                button.Press(true);
                PanelMotion.Close(sheet, hide, body);
                Check(hides == 1 && settled() && page.RenderTransform.Value.IsIdentity &&
                    meter.RenderTransform.Value.M11 == 0 && button.RenderTransform.Value.IsIdentity, "Reduce Motion must settle immediately");
                button.Press(false);
                Console.WriteLine("PASS: immediate reduced-motion routes, presses, fills and close.");
                PanelMotion.ReduceMotion = false;
                if (!SystemParameters.ClientAreaAnimation || SystemParameters.HighContrast) {
                    Console.WriteLine("SKIP: motion checks need an animation-enabled, non-high-contrast desktop.");
                    return 2;
                }

                PanelMotion.Open(sheet, body);
                Wait(() => sheet.Opacity < 1 && body.RenderTransform.Value.OffsetY < 0, "No opening lift");
                Wait(settled, "Open did not settle");
                for (int i = 0; i < 5; i++) {
                    PanelMotion.Close(sheet, hide, body);
                    Wait(() => sheet.Opacity < .96 && sheet.Opacity > 0, "No intermediate close frame");
                    var before = sheet.Opacity;
                    PanelMotion.Open(sheet, body);
                    Check(Math.Abs(sheet.Opacity - before) < .01, "Reopening jumped");
                    Wait(settled, "Reopening did not settle");
                    Check(hides == 1 && window.Opacity == 1, "Stale close fired or window opacity changed");
                }

                for (int i = 0; i < 10; i++) {
                    PanelMotion.Switch(page, true);
                    Wait(() => page.RenderTransform.Value.OffsetX > 0 && page.RenderTransform.Value.OffsetX < 32, "No forward slide");
                    double undone = 32 - page.RenderTransform.Value.OffsetX;
                    PanelMotion.Switch(page, false);
                    Wait(() => page.RenderTransform.Value.OffsetX < 0, "Reversal moved the wrong way");
                    Check(Math.Abs(page.RenderTransform.Value.OffsetX) <= undone + .1, "Reversal restarted a full slide");
                    Pump(25);
                }
                Wait(() => page.RenderTransform.Value.IsIdentity && page.Opacity == 1, "Page did not settle");
                PanelMotion.Meter(meter, reading, 100, true);
                Wait(() => meter.RenderTransform.Value.M11 > 0 && meter.RenderTransform.Value.M11 < 1, "No fill motion");
                double width = meter.RenderTransform.Value.M11;
                var other = new Border();
                PanelMotion.Meter(other, reading, 0, true);
                Check(Math.Abs(other.RenderTransform.Value.M11 - width) < .01, "Rebuilt meter jumped");
                Wait(() => other.RenderTransform.Value.M11 == 0, "Fill did not reach zero");
                button.Press(true);
                Wait(() => button.RenderTransform.Value.M11 == .95, "No press response");
                button.Press(false);
                Wait(() => button.RenderTransform.Value.IsIdentity, "Press did not release");
                button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                Wait(() => button.RenderTransform.Value.M11 < 1, "No selection pulse");
                Wait(() => button.RenderTransform.Value.IsIdentity, "Selection stuck");
                PanelMotion.Close(sheet, hide, body);
                PanelMotion.Close(sheet, hide, body);
                Wait(() => hides == 2 && settled(), "Final close did not settle");
                Pump(220);
                Check(hides == 2, "Close fired more than once");
                Console.WriteLine("PASS: 5 interrupted closes, 20 route transitions, reversed fill, press and selection, single final close.");
                return 0;
            } catch (Exception e) {
                Console.Error.WriteLine(e);
                return 1;
            } finally { window.Close(); }
        }
    }
}
