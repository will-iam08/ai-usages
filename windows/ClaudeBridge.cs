using System;
using System.IO;

namespace AIUsages.Windows {
    internal static class ClaudeBridge {
        private static int Main() {
            try {
                if (Data.WriteClaude(Data.ClaudePath, Data.Json(Data.ReadBounded(Console.In)), Quota.Now()))
                    Console.WriteLine("AI Usages connected");
                else Console.WriteLine("AI Usages: no quota reported");
                return 0;
            } catch (IOException) { return 1; }
              catch (InvalidDataException) { return 1; }
              catch (UnauthorizedAccessException) { return 1; }
              catch (ArgumentException) { return 1; }
              catch (InvalidOperationException) { return 1; }
        }
    }
}
