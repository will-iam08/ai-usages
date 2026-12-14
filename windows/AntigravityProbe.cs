using System;

namespace AIUsages.Windows {
    internal static class AntigravityProbe {
        private const string Reset = "2030-01-01T00:00:00Z";

        private static void Check(bool value, string label) {
            if (!value) throw new Exception(label);
        }
        private static object Bucket(string id, object left, string stamp = Reset) {
            return new { id = id, window = id.EndsWith("-5h") ? "5h" : "weekly",
                remaining_fraction = left, reset_time = stamp };
        }
        private static string Reply(params object[] buckets) {
            return Data.Encode(new {
                status = "SUCCESS", response = "fixture-only", conversation_id = "fixture-only",
                command = new { name = "usage", data = new { groups = new object[] {
                    new { name = "fixture-only", buckets = buckets },
                    new { buckets = new object[] { } }
                } } }
            });
        }
        public static int Main(string[] args) {
            if (Array.IndexOf(args, "--live") >= 0) {
                string status;
                var live = Antigravity.Read(out status);
                if (live.Count == 0) {
                    Console.Error.WriteLine(status);
                    return 1;
                }
                Console.WriteLine("PASS: Antigravity CLI returned {0} quota windows; no private values printed.", live.Count);
                return 0;
            }

            Check(!Antigravity.SupportsUsage("1.5.21") && !Antigravity.SupportsUsage("unknown") &&
                Antigravity.SupportsUsage("1.5.22\r\n") && Antigravity.SupportsUsage("v2.0.0"), "Version gate");
            Check(Antigravity.Failure("Sign in: fixture-only").StartsWith("Sign in") &&
                Antigravity.Failure("API key").Contains("AI Studio") &&
                !Antigravity.Failure("fixture-only").Contains("fixture-only"), "Sanitized error messages");

            string valid = Reply(Bucket("3p-weekly", 1), Bucket("gemini-weekly", 0),
                Bucket("3p-5h", 0.75m, "2029-12-31T19:00:00.345-05:00"),
                Bucket("gemini-5h", 0.125m), Bucket("gemini-5h", 0));
            var rows = Antigravity.Parse(valid);
            Check(rows.Count == 4 && rows[0].Name == "Gemini 5h" && rows[0].Used == 87.5 &&
                rows[1].Name == "Gemini Weekly" && rows[1].Used == 100 &&
                rows[2].Name == "Claude+GPT 5h" && rows[2].Used == 25 &&
                rows[3].Name == "Claude+GPT Weekly" && rows[3].Used == 0, "Pool order, percentages, deduplication");
            foreach (var row in rows) Check(row.Reset == 1893456000L, "UTC reset timestamp");
            var noReset = Antigravity.Parse(Reply(new { id = "3p-5h", window = "5h", remaining_fraction = 1 }));
            Check(noReset.Count == 1 && noReset[0].Reset == 0 && noReset[0].Used == 0,
                "A quota without a reported reset remains visible");

            Check(Antigravity.Parse(Reply(Bucket("gemini-5h", 1.01m), Bucket("gemini-5h", -1),
                Bucket("gemini-5h", null), Bucket("gemini-5h", "0.25"), Bucket("gemini-5h", true),
                Bucket("unknown", 0.25m), Bucket("gemini-5h", 1, ""), Bucket("3p-weekly", 1, "not-a-date"),
                Bucket("gemini-5h", 1, "2030-01-01T00:00:00"), Bucket("gemini-5h", 1, "1969-01-01T00:00:00Z"),
                new { id = "gemini-5h", window = "5h", remaining_count = 25, reset_time = Reset },
                new { id = "gemini-5h", window = "weekly", remaining_fraction = 1, reset_time = Reset },
                new { id = "3p-5h", window = "5h", remaining_fraction = 1, reset_time = Reset, disabled = true }
            )).Count == 0, "Reject malformed, disabled, count-only and unrelated buckets");

            var partial = Antigravity.Parse(Reply(null, Bucket("gemini-weekly", 0.5m),
                Bucket("gemini-argon-weekly", 0.5m), Bucket("3p-5h", "bad")));
            Check(partial.Count == 2 && partial[1].Name == "Argon Weekly", "Keep good windows");
            Check(Antigravity.Parse(Reply(Bucket("gemini-argon-weekly", 1),
                Bucket("gemini-argon-wtu-weekly", 1))).Count == 0, "Ambiguous Argon window");
            foreach (string invalid in new[] { null, "", "{", "[]", "{}", new string('x', Data.MaxJson + 1),
                valid.Replace("SUCCESS", "FAILURE"), valid.Replace("usage", "other") })
                Check(Antigravity.Parse(invalid).Count == 0, "Reject invalid envelope");
            Console.WriteLine("PASS: Antigravity schema, fractions, UTC resets, invalid data, version gate and safe errors.");
            return 0;
        }
    }
}
