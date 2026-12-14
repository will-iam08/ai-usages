using System;
using System.IO;
using System.Text;
using System.Linq;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace AIUsages.Windows {
    // Standalone synthetic fixtures. Never use the real Hermes home or launch an agent.
    internal static class HermesProbe {
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_open(byte[] path, out IntPtr db);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_exec(IntPtr db, string sql, IntPtr callback, IntPtr data, IntPtr error);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_close(IntPtr db);

        private static void Check(bool pass, string name) { if (!pass) throw new Exception(name); }
        private static void Run(IntPtr db, string sql) {
            Check(sqlite3_exec(db, sql, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero) == 0, "Synthetic setup");
        }
        private static byte[] FixtureBytes(string path) {
            using (var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            using (var data = new MemoryStream()) { file.CopyTo(data); return data.ToArray(); }
        }
        private static int Main() {
            try { RunAll(); return 0; }
            catch (Exception e) { Console.Error.WriteLine("FAIL: Hermes probe: {0}", e.Message); return 1; }
        }
        private static void RunAll() {
            var titles = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {"Hermes Desktop", "Hermes Agent"};
            Check(ToolInventory.Match(titles, c => c == "hermes").SequenceEqual(new[] { "Hermes Agent" }), "Alias deduplication");
            var unrelated = new HashSet<string> {"Hermes Helper", "Hermes", "Hermes Desktop Updater"};
            Check(ToolInventory.Match(unrelated, c => c == "hermes-update").Count == 0, "False match");
            foreach (var name in new[] {"hermes", "hermes-acp"})
                Check(ToolInventory.Match(unrelated, c => c == name).SequenceEqual(new[] {"Hermes Agent"}), "CLI detection");
            Check(HermesUsage.ReadLatest("relative") == null && HermesUsage.ReadLatest(@"\\example.invalid\share") == null,
                "Only absolute local paths");
            var home = Path.Combine(Path.GetTempPath(), "ai-usages-hermes-" + Guid.NewGuid().ToString("N") + "-\u96ea");
            Directory.CreateDirectory(home);
            string path = Path.Combine(home, "state.db");
            IntPtr db = IntPtr.Zero;
            try {
                Check(HermesUsage.ReadLatest(home) == null && !File.Exists(path), "Do not create missing database");
                Check(sqlite3_open(Encoding.UTF8.GetBytes(path+"\0"), out db) == 0, "Fixture open");
                Run(db, "CREATE TABLE messages(content TEXT); INSERT INTO messages VALUES ('private-fixture');");
                Check(HermesUsage.ReadLatest(home) == null, "Missing table");
                Run(db, "CREATE VIEW sessions AS SELECT 2 input_tokens,3 output_tokens,0 cache_read_tokens,"+
                    "0 cache_write_tokens,1234 started_at FROM messages;");
                Check(HermesUsage.ReadLatest(home) == null, "Reject a view into messages");
                Run(db, "DROP VIEW sessions; CREATE TABLE sessions(input_tokens,output_tokens,cache_read_tokens,"+
                    "cache_write_tokens,started_at,reasoning_tokens,title);");
                Check(HermesUsage.ReadLatest(home) == null, "Empty store");
                Run(db, "INSERT INTO sessions VALUES(200,40,12,4,1234567890.5,100,'private-title');" +
                    "INSERT INTO sessions VALUES(1,1,1,1,1234567880,7,'older');");
                byte[] before = FixtureBytes(path);
                var result = HermesUsage.ReadLatest(home);
                Check(result != null && result.Input == 200 && result.Output == 40 && result.Cache == 16 &&
                    result.Total == 256 && result.StartedUtc == DateTimeOffset.FromUnixTimeSeconds(1234567890L).UtcDateTime,
                    "Read only newest counters and never add reasoning twice");
                Check(before.SequenceEqual(FixtureBytes(path)), "Read left database bytes unchanged");
                Run(db, "BEGIN EXCLUSIVE;");
                Check(HermesUsage.ReadLatest(home) == null, "Fail closed when locked");
                Run(db, "ROLLBACK; PRAGMA journal_mode=WAL; INSERT INTO sessions VALUES(17,4,0,0,1234567900,0,'sample');");
                result = HermesUsage.ReadLatest(home);
                Check(result != null && result.Total == 21, "Read committed WAL data");
                foreach (var invalid in new[] {"-1", "NULL", "1.5", "'not numeric'", "9223372036854775807"}) {
                    Run(db, "UPDATE sessions SET input_tokens="+invalid+";");
                    Check(HermesUsage.ReadLatest(home) == null, "Malformed, negative or overflow input");
                }
                Run(db, "UPDATE sessions SET input_tokens=0,output_tokens=0,cache_read_tokens=0,cache_write_tokens=0;");
                Check(HermesUsage.ReadLatest(home) == null, "No fake zeros before use");
                Run(db, "UPDATE sessions SET input_tokens=100,started_at=999999999999;");
                Check(HermesUsage.ReadLatest(home) == null, "Reject invalid timestamp");
                Console.WriteLine("PASS: Hermes discovery, read-only local counters, WAL, privacy projection and unavailable states.");
            } finally {
                if (db != IntPtr.Zero) sqlite3_close(db);
                foreach (var suffix in new[] { "", "-wal", "-shm", "-journal" }) File.Delete(path + suffix);
                Directory.Delete(home);
            }
        }
    }
}
