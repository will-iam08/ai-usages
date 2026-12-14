using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace AIUsages.Windows {
    // Hermes stores aggregate counters and private conversations in the SAME file.
    // Open it only after an explicit click, never from discovery or scheduled refresh.
    // https://github.com/NousResearch/hermes-agent/blob/main/persistence/sqlite/_schema_ddl.py
    internal sealed class HermesUsage {
        internal long Input, Output, Cache, Total;
        internal DateTime StartedUtc, ReadUtc;

        // Win32 Hermes defaults to LocalAppData, not the Unix ~/.hermes home.
        internal static string Home() {
            string custom = Environment.GetEnvironmentVariable("HERMES_HOME");
            if (!String.IsNullOrWhiteSpace(custom)) return custom.Trim();
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            if (String.IsNullOrWhiteSpace(local)) return null;
            string suffix = Environment.GetEnvironmentVariable("HERMES_DATA_DIR_SUFFIX") ?? "";
            if (suffix.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0) return null;
            return Path.Combine(local, "hermes" + suffix);
        }

        // No UNC paths, drive-relative names, alternative data streams or redirected folders.
        private static bool Local(string home) {
            if (String.IsNullOrWhiteSpace(home) || home.Length < 3 || !Char.IsLetter(home[0]) ||
                home[1] != ':' || (home[2] != '\\' && home[2] != '/') || home.IndexOf(':', 2) >= 0)
                return false;
            if (new DriveInfo(home.Substring(0, 3)).DriveType != DriveType.Fixed) return false;
            // Walk from the volume down; checking the leaf first could follow a redirected ancestor.
            string full = Path.GetFullPath(home);
            string current = Path.GetPathRoot(full);
            foreach (var part in full.Substring(current.Length).Split(Path.DirectorySeparatorChar)) {
                if (part.Length == 0) continue;
                current = Path.Combine(current, part);
                if ((File.GetAttributes(current) & FileAttributes.ReparsePoint) != 0) return false;
            }
            return true;
        }

        // SQLite's native authorizer protects the projection even if the schema changes:
        // no joins/views into messages, functions, attachments, or changes to the database.
        private const int Select = 21, ReadColumn = 20, Integer = 1, Float = 2, Row = 100;
        private static readonly Authorize Authorizer = Allow;
        private static int Allow(IntPtr ignored, int action, string table, string column, string database, IntPtr origin) {
            if (origin != IntPtr.Zero) return 1;
            if (action == Select) return 0;
            if (action != ReadColumn || database != "main" || table != "sessions") return 1;
            switch (column) {
                case "input_tokens": case "output_tokens": case "cache_read_tokens": case "cache_write_tokens":
                case "started_at": return 0;
                default: return 1;
            }
        }

        internal static HermesUsage ReadLatest(string home) {
            const string sql = "SELECT input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, started_at " +
                "FROM main.sessions ORDER BY started_at DESC LIMIT 1";
            const int readOnly = 1, noFollow = 0x01000000;
            IntPtr db = IntPtr.Zero, statement = IntPtr.Zero;
            var timer = Stopwatch.StartNew();
            Progress expired = delegate { return timer.ElapsedMilliseconds > 1200 ? 1 : 0; };
            try {
                if (!Local(home)) return null;
                var path = Path.GetFullPath(Path.Combine(home, "state.db"));
                if (!File.Exists(path)) return null;
                foreach (string suffix in new[] { "", "-wal", "-shm", "-journal" }) {
                    string file = path + suffix;
                    if (File.Exists(file) && (File.GetAttributes(file) & FileAttributes.ReparsePoint) != 0) return null;
                }
                if (sqlite3_open_v2(Encoding.UTF8.GetBytes(path + "\0"), out db, readOnly | noFollow, IntPtr.Zero) != 0 ||
                    sqlite3_db_readonly(db, "main") != 1 || sqlite3_set_authorizer(db, Authorizer, IntPtr.Zero) != 0) return null;
                // Default busy timeout is zero. Bound even a scan of an unindexed store.
                sqlite3_progress_handler(db, 1000, expired, IntPtr.Zero);
                if (sqlite3_prepare_v2(db, sql, -1, out statement, IntPtr.Zero) != 0 || sqlite3_step(statement) != Row) return null;
                var counts = new long[4];
                for (int i = 0; i < counts.Length; i++) {
                    if (sqlite3_column_type(statement,i) != Integer) return null;
                    counts[i] = sqlite3_column_int64(statement,i);
                    if (counts[i] < 0) return null;
                }
                int kind = sqlite3_column_type(statement,4);
                if (kind != Integer && kind != Float) return null;
                double timestamp = sqlite3_column_double(statement,4);
                DateTime now = DateTime.UtcNow;
                if (!(timestamp > 0 && timestamp <= (now - new DateTime(1970,1,1)).TotalSeconds + 120)) return null;
                long cached = checked(counts[2] + counts[3]);
                long total = checked(counts[0] + counts[1] + cached);
                if (total == 0) return null; // A newly opened session has no reading yet.
                return new HermesUsage { Input = counts[0], Output = counts[1], Cache = cached, Total = total,
                    StartedUtc = DateTimeOffset.FromUnixTimeSeconds((long)timestamp).UtcDateTime, ReadUtc = now };
            } catch (Exception e) {
                if (e is ArgumentException || e is IOException || e is UnauthorizedAccessException ||
                    e is System.Security.SecurityException || e is NotSupportedException || e is OverflowException ||
                    e is DllNotFoundException || e is EntryPointNotFoundException || e is BadImageFormatException) return null;
                throw;
            } finally {
                if (statement != IntPtr.Zero) sqlite3_finalize(statement);
                if (db != IntPtr.Zero) sqlite3_close(db);
                GC.KeepAlive(expired);
            }
        }

        private const string Library = "winsqlite3.dll";
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int Authorize(IntPtr user, int action, string table, string column, string database, IntPtr source);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int Progress(IntPtr user);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_open_v2(byte[] path, out IntPtr db, int flags, IntPtr vfs);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_db_readonly(IntPtr db, string schema);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_set_authorizer(IntPtr db, Authorize callback, IntPtr user);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        private static extern void sqlite3_progress_handler(IntPtr db, int steps, Progress callback, IntPtr user);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_prepare_v2(IntPtr db, string sql, int bytes, out IntPtr statement, IntPtr tail);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_step(IntPtr statement);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_column_type(IntPtr statement, int index);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        private static extern long sqlite3_column_int64(IntPtr statement, int index);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        private static extern double sqlite3_column_double(IntPtr statement, int index);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_finalize(IntPtr statement);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32), DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_close(IntPtr db);
    }
}
