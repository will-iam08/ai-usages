using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using Microsoft.Win32;

namespace AIUsages.Windows {
    // Detection is an allow-list of executable names and exact local display names.
    // It never opens account state, launchers, models or user files.
    internal static class ToolInventory {
        private sealed class Tool {
            public readonly string Name;
            public readonly string[] Commands;
            public readonly string[] Titles;
            public Tool(string name, string[] commands, params string[] titles) {
                Name=name; Commands=commands; Titles=titles;
            }
        }
        private static readonly Tool[] Known = {
            new Tool("Hermes Agent", new[] {"hermes", "hermes-acp"}, "Hermes Agent", "Hermes Desktop"),
            new Tool("Claude Code", new[] {"claude"}, "Claude Code"),
            new Tool("Antigravity", new[] {"agy"}, "Antigravity", "Google Antigravity"),
            new Tool("DeepSeek Harness", new[] {"dsh", "deepseek-harness"}, "DeepSeek Harness"),
            new Tool("Cursor", new[] {"cursor"}, "Cursor", "Cursor (User)", "Cursor (System)"),
            new Tool("Windsurf", new[] {"windsurf"}, "Windsurf", "Windsurf (User)", "Windsurf (System)"),
            new Tool("Devin", new[] {"devin"}, "Devin", "Devin (User)", "Devin (System)", "Devin CLI",
                "Devin Desktop", "Devin Desktop (User)", "Devin Desktop (System)"),
            new Tool("Ollama", new[] {"ollama"}, "Ollama"),
            new Tool("LM Studio", new[] {"lms"}, "LM Studio"),
            new Tool("Gemini CLI", new[] {"gemini"}, "Gemini CLI"),
            new Tool("OpenCode", new[] {"opencode"}, "OpenCode"),
            new Tool("GitHub Copilot CLI", new[] {"copilot"}, "GitHub Copilot CLI"),
            new Tool("Aider", new[] {"aider"}, "Aider"),
            new Tool("Claude Desktop", new string[0], "Claude", "Claude Desktop"),
            new Tool("ChatGPT", new string[0], "ChatGPT"),
            new Tool("Jan", new string[0], "Jan", "Jan AI"),
            new Tool("GPT4All", new string[0], "GPT4All")
        };
        private static readonly HashSet<string> KnownTitles = new HashSet<string>(
            Known.SelectMany(tool => tool.Titles), StringComparer.OrdinalIgnoreCase);

        internal static List<string> Match(ISet<string> titles, Func<string,bool> commandExists) {
            var result=new List<string>();
            foreach(var signature in Known)
                if (signature.Titles.Any(titles.Contains) || signature.Commands.Any(commandExists)) result.Add(signature.Name);
            return result;
        }

        private static bool HasCommand(List<string> locations, string command) {
            var names = new[] { command + ".exe", command + ".cmd", command + ".bat" };
            foreach (var root in locations)
                foreach (var name in names)
                    if (File.Exists(Path.Combine(root, name))) return true;
            return false;
        }

        internal static List<string> Detect() {
            var titles = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var pair in new[] {
                Tuple.Create(RegistryHive.CurrentUser, RegistryView.Default),
                Tuple.Create(RegistryHive.LocalMachine, RegistryView.Registry64),
                Tuple.Create(RegistryHive.LocalMachine, RegistryView.Registry32) }) {
                try {
                    using (var hive=RegistryKey.OpenBaseKey(pair.Item1,pair.Item2))
                    using (var root=hive.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Uninstall")) {
                        if (root == null) continue;
                        foreach(var key in root.GetSubKeyNames()) {
                            try {
                                using(var app=root.OpenSubKey(key)) {
                                    var title=app == null ? null : app.GetValue("DisplayName", null,
                                        RegistryValueOptions.DoNotExpandEnvironmentNames) as string;
                                    if (title != null && KnownTitles.Contains(title)) titles.Add(title);
                                }
                            } catch (System.Security.SecurityException) { }
                              catch (UnauthorizedAccessException) { }
                              catch (IOException) { }
                        }
                    }
                } catch (System.Security.SecurityException) { }
                  catch (UnauthorizedAccessException) { }
                  catch (IOException) { }
            }

            var roots = (Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator)
                .Select(x => x.Trim().Trim('"')).Where(x => !String.IsNullOrWhiteSpace(x)).Distinct(StringComparer.OrdinalIgnoreCase);
            var locations = new List<string>();
            foreach (var root in roots) {
                // Do not probe network shares or relative paths.
                if (root.Length >= 3 && Char.IsLetter(root[0]) && root[1] == ':' &&
                    (root[2] == Path.DirectorySeparatorChar || root[2] == Path.AltDirectorySeparatorChar))
                    locations.Add(root);
            }
            return Match(titles, command => HasCommand(locations, command));
        }
    }
}
