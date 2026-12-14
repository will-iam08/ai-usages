using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;

namespace AIUsages.Windows {
    // Offline, deterministic inputs. No account queries, file caches, visible windows or OS scans.
    // Each counted case is one input to the named production path, not one per assertion.
    internal static class BulkRegressionProbe {
        private const int Seed = 621133;
        private static readonly Random Random = new Random(Seed);
        private static int passed;
        private static void Suite(string name, int count, Func<int, bool> verify) {
            for (int i = 0; i < count; i++) {
                try {
                    if (!verify(i)) throw new Exception("unexpected result");
                } catch (Exception e) {
                    throw new Exception(name + ", index " + i + ", seed " + Seed, e);
                }
                passed++;
            }
            Console.WriteLine("PASS {0}: {1}", name, count);
        }
        public static int Main(string[] args) {
            System.Threading.Thread.CurrentThread.CurrentCulture = CultureInfo.InvariantCulture;
            try {
                if (args.Length == 0) {
                    ExtendedInventory();
                    Suite("App title sets", 1 << Titles.Length, Inventory);
                    Suite("Antigravity windows", 8192, Agy);
                    Suite("Codex", 4096, i => Limits(i, true));
                    Suite("Claude Code", 4096, i => Limits(i, false));
                    Suite("Reset countdowns", 4096, Countdown);
                    Suite("DeepSeek Harness", 4096, i => Harness(i, false));
                    Suite("Physical RAM fractions and units", 4096, Memory);
                    Suite("Rounded path geometry", 4096, Geometry);
                } else if (args.Length == 1 && args[0] == "--mutations") {
                    Suite("App command sets + title near misses", 1 << Commands.Length, Executables);
                    Suite("Mutated Harness checkpoints", 4096, i => Harness(i, true));
                } else {
                    Console.Error.WriteLine("Usage: BulkRegressionProbe.exe [--mutations]");
                    return 2;
                }
                Console.WriteLine("PASS total {0} synthetic cases, seed {1}.", passed, Seed);
                return 0;
            } catch (Exception e) {
                Console.Error.WriteLine("FAIL after {0} cases: {1}", passed, e);
                return 1;
            }
        }

        // Extra commands get directed checks rather than expanding the original 2^15 suite.
        private static void ExtendedInventory() {
            var ordinary = new Dictionary<string,string> {
                {"cline","Cline"}, {"openclaw","OpenClaw"}, {"qwen","Qwen Code"}, {"kiro-cli","Kiro CLI"},
                {"junie","JetBrains Junie"}, {"qoder","Qoder"}, {"auggie","Augment Auggie"},
                {"llxprt","LLxprt Code"}, {"freebuff","Freebuff"}, {"codebuddy","CodeBuddy"}, {"qwenpaw","QwenPaw"}
            };
            var npm = new[] {
                Tuple.Create("pi","Pi",@"@earendil-works\pi-coding-agent"), Tuple.Create("kilo","Kilo CLI",@"@kilocode\cli"),
                Tuple.Create("cn","Continue CLI",@"@continuedev\cli"), Tuple.Create("amp","Amp",@"@ampcode\cli"),
                Tuple.Create("crush","Crush",@"@charmland\crush")
            };
            var decoys = new HashSet<string>(ordinary.Keys.Select(s => s + " Helper"), StringComparer.OrdinalIgnoreCase);
            foreach (var pair in ordinary)
                if (!ToolInventory.Match(decoys, name => name == pair.Key).SequenceEqual(new[] {pair.Value}))
                    throw new Exception("Incorrect detection: " + pair.Key);

            var roots = new[] { @"C:\Shim", @"D:\Second" };
            var files = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var bare = new HashSet<string>(npm.Select(x => x.Item1)) { "kiro", "agent", "qwen-server", "codebuddy-helper" };
            Func<List<string>> detect = () => ToolInventory.Match(decoys, bare.Contains,
                (cmd, package) => ToolInventory.NpmShim(roots, cmd, package, files.Contains));
            foreach (var app in npm) {
                files.Clear();
                files.Add(Path.Combine(roots[0], app.Item1.ToUpperInvariant() + ".cmd"));
                string marker = @"node_modules\" + app.Item3 + @"\package.json";
                files.Add(Path.Combine(roots[1], marker));
                if (detect().Count != 0) throw new Exception("Unrelated installs matched: " + app.Item1);
                files.Add(Path.Combine(roots[0], marker));
                if (!detect().SequenceEqual(new[] {app.Item2})) throw new Exception("Wrong npm agent: " + app.Item1);
            }
            Console.WriteLine("PASS: 11 exact agent commands and 5 package-qualified npm shims, including split-root decoys.");
        }

