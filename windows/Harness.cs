using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.Serialization.Json;
using System.Xml;

namespace AIUsages.Windows {
    // Read only numeric leaves from Harness's versioned runtime checkpoint.
    // Do not open the raw session log, profiles, configs, or credentials.
    internal sealed class HarnessUsage {
        internal long Input, Output, Cached, Written, Prompt, Capacity;
        internal DateTime UpdatedUtc;
        internal long Total { get { return Input + Output + Cached + Written; } }
        private const int MaxBytes = 2 * 1024 * 1024;
        private const string Usage = "record.rows.tokenUsage.";
        private const string Pressure = "record.rows.contextPressure.";
        private const string Totals = Usage + "val.totals.";
        private static readonly string[] Fields = {
            "version", Usage + "ver", Pressure + "ver",
            Totals + "uncachedInputTokens", Totals + "outputTokens",
            Totals + "cacheReadTokens", Totals + "cacheWriteTokens",
            Pressure + "val.pressureTokens", Pressure + "val.contextWindow"
        };
        private static readonly HashSet<string> Leaves = new HashSet<string>(Fields, StringComparer.Ordinal);
        private static readonly HashSet<string> Parents = ParentPaths();
        private static HashSet<string> ParentPaths() {
            var result = new HashSet<string>(StringComparer.Ordinal) { "" };
            foreach (var field in Fields)
                for (int i = field.IndexOf('.'); i >= 0; i = field.IndexOf('.', i + 1)) result.Add(field.Substring(0, i));
            return result;
        }
        internal static string Home() {
            var custom = Environment.GetEnvironmentVariable("DSH_HOME");
            return String.IsNullOrWhiteSpace(custom)
                ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".dsh") : custom;
        }
        internal static HarnessUsage ReadLatest(string home) {
            try {
                if (String.IsNullOrEmpty(home) || home.Length < 3 || home[1] != ':' ||
                    (home[2] != '\\' && home[2] != '/')) return null;
                string dir = Path.GetFullPath(home);
                // Avoid following a link out of the explicit, local Harness directory.
                for (var component = new DirectoryInfo(dir); component != null; component = component.Parent)
                    if (!component.Exists || (component.Attributes & FileAttributes.ReparsePoint) != 0) return null;
                foreach (var part in new[] {"storages", "session_projcache", "sessions"}) {
                    dir = Path.Combine(dir, part);
                    var subdir = new DirectoryInfo(dir);
                    if (!subdir.Exists || (subdir.Attributes & FileAttributes.ReparsePoint) != 0) return null;
                }
                var candidates = new DirectoryInfo(dir).EnumerateFiles("*.json", SearchOption.TopDirectoryOnly)
                    .OrderByDescending(x => x.LastWriteTimeUtc).Take(16);
                foreach (var file in candidates) {
                    if ((file.Attributes & FileAttributes.ReparsePoint) != 0 || file.Length <= 0 || file.Length > MaxBytes ||
                        file.LastWriteTimeUtc > DateTime.UtcNow.AddMinutes(5)) continue;
                    try {
                        using (var stream = new FileStream(file.FullName, FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete)) {
                            if (stream.Length <= 0 || stream.Length > MaxBytes) continue;
                            var result = Parse(stream);
                            if (result == null) continue;
                            result.UpdatedUtc = file.LastWriteTimeUtc;
                            return result;
                        }
                    } catch (IOException) { }
                    catch (UnauthorizedAccessException) { }
                }
            } catch (IOException) { }
            catch (UnauthorizedAccessException) { }
            catch (ArgumentException) { }
            return null;
        }
        internal static HarnessUsage Parse(Stream stream) {
            try {
                if (!CompleteEnvelope(stream)) return null;
                var values = new Dictionary<string, long>(StringComparer.Ordinal);
                var quotas = new XmlDictionaryReaderQuotas {
                    MaxDepth = 64, MaxStringContentLength = MaxBytes,
                    MaxArrayLength = MaxBytes, MaxBytesPerRead = 4096, MaxNameTableCharCount = 65536
                };
                using (var reader = JsonReaderWriterFactory.CreateJsonReader(stream, quotas)) {
                    if (reader.MoveToContent() != XmlNodeType.Element || reader.LocalName != "root" ||
                        reader.GetAttribute("type") != "object") return null;
                    Visit(reader, "", values);
                    if (reader.MoveToContent() != XmlNodeType.None) return null;
                }
                if (Get(values, "version") != 7 || Get(values, Usage + "ver") != 2) return null;
                var result = new HarnessUsage {
                    Input = Get(values, Totals + "uncachedInputTokens"), Output = Get(values, Totals + "outputTokens"),
                    Cached = Get(values, Totals + "cacheReadTokens"), Written = Get(values, Totals + "cacheWriteTokens"),
                    Prompt = -1, Capacity = 0
                };
                if (result.Input < 0 || result.Output < 0 || result.Cached < 0 || result.Written < 0 || result.Total <= 0) return null;
                if (Get(values, Pressure + "ver") == 6) {
                    var prompt = Get(values, Pressure + "val.pressureTokens");
                    var capacity = Get(values, Pressure + "val.contextWindow");
                    if (prompt >= 0 && capacity > 0) { result.Prompt = prompt; result.Capacity = capacity; }
                }
                return result;
            } catch (XmlException) { return null; }
              catch (FormatException) { return null; }
              catch (InvalidDataException) { return null; }
        }
        // The framework's JSON XML reader accepts some truncated objects.
        // Check the envelope without decoding or retaining any skipped strings.
        private static bool CompleteEnvelope(Stream stream) {
            if (!stream.CanSeek || stream.Length - stream.Position > MaxBytes) return false;
            var start = stream.Position;
            var expected = new Stack<int>();
            var buffer = new byte[4096];
            bool started = false, ended = false, quoted = false, escape = false;
            int length;
            while ((length = stream.Read(buffer, 0, buffer.Length)) > 0) {
                for (int i = 0; i < length; i++) {
                    int b = buffer[i];
                    if (quoted) {
                        if (b < 32) return false;
                        if (escape) escape = false;
                        else if (b == '\\') escape = true;
                        else if (b == '"') quoted = false;
                        continue;
                    }
                    if (b == ' ' || b == '\t' || b == '\n' || b == '\r') continue;
                    if (ended || (!started && b != '{')) return false;
                    started = true;
                    if (b == '"') quoted = true;
                    else if (b == '{' || b == '[') {
                        expected.Push(b == '{' ? '}' : ']');
                        if (expected.Count > 64) return false;
                    } else if (b == '}' || b == ']') {
                        if (expected.Count == 0 || expected.Pop() != b) return false;
                        ended = expected.Count == 0;
                    }
                }
            }
            stream.Position = start;
            return ended && !quoted && !escape;
        }
        private static long Get(Dictionary<string, long> values, string key) {
            long value; return values.TryGetValue(key, out value) ? value : -1;
        }
        private static void Visit(XmlReader reader, string prefix, Dictionary<string, long> values) {
            reader.ReadStartElement();
            while (reader.MoveToContent() == XmlNodeType.Element) {
                var path = prefix + reader.LocalName;
                var type = reader.GetAttribute("type");
                if (Parents.Contains(path) && type == "object") {
                    Visit(reader, path + ".", values);
                } else if (Leaves.Contains(path) && type == "number") {
                    long n;
                    if (values.ContainsKey(path)) throw new InvalidDataException("Duplicate meter field");
                    if (!long.TryParse(reader.ReadElementContentAsString(), NumberStyles.None, CultureInfo.InvariantCulture, out n) ||
                        n > 9007199254740991L) n = -1;
                    values.Add(path, n);
                } else reader.Skip();
            }
            reader.ReadEndElement();
        }
    }
}
