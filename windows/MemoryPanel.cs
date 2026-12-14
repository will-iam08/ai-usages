using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;

namespace AIUsages.Windows {
    internal static class SystemMemory {
        [StructLayout(LayoutKind.Sequential)]
        private struct Status {
            public uint Size, Load;
            public ulong TotalPhysical, AvailablePhysical, TotalPageFile, AvailablePageFile, TotalVirtual, AvailableVirtual, Reserved;
        }
        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GlobalMemoryStatusEx(ref Status data);
        internal sealed class Reading {
            internal ulong Total, Available;
            internal double Percent { get { return Total == 0 ? 0 : Math.Min(100.0, Math.Max(0.0, (Total-Available)*100.0/Total)); } }
        }
        internal static Reading Read() {
            var s = new Status { Size = (uint)Marshal.SizeOf(typeof(Status)) };
            if (!GlobalMemoryStatusEx(ref s) || s.TotalPhysical == 0 || s.AvailablePhysical > s.TotalPhysical) return null;
            return new Reading { Total=s.TotalPhysical, Available=s.AvailablePhysical };
        }
        internal static List<Tuple<string,long>> ReadWorkingSets() {
            var values=new List<Tuple<string,long>>();
            foreach(var p in Process.GetProcesses()) {
                using(p) {
                    try {
                        string name=p.ProcessName;
                        long bytes=p.WorkingSet64;
                        if (!String.IsNullOrWhiteSpace(name) && bytes > 0) values.Add(Tuple.Create(name,bytes));
                    } catch (InvalidOperationException) { }
                      catch (Win32Exception) { }
                      catch (NotSupportedException) { }
                }
            }
            return values.OrderByDescending(x => x.Item2).ThenBy(x => x.Item1,StringComparer.OrdinalIgnoreCase).Take(6).ToList();
        }
        internal static string Size(ulong bytes) {
            const double GiB=1073741824.0;
            return bytes >= GiB ? String.Format("{0:0.0} GB",bytes/GiB)
                : String.Format("{0:0} MB",bytes/1048576.0);
        }
    }

    internal sealed class MemoryPanel : StackPanel {
        private readonly TextBlock current, availability, detail;
        private readonly StackPanel processes;
        private readonly Canvas canvas;
        private Brush ink, quiet, accent, line;
        private readonly Button taskButton;
        private readonly Queue<double> history=new Queue<double>();
        private DateTime lastProcesses;
        private bool loading;

        internal MemoryPanel(Brush ink, Brush quiet, Brush accent, Brush line, Button taskManager) {
            this.ink=ink; this.quiet=quiet; this.accent=accent; this.line=line;
            taskButton=taskManager;
            current=Label("Waiting for a memory sample",22,ink,true);
            availability=Label("",12,quiet,false);
            detail=Label("",12,quiet,false); detail.TextWrapping=TextWrapping.Wrap;
            canvas=new Canvas { Height=150,ClipToBounds=true,Margin=new Thickness(0,10,0,6),Background=Brushes.Transparent };
            canvas.SizeChanged += delegate { Plot(); };
            AutomationProperties.SetName(canvas,"Physical memory usage history");
            var overview=new StackPanel();
            overview.Children.Add(Label("Memory",16,ink,true));
            overview.Children.Add(current); overview.Children.Add(availability); overview.Children.Add(canvas);
            var legend=Label("Physical memory  \u2022  samples every 2s while this page is open",11,quiet,false);
            legend.TextWrapping=TextWrapping.Wrap;
            overview.Children.Add(legend);
            overview.Children.Add(detail); Children.Add(Card(overview));
            var rows=new StackPanel();
            rows.Children.Add(Label("Largest working sets",15,ink,true));
            var explanation=Label("RAM currently resident for each process. Shared memory can appear in more than one row.",11,quiet,false);
            explanation.TextWrapping=TextWrapping.Wrap; explanation.Margin=new Thickness(0,3,0,8);
            rows.Children.Add(explanation);
            processes=new StackPanel();
            processes.Children.Add(Label("Waiting for process list",12,quiet,false));
            rows.Children.Add(processes);
            taskManager.HorizontalAlignment=HorizontalAlignment.Left; taskManager.Margin=new Thickness(0,9,0,0);
            taskManager.Click += delegate {
                try { Process.Start(PathToTaskManager()); } catch (Win32Exception) {
                    detail.Text="Task Manager could not be opened. Press Ctrl + Shift + Esc.";
                }
            };
            rows.Children.Add(taskManager);
            Children.Add(Card(rows));
        }

