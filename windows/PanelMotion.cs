using System;
using System.Windows;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace AIUsages.Windows {
    // Only transform the visual layer. No layout changes, window opacity, polling or global event subscriptions.
    internal static class PanelMotion {
        private static bool Enabled {
            get { return SystemParameters.ClientAreaAnimation && !SystemParameters.HighContrast; }
        }

        private sealed class State {
            internal readonly ScaleTransform Scale = new ScaleTransform();
            internal readonly TranslateTransform Offset = new TranslateTransform();
            internal bool Opened, Closing, Wired;
            internal int Revision;
        }
        private static readonly DependencyProperty MotionProperty = DependencyProperty.RegisterAttached(
            "Motion", typeof(State), typeof(PanelMotion), new PropertyMetadata(null));
        private static readonly DependencyProperty PressedProperty = DependencyProperty.RegisterAttached(
            "Pressed", typeof(bool), typeof(PanelMotion), new PropertyMetadata(false, ButtonChanged));

        private static State Get(UIElement view) {
            var state = (State)view.GetValue(MotionProperty);
            if (state != null) return state;
            state = new State();
            var transforms = new TransformGroup();
            var original = view.RenderTransform;
            if (original != null && !original.Value.IsIdentity) transforms.Children.Add(original);
            transforms.Children.Add(state.Scale);
            transforms.Children.Add(state.Offset);
            view.RenderTransformOrigin = new Point(.5, .5);
            view.RenderTransform = transforms;
            view.SetValue(MotionProperty, state);
            view.IsVisibleChanged += delegate(object sender, DependencyPropertyChangedEventArgs args) {
                if (!(bool)args.NewValue) Reset((UIElement)sender);
            };
            return state;
        }

        // Replacing a clock starts from its current presentation value; an interrupted close must never hide a reopened panel.
        internal static void Reset(UIElement view) {
            var state = (State)view.GetValue(MotionProperty);
            if (state == null) return;
            state.Revision++;
            state.Closing = state.Opened = false;
            state.Scale.BeginAnimation(ScaleTransform.ScaleXProperty, null);
            state.Scale.BeginAnimation(ScaleTransform.ScaleYProperty, null);
            state.Offset.BeginAnimation(TranslateTransform.XProperty, null);
            state.Offset.BeginAnimation(TranslateTransform.YProperty, null);
            if (!state.Wired) view.BeginAnimation(UIElement.OpacityProperty, null);
        }
        private static DoubleAnimation Tween(double from, double to, int ms, bool hold = false) {
            return new DoubleAnimation(from, to, TimeSpan.FromMilliseconds(ms)) {
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
                FillBehavior = hold ? FillBehavior.HoldEnd : FillBehavior.Stop
            };
        }
        private static void Scale(State state, double from, double to, int ms) {
            var zoom = Tween(from, to, ms, to != 1);
            state.Scale.BeginAnimation(ScaleTransform.ScaleXProperty, zoom);
            state.Scale.BeginAnimation(ScaleTransform.ScaleYProperty, zoom);
        }

        internal static void Open(UIElement view) {
            if (view is Window) return;
            var state = Get(view);
            if (state.Opened && !state.Closing) return;
            bool reversing = state.Closing;
            state.Revision++;
            state.Closing = false;
            state.Opened = true;
            if (!Enabled) { Reset(view); return; }
            Scale(state, reversing ? state.Scale.ScaleX : .982, 1, 225);
            state.Offset.BeginAnimation(TranslateTransform.YProperty, Tween(reversing ? state.Offset.Y : 9, 0, 225));
            view.BeginAnimation(UIElement.OpacityProperty, Tween(reversing ? view.Opacity : .38, 1, 165));
        }

        internal static void Close(UIElement view, Action hide) {
            if (view is Window || !view.IsVisible || !Enabled) { Reset(view); hide(); return; }
            var state = Get(view);
            if (state.Closing) return;
            state.Closing = true;
            int revision = ++state.Revision;
            Scale(state, state.Scale.ScaleX, .985, 115);
            state.Offset.BeginAnimation(TranslateTransform.YProperty, Tween(state.Offset.Y, 6, 115, true));
            var fade = Tween(view.Opacity, .05, 115, true);
            fade.Completed += delegate {
                if (state.Revision != revision || !state.Closing) return;
                Reset(view);
                hide();
            };
            view.BeginAnimation(UIElement.OpacityProperty, fade);
        }

        internal static void Switch(UIElement content, bool forward) {
            if (content is Window || !content.IsVisible || !Enabled) { Reset(content); return; }
            var state = Get(content);
            double x = state.Offset.X;
            if (Math.Abs(x) < .25) x = forward ? 13 : -13;
            state.Offset.BeginAnimation(TranslateTransform.XProperty, Tween(x, 0, 185));
            content.BeginAnimation(UIElement.OpacityProperty, Tween(content.Opacity < .995 ? content.Opacity : .72, 1, 145));
        }

        internal static void Attach(ButtonBase button) {
            var state = Get(button);
            if (state.Wired) return;
            state.Wired = true;
            // WPF IsPressed already handles mouse capture, touch cancellation and keyboard activation.
            BindingOperations.SetBinding(button, PressedProperty, new Binding {
                RelativeSource = RelativeSource.Self, Path = new PropertyPath(ButtonBase.IsPressedProperty),
                Mode = BindingMode.OneWay
            });
            button.MouseEnter += delegate { UpdateButton(button); };
            button.MouseLeave += delegate { UpdateButton(button); };
            button.IsKeyboardFocusedChanged += delegate { UpdateButton(button); };
            button.IsEnabledChanged += delegate { UpdateButton(button); };
        }
        private static void ButtonChanged(DependencyObject sender, DependencyPropertyChangedEventArgs args) {
            UpdateButton((ButtonBase)sender);
        }
        private static void UpdateButton(ButtonBase button) {
            if (!button.IsVisible || !button.IsEnabled || !Enabled) { Reset(button); return; }
            var state = Get(button);
            bool hot = button.IsMouseOver || button.IsKeyboardFocused;
            double target = button.IsPressed ? .958 : hot ? 1.024 : 1;
            Scale(state, state.Scale.ScaleX, target, button.IsPressed ? 75 : 155);
        }
        internal static void Select(ButtonBase button) {
            if (!button.IsLoaded) {
                button.Loaded -= SelectOnLoad;
                button.Loaded += SelectOnLoad;
                return;
            }
            if (!button.IsVisible || !button.IsEnabled || button.IsPressed || !Enabled) return;
            Scale(Get(button), .958, button.IsMouseOver || button.IsKeyboardFocused ? 1.024 : 1, 190);
        }
        private static void SelectOnLoad(object sender, RoutedEventArgs args) {
            var button = (ButtonBase)sender;
            button.Loaded -= SelectOnLoad;
            Select(button);
        }
    }
}
