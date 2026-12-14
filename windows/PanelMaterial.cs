using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

namespace AIUsages.Windows {
    // One translucent pane. Its outline carries the light, not the content.
    // Windows composites the actual desktop; we never read, copy or blur it.
    internal sealed class PanelMaterial : Border {
        private const double Radius = 44;
        private readonly RadialGradientBrush glint = new RadialGradientBrush {
            MappingMode = BrushMappingMode.Absolute, RadiusX = 125, RadiusY = 125,
            GradientStops = { new GradientStop(Color.FromArgb(186,255,255,255),0),
                              new GradientStop(Color.FromArgb(0,255,255,255),1) }
        };
        private bool glass;
        internal bool IsGlass { get { return glass; } }
        private static readonly Point Parked = new Point(-300,-300);

        internal PanelMaterial() {
            CornerRadius = new CornerRadius(Radius);
            BorderThickness = new Thickness(1);
            glint.Center = glint.GradientOrigin = Parked;
            // Brush changes affect only the edge stroke. No render loop or global mouse hook.
            PreviewMouseMove += delegate(object sender, MouseEventArgs args) {
                if (!glass || !SystemParameters.ClientAreaAnimation || SystemParameters.HighContrast) return;
                var point = args.GetPosition(this);
                if ((point - glint.Center).LengthSquared >= 4)
                    glint.Center = glint.GradientOrigin = point;
            };
            MouseLeave += delegate { glint.Center = glint.GradientOrigin = Parked; };
        }

        internal void SetMaterial(bool light, bool contrast, bool transparent, GlassLevel level) {
            glass = transparent && !contrast;
            glint.Center = glint.GradientOrigin = Parked;
            int density = !glass ? 255 : level == GlassLevel.Clear ? (light ? 161 : 181) :
                level == GlassLevel.Frosted ? 232 : (light ? 189 : 201);
            Background = contrast ? SystemColors.WindowBrush : new SolidColorBrush(light ?
                Color.FromArgb((byte)density, 240,244,250) : Color.FromArgb((byte)density, 12,21,35));
            BorderBrush = contrast ? SystemColors.WindowTextBrush : new SolidColorBrush(
                Color.FromArgb(light ? (byte)72 : (byte)103, light ? (byte)0 : (byte)245,
                    light ? (byte)16 : (byte)249, light ? (byte)38 : (byte)255));
            InvalidateVisual();
        }

        // Continuous corner approximation: long tangents soften the transition
        // from each straight edge, while keeping a real transparent outer corner.
        private Geometry Outline(double inset) {
            double x = ActualWidth - inset, y = ActualHeight - inset;
            double r = Math.Min(Radius - inset, Math.Min(x-inset,y-inset) * .5);
            double t = r * .31;
            var shape = new StreamGeometry();
            using (var c = shape.Open()) {
                c.BeginFigure(new Point(inset+r, inset), true, true);
                c.LineTo(new Point(x-r, inset), true, false);
                c.BezierTo(new Point(x-t,inset), new Point(x,inset+t), new Point(x,inset+r), true, false);
                c.LineTo(new Point(x,y-r), true, false);
                c.BezierTo(new Point(x,y-t), new Point(x-t,y), new Point(x-r,y), true, false);
                c.LineTo(new Point(inset+r,y), true, false);
                c.BezierTo(new Point(inset+t,y), new Point(inset,y-t), new Point(inset,y-r), true, false);
                c.LineTo(new Point(inset,inset+r), true, false);
                c.BezierTo(new Point(inset,inset+t),new Point(inset+t,inset),new Point(inset+r,inset),true,false);
            }
            shape.Freeze();
            return shape;
        }

        protected override void OnRender(DrawingContext dc) {
            if (ActualWidth < 16 || ActualHeight < 16) return;
            var perimeter = Outline(.5);
            if (!glass) { dc.DrawGeometry(Background, new Pen(BorderBrush, 1), perimeter); return; }
            dc.DrawGeometry(Background, new Pen(new SolidColorBrush(Color.FromArgb(106,5,14,29)), 1), perimeter);
            // Very thin bright shoulder with a darker edge. Nothing washes out
            // the desktop in the centre or applies opacity to the text.
            var rim = new LinearGradientBrush {
                StartPoint = new Point(0,0), EndPoint = new Point(.82,1),
                GradientStops = {
                    new GradientStop(Color.FromArgb(208,255,255,255),0),
                    new GradientStop(Color.FromArgb(85,223,239,255),.24),
                    new GradientStop(Color.FromArgb(16,209,225,246),.49),
                    new GradientStop(Color.FromArgb(40,225,240,251),.75),
                    new GradientStop(Color.FromArgb(157,243,252,255),1)
                }
            };
            var lip = Outline(1.5);
            dc.DrawGeometry(null, new Pen(rim, 1.25), lip);
            dc.DrawGeometry(null, new Pen(new SolidColorBrush(Color.FromArgb(19,218,235,255)), 3.5), Outline(3.75));
            dc.DrawGeometry(null, new Pen(glint, 1.75), lip);
        }
    }

    // The same monochrome vector assets as the macOS build, embedded
    // in the portable executable. No runtime file paths or icon downloads.
    internal static class ProviderMarks {
        private static readonly Dictionary<string, Geometry> cache = new Dictionary<string, Geometry>();
        internal static FrameworkElement Create(string provider, Brush ink) {
            string key = provider == "Claude Code" ? "Claude" : provider;
            Geometry g;
            if (!cache.TryGetValue(key, out g)) {
                using (var resource = typeof(ProviderMarks).Assembly.GetManifestResourceStream("brand." + key)) {
                    if (resource == null) return null;
                    using (var reader = System.Xml.XmlReader.Create(resource)) {
                        // Devin's mark consists of three distinct paths in the same view box.
                        var paths = new GeometryGroup { FillRule = FillRule.Nonzero };
                        while (reader.ReadToFollowing("path"))
                            paths.Children.Add(Geometry.Parse("F1 " + reader.GetAttribute("d")));
                        if (paths.Children.Count == 0) return null;
                        g = paths.Children.Count == 1 ? paths.Children[0] : paths;
                        g.Freeze();
                        cache[key] = g;
                    }
                }
            }
            return new System.Windows.Shapes.Path { Width=17, Height=17, Data=g, Fill=ink, Stretch=Stretch.Uniform,
                VerticalAlignment=VerticalAlignment.Center, Margin=new Thickness(0,0,8,0), IsHitTestVisible=false };
        }
    }
}