        // Recolor an open monitor without resetting the 45-sample graph or its timers.
        internal void Recolor(Brush newInk, Brush newQuiet, Brush newAccent, Brush newLine, Button style) {
            foreach (Border card in Children) {
                var panel = (StackPanel)card.Child;
                foreach (var text in panel.Children.OfType<TextBlock>())
                    text.Foreground = text.FontWeight == FontWeights.SemiBold ? newInk : newQuiet;
            }
            foreach (DockPanel row in processes.Children.OfType<DockPanel>()) {
                foreach (var text in row.Children.OfType<TextBlock>())
                    text.Foreground = text.FontWeight == FontWeights.SemiBold ? newInk : newQuiet;
            }
            foreach (var text in processes.Children.OfType<TextBlock>()) text.Foreground = newQuiet;
            ink=newInk; quiet=newQuiet; accent=newAccent; line=newLine;
            taskButton.Template=style.Template; taskButton.Foreground=style.Foreground;
            taskButton.Background=style.Background; taskButton.BorderBrush=style.BorderBrush;
            Plot();
        }

        private static string PathToTaskManager() {
            return System.IO.Path.Combine(Environment.SystemDirectory,"Taskmgr.exe");
        }
        private Border Card(StackPanel contents) {
            return new Border { Child=contents, CornerRadius=new CornerRadius(14), BorderThickness=new Thickness(1),
                BorderBrush=line, Padding=new Thickness(13,9,13,10), Margin=new Thickness(0,0,0,9) };
        }
        private static TextBlock Label(string text,double size,Brush brush,bool strong) {
            return new TextBlock {Text=text,FontSize=size,Foreground=brush,
                FontWeight=strong ? FontWeights.SemiBold : FontWeights.Normal,
                TextTrimming=TextTrimming.CharacterEllipsis};
        }
        internal async void Sample() {
            var memory=SystemMemory.Read();
            if (memory != null) Add(memory);
            else current.Text="Windows memory data unavailable";
            if (loading || DateTime.UtcNow-lastProcesses < TimeSpan.FromSeconds(10)) return;
            loading=true; lastProcesses=DateTime.UtcNow;
            try {
                var latest=await System.Threading.Tasks.Task.Run(() => SystemMemory.ReadWorkingSets());
                ShowWorkingSets(latest);
            } finally { loading=false; }
        }
        internal void Add(SystemMemory.Reading reading) {
            current.Text=String.Format("{0:0}% in use",reading.Percent);
            availability.Text=SystemMemory.Size(reading.Total-reading.Available)+" in use  ·  "+
                SystemMemory.Size(reading.Available)+" available  ·  "+SystemMemory.Size(reading.Total)+" total";
            detail.Text=reading.Percent >= 90 ?
                "Available RAM is low. Use Task Manager and close apps you no longer need." :
                "Windows can reuse available memory as apps need it. This panel does not clear RAM or close processes.";
            history.Enqueue(reading.Percent);
            while(history.Count>45) history.Dequeue();
            AutomationProperties.SetHelpText(canvas,current.Text+". "+availability.Text);
            Plot();
        }
        internal int SampleCount { get { return history.Count; } }
        internal void ShowWorkingSets(List<Tuple<string,long>> rows) {
            processes.Children.Clear();
            foreach(var entry in rows) {
                var row=new DockPanel {Margin=new Thickness(0,2,0,2)};
                var number=Label(SystemMemory.Size((ulong)entry.Item2),12,ink,true);
                DockPanel.SetDock(number,Dock.Right); row.Children.Add(number);
                row.Children.Add(Label(entry.Item1,12,quiet,false));
                processes.Children.Add(row);
            }
        }
        private void Plot() {
            double width=canvas.ActualWidth,height=canvas.ActualHeight;
            if (width<4 || height<4) return;
            canvas.Children.Clear();
            for(int level=0;level<=4;level++) {
                double y=(height-2)*level/4+1;
                if (level==0 || level==4) {
                    var axis=Label(level==0?"100%":"0%",10,quiet,false);
                    Canvas.SetTop(axis,level==0?0:Math.Max(0,height-15));
                    canvas.Children.Add(axis);
                }
                canvas.Children.Add(new Line { X1=32,X2=width-1,Y1=y,Y2=y,Stroke=line,StrokeThickness=1 });
            }
            var curve=new Polyline { Stroke=accent, StrokeThickness=2.5, StrokeLineJoin=PenLineJoin.Round };
            int i=45-history.Count;
            foreach(double percent in history)
                curve.Points.Add(new Point(33+(width-35)*i++/44,2+(height-4)*(1-percent/100)));
            if (curve.Points.Count==1)
                curve.Points.Insert(0,new Point(Math.Max(0,curve.Points[0].X-4),curve.Points[0].Y));
            canvas.Children.Add(curve);
        }
    }
}
