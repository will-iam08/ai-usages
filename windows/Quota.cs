using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

namespace AIUsages.Windows {
    internal sealed class Quota {
        public string Name;
        public double Used;
        public long Reset;
        public static long Now() { return (long)(DateTime.UtcNow - new DateTime(1970, 1, 1)).TotalSeconds; }

        public static Quota Parse(string name, object entry, string percent, string reset) {
            double used; long at;
            if (!double.TryParse(Convert.ToString(Data.Get(entry, percent), CultureInfo.InvariantCulture),
                NumberStyles.Float, CultureInfo.InvariantCulture, out used) ||
                double.IsNaN(used) || double.IsInfinity(used) || used < 0 || used > 100 ||
                !long.TryParse(Convert.ToString(Data.Get(entry, reset), CultureInfo.InvariantCulture),
                    NumberStyles.Integer, CultureInfo.InvariantCulture, out at) || at <= 0 || at > 253402300799L) return null;
            return new Quota { Name = name, Used = used, Reset = at };
        }
    }

    internal static class Data {
        public const int MaxJson = 512 * 1024;
        public static string Folder { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AI Usages"); } }
        public static string ClaudePath { get { return Path.Combine(Folder, "claude-quota.json"); } }

        public static object Json(string json) {
            return new JavaScriptSerializer { MaxJsonLength = MaxJson, RecursionLimit = 32 }.DeserializeObject(json);
        }
        public static string Encode(object value) {
            return new JavaScriptSerializer().Serialize(value);
        }
        public static object Get(object parent, string key) {
            object value;
            var map = parent as IDictionary<string, object>;
            return map != null && map.TryGetValue(key, out value) ? value : null;
        }
        public static string ReadBounded(TextReader reader) {
            var result = new StringBuilder();
            var buffer = new char[4096];
            int n;
            while ((n = reader.Read(buffer, 0, buffer.Length)) != 0) {
                if (result.Length + n > MaxJson) throw new InvalidDataException("Input too large");
                result.Append(buffer, 0, n);
            }
            return result.ToString();
        }

        public static List<Quota> ClaudeLimits(object data) {
            var limits = new List<Quota>();
            var root = Get(data, "rate_limits");
            Add(limits, Quota.Parse("Session", Get(root, "five_hour"), "used_percentage", "resets_at"));
            Add(limits, Quota.Parse("Weekly", Get(root, "seven_day"), "used_percentage", "resets_at"));
            return limits;
        }
        public static List<Quota> CodexLimits(object result) {
            var body = Get(result, "rateLimits");
            var limits = new List<Quota>();
            foreach (var key in new[] { "primary", "secondary" }) {
                var window = Get(body, key);
                var mins = Convert.ToString(Get(window, "windowDurationMins"), CultureInfo.InvariantCulture);
                var title = mins == "300" ? "Session" : mins == "10080" ? "Weekly" : key == "primary" ? "Primary" : "Secondary";
                Add(limits, Quota.Parse(title, window, "usedPercent", "resetsAt"));
            }
            return limits;
        }
        private static void Add(List<Quota> list, Quota limit) { if (limit != null) list.Add(limit); }

        public static List<Quota> ReadClaude(string path) {
            try {
                using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (var reader = new StreamReader(stream)) {
                    var data = Json(ReadBounded(reader));
                    long stamp;
                    if (!long.TryParse(Convert.ToString(Get(data, "observed_at"), CultureInfo.InvariantCulture), out stamp) ||
                        stamp < Quota.Now() - 86400 || stamp > Quota.Now() + 120) return new List<Quota>();
                    return ClaudeLimits(data);
                }
            } catch (Exception e) {
                if (e is IOException || e is InvalidDataException || e is UnauthorizedAccessException || e is ArgumentException || e is InvalidOperationException) return new List<Quota>();
                throw;
            }
        }

        public static bool WriteClaude(string path, object input, long observed) {
            var limits = ClaudeLimits(input);
            if (limits.Count == 0) return false;
            var clean = new Dictionary<string, object>();
            foreach (var limit in limits) clean[limit.Name == "Session" ? "five_hour" : "seven_day"] =
                new { used_percentage = limit.Used, resets_at = limit.Reset };
            var json = Encode(new { observed_at = observed, rate_limits = clean });
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            var temp = Path.Combine(Path.GetDirectoryName(path), Guid.NewGuid().ToString("N") + ".tmp");
            try {
                File.WriteAllText(temp, json, new UTF8Encoding(false));
                // The normal case is Replace; Move creates the first observation.
                for (int attempt = 0; attempt < 3; attempt++) {
                    try {
                        if (File.Exists(path)) File.Replace(temp, path, null);
                        else File.Move(temp, path);
                        return true;
                    } catch (IOException) {
                        if (attempt == 2) throw;
                        System.Threading.Thread.Sleep(10);
                    }
                }
                return false;
            } finally { if (File.Exists(temp)) File.Delete(temp); }
        }
    }
}