        private static readonly string[] Titles = {
            "Claude Code", "Antigravity", "DeepSeek Harness", "Cursor", "Windsurf", "Ollama",
            "LM Studio", "Gemini CLI", "OpenCode", "GitHub Copilot CLI", "Aider", "Claude Desktop",
            "ChatGPT", "Jan", "GPT4All"
        };
        private static readonly string[] Aliases = {
            "Claude Code", "Google Antigravity", "DeepSeek Harness", "Cursor (User)", "Windsurf (System)",
            "Ollama", "LM Studio", "Gemini CLI", "OpenCode", "GitHub Copilot CLI", "Aider", "Claude",
            "ChatGPT", "Jan AI", "GPT4All"
        };
        private static readonly string[] Commands = {
            "claude", "agy", "dsh", "cursor", "windsurf", "ollama", "lms", "gemini",
            "opencode", "copilot", "aider", "deepseek-harness"
        };
        private static bool Inventory(int mask) {
            var titles = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var expected = new List<string>();
            for (int bit = 0; bit < Titles.Length; bit++) {
                if ((mask & (1 << bit)) == 0) continue;
                expected.Add(Titles[bit]);
                titles.Add(Random.Next(2) == 0 ? Titles[bit] : Aliases[bit].ToUpperInvariant());
            }
            return ToolInventory.Match(titles, name => false).SequenceEqual(expected);
        }
        private static bool Executables(int mask) {
            var decoys = new HashSet<string>(Titles.Select(t => t + " Helper"), StringComparer.OrdinalIgnoreCase);
            var commands = new HashSet<string>();
            var expected = new HashSet<string>();
            for (int i = 0; i < Commands.Length; i++) {
                if ((mask & (1 << i)) == 0) continue;
                commands.Add(Commands[i]);
                expected.Add(Titles[i == 11 ? 2 : i]); // Both Harness commands map to one product.
            }
            var detected = ToolInventory.Match(decoys, commands.Contains);
            return detected.Count == expected.Count && expected.SetEquals(detected);
        }

