using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace AIUsages.Windows {
    internal enum GlassLevel { Clear, Balanced, Frosted }
    internal interface IGlassSurface {
        void SetAppearance(bool light, GlassLevel level);
    }
    internal static class Glass {
        internal static GlassLevel ReadLevel() {
            try {
                var value = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\AI Usages", "WindowsGlass", 1);
                if (value is int && (int)value >= 0 && (int)value <= 2) return (GlassLevel)(int)value;
            } catch (System.Security.SecurityException) { }
              catch (UnauthorizedAccessException) { }
              catch (System.IO.IOException) { }
            return GlassLevel.Balanced;
        }
        internal static void SaveLevel(GlassLevel level) {
            try { Microsoft.Win32.Registry.SetValue(@"HKEY_CURRENT_USER\Software\AI Usages", "WindowsGlass", (int)level); }
            catch (System.Security.SecurityException) { }
            catch (UnauthorizedAccessException) { }
            catch (System.IO.IOException) { }
        }
        internal static bool Light {
            get {
                return Convert.ToInt32(Microsoft.Win32.Registry.GetValue(
                    @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                    "AppsUseLightTheme", 0)) == 1;
            }
        }
        internal static Color Ink(bool light) { return light ? Color.FromArgb(20, 33, 61) : Color.FromArgb(246, 251, 255); }
        internal static Color Muted(bool light) { return light ? Color.FromArgb(48, 62, 88) : Color.FromArgb(194, 211, 233); }
        internal static Color Base(bool light) { return light ? Color.FromArgb(220, 234, 248) : Color.FromArgb(17, 27, 46); }

        internal static GraphicsPath Round(RectangleF bounds, float radius) {
            var path = new GraphicsPath();
            float d = Math.Min(radius * 2, Math.Min(bounds.Width, bounds.Height));
            if (d <= 0) return path;
            path.AddArc(bounds.Left, bounds.Top, d, d, 180, 90);
            path.AddArc(bounds.Right - d, bounds.Top, d, d, 270, 90);
            path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
            path.AddArc(bounds.Left, bounds.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }
        private static void Glow(Graphics graphics, RectangleF bounds, Color center) {
            using (var path = new GraphicsPath()) {
                path.AddEllipse(bounds);
                using (var brush = new PathGradientBrush(path)) {
                    brush.CenterColor = center;
                    brush.SurroundColors = new[] { Color.FromArgb(0, center) };
                    graphics.FillPath(brush, path);
                }
            }
        }
        internal static void Canvas(Graphics g, Rectangle bounds, bool light) {
            if (bounds.Width <= 0 || bounds.Height <= 0) return;
            using (var fill = new LinearGradientBrush(bounds, Base(light),
                light ? Color.FromArgb(244, 236, 250) : Color.FromArgb(18, 19, 40), 125f))
                g.FillRectangle(fill, bounds);
            Glow(g, new RectangleF(bounds.Width * -.38f, bounds.Height * -.32f,
                bounds.Width * 1.55f, bounds.Height * .99f),
                light ? Color.FromArgb(160, 151, 211, 252) : Color.FromArgb(132, 41, 100, 156));
            Glow(g, new RectangleF(bounds.Width * .18f, bounds.Height * .27f,
                bounds.Width * 1.36f, bounds.Height * .95f),
                light ? Color.FromArgb(122, 189, 173, 237) : Color.FromArgb(101, 92, 64, 151));
        }
        internal static void Surface(Graphics g, RectangleF rect, float radius, bool light, bool selected, float interactive, GlassLevel level = GlassLevel.Balanced) {
            if (rect.Width < 2 || rect.Height < 2) return;
            var state = g.Save();
            g.SmoothingMode = SmoothingMode.AntiAlias;
            int density = level == GlassLevel.Frosted ? (light ? 45 : 49) : level == GlassLevel.Clear ? -24 : 0;
            int top = selected ? (light ? 220 : 148) : (light ? 121 : 40) + density;
            int bottom = selected ? (light ? 182 : 89) : Math.Max(5, (light ? 55 : 14) + density);
            using (var shape = Round(rect, radius))
            using (var fill = new LinearGradientBrush(rect,
                Color.FromArgb(top + (int)(interactive * 29),
                    selected ? (light ? Color.White : Color.FromArgb(85, 153, 225)) : Color.White),
                Color.FromArgb(bottom,
                    light ? (selected ? Color.FromArgb(82, 154, 238) : Color.White) :
                        (selected ? Color.FromArgb(57, 99, 177) : Color.White)), 115f))
            using (var edge = new LinearGradientBrush(rect,
                Color.FromArgb(selected || light ? 239 : 132, Color.White),
                Color.FromArgb(light ? 105 : 61, light ? Color.FromArgb(126, 151, 198) : Color.FromArgb(152, 181, 235)), 103f))
            using (var pen = new Pen(edge, 1f)) {
                g.FillPath(fill, shape);
                g.DrawPath(pen, shape);
                g.SetClip(shape, CombineMode.Intersect);
                Glow(g, new RectangleF(rect.X - rect.Width * .09f, rect.Y - rect.Height * .22f,
                    rect.Width * .99f, rect.Height * .47f), Color.FromArgb(light ? 57 : 28, Color.White));
            }
            g.Restore(state);
        }
        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SystemParametersInfo(uint action, uint param, out int result, uint flags);
        internal static bool AnimationsEnabled() {
            int enabled;
            return SystemParametersInfo(0x1042, 0, out enabled, 0) && enabled != 0;
        }
        [DllImport("dwmapi.dll")] private static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);
        internal static void Frame(IntPtr window, bool light) {
            int dark = !light && !SystemInformation.HighContrast ? 1 : 0, rounded = 2;
            DwmSetWindowAttribute(window, 20, ref dark, 4);
            DwmSetWindowAttribute(window, 33, ref rounded, 4);
        }
    }

    internal sealed class GlassCanvas : TableLayoutPanel, IGlassSurface {
        private bool light;
        private Bitmap backdrop;
        public void SetAppearance(bool value, GlassLevel level) {
            if (light != value && backdrop != null) { backdrop.Dispose(); backdrop = null; }
            light = value; Invalidate();
        }
        internal GlassCanvas(bool light) {
            this.light = light;
            DoubleBuffered = true;
            SetStyle(ControlStyles.ResizeRedraw, true);
        }
        internal void PaintLayer(Graphics graphics, Point offset) {
            if (SystemInformation.HighContrast) { graphics.Clear(SystemColors.Window); return; }
            if (Width < 1 || Height < 1) { graphics.Clear(Glass.Base(light)); return; }
            if (backdrop == null || backdrop.Size != ClientSize) {
                if (backdrop != null) backdrop.Dispose();
                backdrop = new Bitmap(Width, Height);
                using (var g = Graphics.FromImage(backdrop)) Glass.Canvas(g, ClientRectangle, light);
            }
            graphics.DrawImageUnscaled(backdrop, -offset.X, -offset.Y);
        }
        internal static void PaintBehind(Control control, Graphics graphics, bool light) {
            graphics.Clear(SystemInformation.HighContrast ? SystemColors.Window : Glass.Base(light));
            Control parent = control.Parent;
            Point offset = control.Location;
            while (parent != null) {
                var scene = parent as GlassCanvas;
                if (scene != null) { scene.PaintLayer(graphics, offset); return; }
                offset.Offset(parent.Location);
                parent = parent.Parent;
            }
        }
        protected override void OnPaintBackground(PaintEventArgs e) {
            PaintLayer(e.Graphics, Point.Empty);
        }
        protected override void Dispose(bool disposing) {
            if (disposing && backdrop != null) backdrop.Dispose();
            base.Dispose(disposing);
        }
    }
    internal sealed class GlassGroup : TableLayoutPanel, IGlassSurface {
        private bool light;
        private GlassLevel level = GlassLevel.Balanced;
        private readonly Timer slide;
        private readonly System.Diagnostics.Stopwatch clock = new System.Diagnostics.Stopwatch();
        private float position, start, destination;

        internal GlassGroup(bool light) {
            this.light = light;
            DoubleBuffered = true;
            SetStyle(ControlStyles.Opaque | ControlStyles.ResizeRedraw, true);
            slide = new Timer { Interval = 15 };
            slide.Tick += delegate {
                float t = Math.Min(1f, clock.ElapsedMilliseconds / 160f);
                if (!Glass.AnimationsEnabled() || SystemInformation.HighContrast || !Visible) t = 1;
                float tail = 1 - t;
                position = start + (destination - start) * (1 - tail * tail * tail);
                if (t >= 1f) { slide.Stop(); clock.Stop(); }
                Invalidate(true);
            };
        }
        public void SetAppearance(bool value, GlassLevel density) {
            light = value; level = density; Invalidate(true);
        }
        internal void SelectMode(bool used) {
            float target = used ? 1f : 0f;
            if (destination == target) return;
            destination = target;
            if (!Visible || !Glass.AnimationsEnabled() || SystemInformation.HighContrast) {
                slide.Stop(); clock.Stop(); position = destination; Invalidate(true); return;
            }
            start = position; clock.Restart(); slide.Start();
        }
        protected override void OnPaint(PaintEventArgs e) {
            GlassCanvas.PaintBehind(this, e.Graphics, light);
            PaintGlass(e.Graphics, Point.Empty);
        }
        internal void PaintGlass(Graphics graphics, Point offset) {
            if (SystemInformation.HighContrast) return;
            Glass.Surface(graphics, new RectangleF(1 - offset.X, 1 - offset.Y, Width - 3, Height - 3),
                Height / 2f, light, false, 0, level);
            float cell = Math.Max(0, Width - Padding.Horizontal) / 2f;
            Glass.Surface(graphics, new RectangleF(Padding.Left + cell * position + 1 - offset.X,
                Padding.Top + 1 - offset.Y, cell - 3, Height - Padding.Vertical - 3), Height / 2f, light, true, 0, level);
        }
        protected override void Dispose(bool disposing) {
            if (disposing && slide != null) slide.Dispose();
            base.Dispose(disposing);
        }
    }
    internal sealed class GlassCard : Panel, IGlassSurface {
        private bool light;
        private readonly Color hue;
        private GlassLevel level = GlassLevel.Balanced;
        public void SetAppearance(bool value, GlassLevel density) {
            light = value; level = density; Invalidate();
        }
        internal GlassCard(bool light, Color hue) {
            this.light = light; this.hue = hue;
            DoubleBuffered = true;
            SetStyle(ControlStyles.SupportsTransparentBackColor | ControlStyles.ResizeRedraw, true);
            BackColor = Color.Transparent;
        }
        protected override void OnPaintBackground(PaintEventArgs e) {
            base.OnPaintBackground(e);
            if (SystemInformation.HighContrast || Width < 4 || Height < 4) return;
            float scale = e.Graphics.DpiX / 96f;
            Glass.Surface(e.Graphics, new RectangleF(1, 1, Width - 3, Height - 4), 23 * scale, light, false, 0, level);
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            using (var brush = new SolidBrush(hue))
                e.Graphics.FillEllipse(brush, 16 * scale, 20 * scale, 8 * scale, 8 * scale);
        }
    }

    internal sealed class GlassButton : Button, IGlassSurface {
        private bool light;
        private readonly Timer transition;
        private GlassLevel level = GlassLevel.Balanced;
        internal bool GroupMember { get; set; }
        public void SetAppearance(bool value, GlassLevel density) {
            light = value; level = density; Invalidate();
        }
        private bool selected, hover, pressed;
        private float amount;

        internal bool Selected {
            set { if (selected != value) { selected = value; Invalidate(); } }
        }
        internal GlassButton(string caption, bool light) {
            this.light = light;
            Text = caption;
            FlatStyle = FlatStyle.Flat;
            FlatAppearance.BorderSize = 0;
            UseVisualStyleBackColor = false;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer
                | ControlStyles.Opaque | ControlStyles.ResizeRedraw, true);
            AccessibleName = caption;
            transition = new Timer { Interval = 15 };
            transition.Tick += delegate {
                float target = pressed ? 1f : hover ? .57f : 0f;
                amount += (target - amount) * .31f;
                if (Math.Abs(target - amount) < .025f) { amount = target; transition.Stop(); }
                Invalidate();
            };
        }
        private void Animate() {
            if (!Glass.AnimationsEnabled() || SystemInformation.HighContrast) {
                transition.Stop(); amount = pressed ? .56f : 0f; Invalidate();
            } else transition.Start();
        }
        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); hover = true; Animate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); hover = false; pressed = false; Animate(); }
        protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); if (e.Button == MouseButtons.Left) { pressed = true; Animate(); } }
        protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); pressed = false; Animate(); }
        protected override void OnMouseCaptureChanged(EventArgs e) { base.OnMouseCaptureChanged(e); if (!Capture) { pressed = false; Animate(); } }
        protected override void OnKeyDown(KeyEventArgs e) { base.OnKeyDown(e); if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter) { pressed = true; Animate(); } }
        protected override void OnKeyUp(KeyEventArgs e) { base.OnKeyUp(e); pressed = false; Animate(); }
        protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); pressed = false; Animate(); Invalidate(); }
        protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
        protected override void OnPaint(PaintEventArgs e) {
            var g = e.Graphics;
            var area = ClientRectangle;
            if (area.Width < 4 || area.Height < 4) return;
            // Paint every pixel from the same app-owned backdrop as the parent, not from
            // WinForms fake transparency or the OS stock button background.
            GlassCanvas.PaintBehind(this, g, light);
            var group = Parent as GlassGroup;
            if (group != null) group.PaintGlass(g, Location);
            if (SystemInformation.HighContrast) {
                using (var bg = new SolidBrush(selected ? SystemColors.Highlight : SystemColors.Window)) g.FillRectangle(bg, area);
                ControlPaint.DrawBorder(g, area, SystemColors.WindowText, ButtonBorderStyle.Solid);
            } else if (!GroupMember || amount > 0f) {
                float inset = 1 + amount * 1.6f;
                Glass.Surface(g, new RectangleF(inset, inset, Width - 1 - 2 * inset, Height - 1 - 2 * inset),
                    Height / 2f, light, selected && !GroupMember, amount, level);
            }
            var ink = SystemInformation.HighContrast ?
                (selected ? SystemColors.HighlightText : SystemColors.WindowText) : Glass.Ink(light);
            if (!Enabled) ink = SystemInformation.HighContrast ? SystemColors.GrayText : Glass.Muted(light);
            TextRenderer.DrawText(g, Text, Font, area, ink,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);
            if (Focused && ShowFocusCues) {
                area.Inflate(-5, -5);
                if (area.Width > 0 && area.Height > 0) ControlPaint.DrawFocusRectangle(g, area, ink, Color.Transparent);
            }
        }
        protected override void Dispose(bool disposing) {
            if (disposing && transition != null) transition.Dispose();
            base.Dispose(disposing);
        }
    }
}
