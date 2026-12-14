using System;
using System.Runtime.CompilerServices;
using System.Windows;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace AIUsages.Windows {
    // WPF equivalents of GlassPanelMotion in MenuBarController.swift. Only the sheet
    // fades; its contents lift inside a stationary frame. No layout or window tweens.
    internal static class PanelMotion {
        private static readonly KeySpline Opening = Curve(.18,.84,.36,1);
        private static readonly KeySpline Closing = Curve(.35,0,.70,1);
        private static readonly KeySpline Route = Curve(.20,.80,.30,1);
        private static readonly KeySpline Control = Curve(0,0,.58,1);
        private const int OpenMs = 250, CloseMs = 180, RouteMs = 250;
        private const double RouteDistance = 32;
        private static bool Enabled {
            get {
#if MOTION_PROBE
                if (ReduceMotion) return false;
#endif
                return SystemParameters.ClientAreaAnimation && !SystemParameters.HighContrast;
            }
        }
#if MOTION_PROBE
        // Exercises the accessibility path without changing the computer's preferences.
        internal static bool ReduceMotion;
#endif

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

        private static State Get(UIElement view, UIElement body = null) {
            var state = (State)view.GetValue(MotionProperty);
            if (state != null) return state;
            state = new State();
            var target = body ?? view;
            var transforms = new TransformGroup();
            var original = target.RenderTransform;
            if (original != null && !original.Value.IsIdentity) transforms.Children.Add(original);
            transforms.Children.Add(state.Scale);
            transforms.Children.Add(state.Offset);
            target.RenderTransformOrigin = new Point(.5, .5);
            target.RenderTransform = transforms;
            view.SetValue(MotionProperty, state);
            view.IsVisibleChanged += delegate(object sender, DependencyPropertyChangedEventArgs args) {
                if (!(bool)args.NewValue) Reset((UIElement)sender);
            };
            return state;
        }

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
        private static KeySpline Curve(double x1, double y1, double x2, double y2) {
            var curve = new KeySpline(x1,y1,x2,y2);
            curve.Freeze();
            return curve;
        }
        private static KeyTime At(int ms) { return KeyTime.FromTimeSpan(TimeSpan.FromMilliseconds(ms)); }
        private static DoubleAnimationUsingKeyFrames Tween(double from, double to, int ms, KeySpline curve, bool hold = false) {
            var animation = new DoubleAnimationUsingKeyFrames { FillBehavior = hold ? FillBehavior.HoldEnd : FillBehavior.Stop };
            animation.KeyFrames.Add(new DiscreteDoubleKeyFrame(from, At(0)));
            animation.KeyFrames.Add(new SplineDoubleKeyFrame(to, At(ms), curve));
            return animation;
        }

        // Start replacements at the actual on-screen pose. Only the current close
        // generation may hide the sheet if the user clicks its shortcut again.
        internal static void Open(UIElement sheet, UIElement body = null) {
            if (sheet is Window || body is Window) return;
            if (!Enabled) { Reset(sheet); return; }
            var state = Get(sheet, body);
            if (state.Opened && !state.Closing) return;
            bool reversing = state.Closing;
            state.Revision++;
            state.Closing = false;
            state.Opened = true;
            state.Offset.BeginAnimation(TranslateTransform.YProperty, Tween(reversing ? state.Offset.Y : -6, 0, OpenMs, Opening));
            sheet.BeginAnimation(UIElement.OpacityProperty, Tween(reversing ? sheet.Opacity : .32, 1, OpenMs, Opening));
        }

        internal static void Close(UIElement sheet, Action hide, UIElement body = null) {
            if (sheet is Window || body is Window || !sheet.IsVisible || !Enabled) { Reset(sheet); hide(); return; }
            var state = Get(sheet, body);
            if (state.Closing) return;
            state.Closing = true;
            int revision = ++state.Revision;
            state.Offset.BeginAnimation(TranslateTransform.YProperty, Tween(state.Offset.Y, -4, CloseMs, Closing, true));
            var fade = Tween(sheet.Opacity, 0, CloseMs, Closing, true);
            fade.Completed += delegate {
                if (state.Revision != revision || !state.Closing) return;
                hide();
                if (state.Revision == revision) Reset(sheet);
            };
            sheet.BeginAnimation(UIElement.OpacityProperty, fade);
        }

        internal static void Switch(UIElement content, bool forward) {
            if (content is Window || !content.IsVisible || !Enabled) { Reset(content); return; }
            var state = Get(content);
            // The views are one route distance apart. A reversal after travelling
            // only six points should undo six points, not restart a full slide.
            double x = state.Offset.X + (forward ? RouteDistance : -RouteDistance);
            x = Math.Max(-RouteDistance, Math.Min(RouteDistance, x));
            state.Offset.BeginAnimation(TranslateTransform.XProperty, Tween(x, 0, RouteMs, Route));
            content.BeginAnimation(UIElement.OpacityProperty, Tween(1 - .38 * Math.Abs(x) / RouteDistance, 1, RouteMs, Route));
        }

        // A mode flip rebuilds provider labels, but the Quota objects survive. Reuse
        // each fill's transform across those rebuilds, not a stale percentage or a
        // row number that can belong to another provider after a refresh.
        private static readonly ConditionalWeakTable<object, ScaleTransform> fills = new ConditionalWeakTable<object, ScaleTransform>();
        internal static void Meter(UIElement fill, object reading, double percent, bool animate) {
            double target = Math.Max(0, Math.Min(100, percent)) / 100;
            var scale = fills.GetValue(reading, delegate { return new ScaleTransform(target, 1); });
            fill.RenderTransformOrigin = new Point(0,.5);
            fill.RenderTransform = scale;
            if (!animate || !Enabled) {
                scale.BeginAnimation(ScaleTransform.ScaleXProperty, null);
                scale.ScaleX = target;
            } else if ((double)scale.GetAnimationBaseValue(ScaleTransform.ScaleXProperty) != target) {
                double from = scale.ScaleX;
                scale.ScaleX = target;
                scale.BeginAnimation(ScaleTransform.ScaleXProperty, Tween(from, target, 220, Route));
            }
        }

        internal static void Attach(ButtonBase button) {
            var state = Get(button);
            if (state.Wired) return;
            state.Wired = true;
            // Native IsPressed covers capture, touch cancellation and Space. Keep
            // hover at natural size, matching the Mac TactileButtonStyle.
            BindingOperations.SetBinding(button, PressedProperty, new Binding {
                RelativeSource = RelativeSource.Self, Path = new PropertyPath(ButtonBase.IsPressedProperty),
                Mode = BindingMode.OneWay
            });
            button.IsEnabledChanged += delegate { if (!button.IsEnabled) Reset(button); };
            button.Click += delegate {
                // A fast click, Enter or UI Automation can finish before a press
                // frame is drawn. Give that input the native selection pulse too.
                if (!button.IsVisible || !button.IsEnabled || button.IsPressed || !Enabled || state.Scale.ScaleX < .985) return;
                var pulse = Tween(state.Scale.ScaleX, .965, 80, Control);
                pulse.KeyFrames.Add(new SplineDoubleKeyFrame(1, At(240), Opening));
                Scale(state, pulse);
            };
        }
        private static void Scale(State state, DoubleAnimationUsingKeyFrames animation) {
            state.Scale.BeginAnimation(ScaleTransform.ScaleXProperty, animation);
            state.Scale.BeginAnimation(ScaleTransform.ScaleYProperty, animation);
        }
        private static void ButtonChanged(DependencyObject sender, DependencyPropertyChangedEventArgs args) {
            var button = (ButtonBase)sender;
            if (!button.IsVisible || !button.IsEnabled || !Enabled) { Reset(button); return; }
            var state = Get(button);
            bool pressed = button.IsPressed;
            Scale(state, Tween(state.Scale.ScaleX, pressed ? .95 : 1, pressed ? 90 : 180, Control, pressed));
        }
    }
}