        private static readonly string[] Pools = { "gemini-5h", "gemini-weekly", "3p-5h", "3p-weekly" };
        private static readonly string[] Labels = { "Gemini 5h", "Gemini Weekly", "Claude+GPT 5h", "Claude+GPT Weekly" };
        private static bool Agy(int i) {
            int pool = i % 4, mode = i / 4 % 16;
            var reset = new DateTimeOffset(2030, 1, 1, 0, 0, 0, TimeSpan.Zero).AddSeconds(i);
            decimal left = (i + 1) / 10000m;
            var bucket = new Dictionary<string, object> {
                { "id", Pools[pool] }, { "window", pool % 2 == 0 ? "5h" : "weekly" },
                { "remaining_fraction", left }, { "reset_time", reset.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'") }
            };
            switch (mode) {
                case 0: break;
                case 1: bucket.Remove("reset_time"); break;
                case 2: bucket["reset_time"] = null; break;
                case 3: bucket["reset_time"] = reset.ToOffset(TimeSpan.FromHours(-5)).ToString("o"); break;
                case 4: bucket["remaining_fraction"] = left = 0; break;
                case 5: bucket["remaining_fraction"] = left = 1; break;
                case 6: bucket["window"] = "unknown"; break;
                case 7: bucket["remaining_fraction"] = -left; break;
                case 8: bucket["remaining_fraction"] = 1 + left; break;
                case 9: bucket["remaining_fraction"] = left.ToString(); break;
                case 10: bucket.Remove("remaining_fraction"); bucket["remaining_count"] = i; break;
                case 11: bucket["id"] = "unknown"; break;
                case 12: bucket["reset_time"] = reset.ToString("yyyy-MM-dd'T'HH:mm:ss"); break;
                case 13: bucket["disabled"] = true; break;
                case 14: bucket["remaining_fraction"] = false; break;
                case 15: bucket["reset_time"] = "not-a-date"; break;
            }
            string payload = Data.Encode(new { status = "SUCCESS", command = new {
                name = "usage", data = new { groups = new[] { new { buckets = new[] { bucket } } } }
            } });
            var actual = Antigravity.Parse(payload);
            if (mode >= 6) return actual.Count == 0;
            return actual.Count == 1 && actual[0].Name == Labels[pool] &&
                Math.Abs(actual[0].Used - (double)(100 - left * 100)) < 1e-8 &&
                actual[0].Reset == (mode == 1 || mode == 2 ? 0 : reset.ToUnixTimeSeconds());
        }

        private static bool Limits(int i, bool codex) {
            int mode = i / 2 % 12;
            bool session = (i & 1) == 0;
            decimal used = (i + 1) / 50m;
            long reset = 1900000000L + i;
            object percentage = used, time = reset;
            switch (mode) {
                case 0: break;
                case 1: percentage = used = 0; break;
                case 2: percentage = used = 100; break;
                case 3: time = reset = 1 + i; break;
                case 4: time = reset = 253402300799L - i; break;
                case 5: time = -i; break;
                case 6: time = 253402300800L + i; break;
                case 7: percentage = -used; break;
                case 8: percentage = used + 100; break;
                case 9: percentage = null; break;
                case 10: percentage = "NaN"; break;
                case 11: percentage = "Infinity"; break;
            }
            var window = new Dictionary<string, object> {
                { codex ? "usedPercent" : "used_percentage", percentage },
                { codex ? "resetsAt" : "resets_at", time }
            };
            if (codex) window.Add("windowDurationMins", session ? 300 : 10080);
            string key = codex ? (session ? "primary" : "secondary") : (session ? "five_hour" : "seven_day");
            var windows = new Dictionary<string, object> { { key, window } };
            var payload = new Dictionary<string, object> { { codex ? "rateLimits" : "rate_limits", windows } };
            var actual = codex ? Data.CodexLimits(payload) : Data.ClaudeLimits(payload);
            if (mode >= 5) return actual.Count == 0;
            return actual.Count == 1 && actual[0].Name == (session ? "Session" : "Weekly") &&
                actual[0].Used == (double)used && actual[0].Reset == reset;
        }

        private static bool Countdown(int i) {
            // Non-overlapping ranges around each unit boundary and across long windows.
            long s = i < 1024 ? i - 120 : i < 2048 ? 3088 + i - 1024 :
                i < 3072 ? 85888 + i - 2048 : (i - 3071L) * 100003;
            string expected = s <= 0 ? "Reset" : "Resets in " +
                (s < 60 ? "<1m" : s < 3600 ? s / 60 + "m" :
                 s < 86400 ? s / 3600 + "h " + s / 60 % 60 + "m" :
                 s / 86400 + "d " + s / 3600 % 24 + "h");
            return Dashboard.ResetIn(s) == expected;
        }
        private static bool Harness(int i, bool mutate) {
            int mode = i % 8, output = Random.Next(1, 500000), cached = Random.Next(0, 100000);
            int input = i + 1, written = Random.Next(0, 100000);
            var totals = new Dictionary<string, object> { { "uncachedInputTokens", input },
                { "outputTokens", output }, { "cacheReadTokens", cached }, { "cacheWriteTokens", written } };
            if (mutate) {
                if (mode == 0) totals["outputTokens"] = -output;
                if (mode == 1) totals["outputTokens"] = output.ToString();
                if (mode == 2) totals.Remove("cacheReadTokens");
                if (mode == 3) totals["cacheWriteTokens"] = 9007199254740992L + i;
                if (mode == 4) totals["outputTokens"] = output + 0.5m;
            }
            var payload = Data.Encode(new { version = mutate && mode == 5 ? 8 : 7, record = new { rows = new {
                tokenUsage = new { ver = mutate && mode == 6 ? 99 : 2, val = new { totals = totals } },
                contextPressure = new { ver = i % 3 == 0 ? 7 : 6, val = new { pressureTokens = i, contextWindow = 8192 } }
            } } });
            if (mutate && mode == 7) payload = payload.Substring(0, payload.Length - 1);
            using (var stream = new MemoryStream(Encoding.UTF8.GetBytes(payload))) {
                var meter = HarnessUsage.Parse(stream);
                if (mutate) return meter == null;
                return meter != null && meter.Total == input + output + cached + written &&
                    meter.Input == input && meter.Output == output && meter.Written == written && meter.Cached == cached &&
                    meter.Prompt == (i % 3 == 0 ? -1 : i) && meter.Capacity == (i % 3 == 0 ? 0 : 8192);
            }
        }
        private static bool Memory(int i) {
            ulong total = (ulong)i * 536870912;
            ulong available = i % 8 == 0 ? 0 : i % 8 == 1 ? total : (ulong)(Random.NextDouble() * total);
            var sample = new SystemMemory.Reading { Total = total, Available = available };
            double expected = total == 0 ? 0 : (double)(100m - available * 100m / total);
            return sample.Percent >= 0 && sample.Percent <= 100 && Math.Abs(sample.Percent - expected) < 1e-8 &&
                SystemMemory.Size(available).EndsWith(available >= 1073741824 ? " GB" : " MB", StringComparison.Ordinal);
        }
        private static bool Geometry(int i) {
            var bounds = new RectangleF(-12.5f, 0.5f, 16 + (i % 64) * 8, 16 + (i / 64) * 8);
            float radius = i % 13 == 0 ? 0 : Random.Next(1, 512);
            using (var path = Glass.Round(bounds, radius)) {
                if (radius == 0) return path.PointCount == 0;
                var rect = path.GetBounds();
                return Math.Abs(rect.Left - bounds.Left) < 0.01f && Math.Abs(rect.Top - bounds.Top) < 0.01f &&
                    Math.Abs(rect.Right - bounds.Right) < 0.01f && Math.Abs(rect.Bottom - bounds.Bottom) < 0.01f &&
                    (path.PathTypes[path.PointCount - 1] & 128) != 0;
            }
        }
    }
}
