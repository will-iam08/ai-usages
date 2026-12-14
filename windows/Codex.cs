using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Threading.Tasks;

namespace AIUsages.Windows {
    internal sealed class Codex {
        public static string Find() {
            // Windows CLI installs commonly supply either a native exe or an npm shim.
            // Launch only the exe, never a shell or a command from JSON or the workspace.
            var paths = new List<string> {
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "codex"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "npm"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".local", "bin")
            };
            paths.AddRange((Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator));
            var arch = Environment.GetEnvironmentVariable("PROCESSOR_ARCHITECTURE") == "ARM64" ? "arm64" : "x64";
            foreach (var raw in paths) {
                var dir = raw.Trim().Trim('"');
                if (dir.Length < 3 || dir[1] != ':' || dir[2] != '\\') continue;
                string native = Path.Combine(dir, "codex.exe");
                if (File.Exists(native)) return native;
                var pkg = Path.Combine(dir, "node_modules", "@openai", "codex");
                var vendor = (arch == "arm64" ? "aarch64" : "x86_64") + "-pc-windows-msvc";
                foreach (var root in new[] { Path.Combine(pkg, "node_modules", "@openai", "codex-win32-" + arch), pkg }) {
                    var candidate = Path.Combine(root, "vendor", vendor, "bin", "codex.exe");
                    if (File.Exists(candidate)) return candidate;
                }
            }
            return null;
        }

        public static List<Quota> Read(string executable) {
            using (var process = new Process {
                StartInfo = new ProcessStartInfo(executable, "app-server --listen stdio://") {
                    WorkingDirectory = Path.GetTempPath(),
                    UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true,
                    RedirectStandardOutput = true, RedirectStandardError = true
                }
            }) {
                process.ErrorDataReceived += delegate { }; // Drain, never persist stderr.
                process.Start();
                try {
                    process.BeginErrorReadLine();
                    var elapsed = Stopwatch.StartNew();
                    process.StandardInput.WriteLine("{\"id\":0,\"method\":\"initialize\",\"params\":{\"clientInfo\":{\"name\":\"ai-usages-windows\",\"version\":\"0.1.0\"}}}");
                    Result(process, 0, elapsed);
                    process.StandardInput.WriteLine("{\"method\":\"initialized\"}");
                    process.StandardInput.WriteLine("{\"id\":1,\"method\":\"account/rateLimits/read\"}");
                    return Data.CodexLimits(Result(process, 1, elapsed));
                } finally {
                    try { process.StandardInput.Close(); } catch (IOException) { }
                    try { if (!process.WaitForExit(300)) process.Kill(); }
                    catch (InvalidOperationException) { }
                }
            }
        }
        private static object Result(Process process, int id, Stopwatch elapsed) {
            for (int count = 0; count < 32; count++) {
                int remaining = 12000 - (int)elapsed.ElapsedMilliseconds;
                if (remaining <= 0) throw new TimeoutException();
                Task<string> line = process.StandardOutput.ReadLineAsync();
                if (!line.Wait(remaining)) throw new TimeoutException();
                string value = line.Result;
                if (value == null || value.Length > Data.MaxJson) throw new IOException("Codex quota reply unavailable");
                var parsed = Data.Json(value);
                var valueId = Data.Get(parsed, "id");
                if (valueId == null || Convert.ToString(valueId, CultureInfo.InvariantCulture) != id.ToString(CultureInfo.InvariantCulture)) continue;
                var result = Data.Get(parsed, "result");
                if (result == null) throw new IOException("Codex did not return quota");
                return result;
            }
            throw new IOException("Codex quota reply unavailable");
        }
    }
}
