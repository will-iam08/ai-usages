using System;
using System.IO;
namespace AIUsages.Windows {
    internal static class Probe {
        private static void Check(bool value, string message) { if (!value) throw new Exception(message); }
        private static int Main(string[] args) {
            if (Array.IndexOf(args, "--live-codex") >= 0) {
                var executable = Codex.Find();
                Check(executable != null, "Windows Codex CLI not found");
                Check(Codex.Read(executable).Count > 0, "No real Codex quota returned");
                Console.WriteLine("PASS: live Windows Codex quota; values not printed.");
                return 0;
            }
            long now = Quota.Now();
            var data = Data.Json(Data.Encode(new { secret = "fixture-only", cwd = "should-not-persist", rate_limits = new {
                five_hour = new { used_percentage = 25.5, resets_at = now + 125 },
                seven_day = new { used_percentage = 13, resets_at = now + 999 } } }));
            var metrics = Data.ClaudeLimits(data);
            Check(metrics.Count == 2 && metrics[0].Used == 25.5, "Claude percentages");
            Check(Data.ClaudeLimits(Data.Json("{\"rate_limits\":{\"five_hour\":{\"used_percentage\":-1,\"resets_at\":123}}}")).Count == 0, "Invalid percent");
            Check(Data.ClaudeLimits(Data.Json("{}")).Count == 0, "Missing limits");
            var codex = Data.CodexLimits(Data.Json(Data.Encode(new { rateLimits = new {
                primary = new { usedPercent = 41, windowDurationMins = 300, resetsAt = now + 360 },
                secondary = new { usedPercent = 53, windowDurationMins = 10080, resetsAt = now + 3600 } } })));
            Check(codex.Count == 2 && codex[0].Name == "Session" && codex[1].Name == "Weekly" && codex[1].Used == 53, "Codex schema");
            string temp = Path.Combine(Path.GetTempPath(), "ai-usages-test-" + Guid.NewGuid().ToString("N"));
            string file = Path.Combine(temp, "test-quota.json");
            try {
                Check(Data.WriteClaude(file, data, now), "Atomic write");
                Check(Data.WriteClaude(file, data, now), "Atomic update");
                var content = File.ReadAllText(file);
                Check(!content.Contains("fixture-only") && !content.Contains("should-not-persist"), "Private fields excluded");
                Check(Data.ReadClaude(file).Count == 2, "Cache read");
                Check(Data.WriteClaude(file, data, now - 86401) && Data.ReadClaude(file).Count == 0, "Stale cache ignored");
                Check(Data.WriteClaude(file, data, now + 200) && Data.ReadClaude(file).Count == 0, "Future cache ignored");
                File.WriteAllText(file, "{");
                Check(Data.ReadClaude(file).Count == 0, "Malformed cache ignored");
            } finally {
                if (File.Exists(file)) File.Delete(file);
                if (Directory.Exists(temp)) Directory.Delete(temp);
            }
            Console.WriteLine("PASS: both provider schemas, invalid/missing data, private field filtering, atomic writes, stale/future/malformed cache.");
            return 0;
        }
    }
}
