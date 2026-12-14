using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Threading.Tasks;

namespace AIUsages.Windows {
    // Google CLI 1.5.22+ supports a standalone, non-inference quota command.
    // https://antigravity.google/docs/cli/commands/usage/
    internal static class Antigravity {
        private const string Unavailable = "Quota unavailable. Check agy usage and refresh.";
        private static readonly Version MinimumVersion = new Version(1, 5, 22);

        public static string Find() {
            // Explorer may not have picked up a freshly installed WinGet package on PATH.
            // Only use native binaries from installation folders, never the current directory.
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            string user = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            string programs = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            foreach (var path in new[] {
                Path.Combine(local, @"Microsoft\WinGet\Packages\Google.AntigravityCLI_Microsoft.Winget.Source_8wekyb3d8bbwe\agy.exe"),
                Path.Combine(local, @"Microsoft\WinGet\Links\agy.exe"),
                Path.Combine(programs, @"WinGet\Links\agy.exe"),
                Path.Combine(user, @".local\bin\agy.exe")
            }) {
                if (Path.IsPathRooted(path) && File.Exists(path)) return path;
            }
            return null;
        }

        // Called from a worker thread. No interactive launch, credential access, or cache.
        public static List<Quota> Read(out string status) {
            status = Unavailable;
            var empty = new List<Quota>();
            try {
                string path = Find();
                if (path == null) {
                    status = "Install Antigravity CLI 1.5.22+ and sign in.";
                    return empty;
                }
                // Older releases may interpret unknown commands as chat prompts.
                string output, error;
                if (!Run(path, "--version", 4000, out output, out error)) return empty;
                if (!SupportsUsage(output)) {
                    status = "Update Antigravity CLI to 1.5.22 or later.";
                    return empty;
                }
                if (!Run(path, "usage --json", 18000, out output, out error)) {
                    status = Failure(error + "\n" + output);
                    return empty;
                }
                var rows = Parse(output);
                status = rows.Count > 0 ? null : "No percentage quotas reported by agy.";
                return rows;
            } catch (TimeoutException) {
                status = "Antigravity timed out. Try Refresh.";
            } catch (Exception e) {
                if (!(e is IOException || e is InvalidDataException || e is InvalidOperationException ||
                    e is ArgumentException || e is System.ComponentModel.Win32Exception ||
                    e is UnauthorizedAccessException || e is AggregateException || e is System.Security.SecurityException)) throw;
            }
            return empty;
        }

        internal static bool SupportsUsage(string output) {
            Version version;
            return Version.TryParse(output.Trim().TrimStart('v'), out version) && version >= MinimumVersion;
        }

        internal static string Failure(string message) {
            // Return fixed labels only. CLI errors can mention accounts and local paths.
            string text = message.ToLowerInvariant();
            if (text.Contains("api key") || text.Contains("api_key"))
                return "API keys use Google AI Studio, not agy usage.";
            if (text.Contains("sign in") || text.Contains("log in") || text.Contains("not logged") ||
                text.Contains("unauthenticated") || text.Contains("authentication required") ||
                text.Contains("invalid_grant") || text.Contains("no credentials"))
                return "Sign in to agy, then refresh.";
            return Unavailable;
        }

        private static bool Run(string path, string args, int timeout, out string output, out string error) {
            var start = new ProcessStartInfo(path, args) {
                WorkingDirectory = Path.GetTempPath(), UseShellExecute = false, CreateNoWindow = true,
                RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true
            };
            using (var process = Process.Start(start)) {
                if (process == null) throw new IOException();
                try {
                    process.StandardInput.Close();
                    var stdout = Task.Run(() => Data.ReadBounded(process.StandardOutput));
                    var stderr = Task.Run(() => Data.ReadBounded(process.StandardError));
                    if (!process.WaitForExit(timeout) || !Task.WaitAll(new Task[] { stdout, stderr }, 1000))
                        throw new TimeoutException();
                    output = stdout.Result;
                    error = stderr.Result;
                    return process.ExitCode == 0;
                } finally {
                    try { if (!process.HasExited) process.Kill(); }
                    catch (InvalidOperationException) { }
                }
            }
        }

        // Only these pools have known semantics. 3p is shared, not a Claude Code quota.
        private static readonly string[] Ids = {
            "gemini-5h", "gemini-weekly", "3p-5h", "3p-weekly", "gemini-argon-weekly", "gemini-argon-wtu-weekly"
        };
        private static readonly string[] Labels = {
            "Gemini 5h", "Gemini Weekly", "Claude+GPT 5h", "Claude+GPT Weekly", "Argon Weekly", "Argon Weekly"
        };
        private static readonly string[] ResetFormats = {
            "yyyy-MM-dd'T'HH:mm:ss.FFFFFFF'Z'", "yyyy-MM-dd'T'HH:mm:ss.FFFFFFFzzz"
        };
        internal static List<Quota> Parse(string json) {
            var rows = new List<Quota>();
            if (String.IsNullOrWhiteSpace(json) || json.Length > Data.MaxJson) return rows;
            object root;
            try { root = Data.Json(json); }
            catch (Exception e) {
                if (!(e is ArgumentException || e is InvalidOperationException || e is FormatException || e is OverflowException)) throw;
                return rows;
            }
            var command = Data.Get(root, "command");
            if (!String.Equals(Data.Get(root, "status") as string, "SUCCESS", StringComparison.OrdinalIgnoreCase) ||
                Data.Get(command, "name") as string != "usage")
                return rows;
            var groups = Data.Get(Data.Get(command, "data"), "groups") as object[];
            if (groups == null) return rows;
            var found = new Quota[Labels.Length];
            foreach (var group in groups) {
                var buckets = Data.Get(group, "buckets") as object[];
                if (buckets == null) continue;
                foreach (var bucket in buckets) {
                    int i = Array.IndexOf(Ids, Data.Get(bucket, "id") as string);
                    if (i < 0 || found[i] != null) continue;
                    var disabled = Data.Get(bucket, "disabled");
                    if (disabled != null && !false.Equals(disabled)) continue;
                    string window = Ids[i].EndsWith("-5h", StringComparison.Ordinal) ? "5h" : "weekly";
                    if (Data.Get(bucket, "window") as string != window) continue;
                    // Counts without a denominator are not percentages. Zero is a valid fraction.
                    object raw = Data.Get(bucket, "remaining_fraction");
                    if (!(raw is int || raw is long || raw is decimal || raw is double)) continue;
                    double fraction = Convert.ToDouble(raw, CultureInfo.InvariantCulture);
                    if (!(fraction >= 0 && fraction <= 1)) continue;
                    // A quota may not yet have a reset time. Zero means no countdown, not expired.
                    var stamp = Data.Get(bucket, "reset_time");
                    long seconds = 0;
                    if (stamp != null) {
                        DateTimeOffset reset;
                        if (!DateTimeOffset.TryParseExact(stamp as string, ResetFormats,
                            CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out reset)) continue;
                        seconds = reset.ToUnixTimeSeconds();
                        if (seconds <= 0) continue;
                    }
                    found[i] = new Quota { Name = Labels[i], Used = (1 - fraction) * 100, Reset = seconds };
                }
            }
            // Skip ambiguous Argon data if two different IDs are active at once.
            for (int i = 0; i < found.Length; i++) {
                if (i >= 4 && found[4] != null && found[5] != null) break;
                if (found[i] != null) rows.Add(found[i]);
            }
            return rows;
        }
    }
}
