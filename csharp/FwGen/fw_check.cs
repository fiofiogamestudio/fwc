using System.Text;
using System.Text.Json;
using System.Xml.Linq;

static class FwCheck
{
    internal static bool IsUnderPath(string path, string parent)
    {
        string fullPath = Path.GetFullPath(path);
        string fullParent = Path.TrimEndingDirectorySeparator(Path.GetFullPath(parent));
        var comparison = OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;
        string parentPrefix = Path.EndsInDirectorySeparator(fullParent)
            ? fullParent
            : fullParent + Path.DirectorySeparatorChar;
        return fullPath.Equals(fullParent, comparison)
            || fullPath.StartsWith(parentPrefix, comparison);
    }

    internal static bool ImportsProject(string projectPath, string expectedPath)
    {
        var projectDir = Path.GetDirectoryName(Path.GetFullPath(projectPath))
            ?? throw new InvalidOperationException($"project has no directory: {projectPath}");
        var expected = Path.GetFullPath(expectedPath);
        var comparison = OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;
        var document = XDocument.Load(projectPath, LoadOptions.None);
        foreach (var import in document.Descendants().Where(node => node.Name.LocalName == "Import"))
        {
            var condition = import.Attribute("Condition")?.Value.Trim();
            if (condition != null
                && (condition.Equals("false", StringComparison.OrdinalIgnoreCase)
                    || condition.Equals("'false'", StringComparison.OrdinalIgnoreCase)
                    || condition == "0"))
            {
                continue;
            }

            var value = import.Attribute("Project")?.Value;
            if (string.IsNullOrWhiteSpace(value))
            {
                continue;
            }
            var expanded = value
                .Replace("$(MSBuildProjectDirectory)", projectDir, StringComparison.OrdinalIgnoreCase)
                .Replace(
                    "$(MSBuildThisFileDirectory)",
                    projectDir + Path.DirectorySeparatorChar,
                    StringComparison.OrdinalIgnoreCase
                );
            if (expanded.Contains("$(", StringComparison.Ordinal))
            {
                continue;
            }
            var candidate = Path.GetFullPath(Path.IsPathFullyQualified(expanded)
                ? expanded
                : Path.Combine(projectDir, expanded));
            if (candidate.Equals(expected, comparison))
            {
                return true;
            }
        }
        return false;
    }

    private static readonly string[] GdSuffixes =
    [
        "_app",
        "_mode",
        "_context",
        "_system",
        "_service",
        "_logic",
        "_vm",
        "_vm_builder",
        "_actor",
        "_view",
        "_fx",
        "_form",
        "_widget",
        "_tool",
    ];

    private static readonly string[] CSharpSuffixes =
    [
        "_app",
        "_bridge",
        "_codec",
        "_runtime",
        "_context",
        "_config",
        "_core",
        "_system",
        "_state",
        "_rules",
        "_const",
        "_intent",
        "_event",
        "_compat",
        "_loader",
        "_repository",
        "_registry",
        "_diagnostics",
        "_catalog",
    ];

    private static readonly string[] TextExtensions =
    [
        ".cs",
        ".csproj",
        ".gd",
        ".godot",
        ".toml",
        ".tres",
        ".tscn",
        ".tpl",
    ];

    private static readonly string[] ForbiddenReferenceTexts =
    [
        "res://prefabs/ui",
        "prefabs/ui",
        "res://scenes/main.tscn",
        "csharp/core/authority",
        "csharp/core/run",
        "csharp/core/domain",
        "core/authority",
        "core/run",
        "core/domain",
        "&\"presentation\"",
        "phase = \"presentation\"",
    ];

    public static void Run(string root, FwConfig config)
    {
        var checker = new Checker(root, config);
        checker.Run();
    }

    private sealed class Checker
    {
        private readonly string _root;
        private readonly FwConfig _config;
        private readonly List<string> _errors = [];
        private readonly List<string> _warnings = [];

        public Checker(string root, FwConfig config)
        {
            _root = Path.GetFullPath(root);
            _config = config;
        }

        public void Run()
        {
            try { _config.Runtime.ValidateProject(_root, _config); }
            catch (InvalidOperationException ex) { Error(ex.Message); }
            CheckFwToml();
            CheckProjectGodot();
            CheckToolchain();
            CheckRequiredLayout();
            CheckSchemas();
            CheckForbiddenDirs();
            CheckRoleDirs();
            CheckPrefabRoleScripts();
            CheckGeneratedFiles();
            CheckGeneratedManifest();
            CheckFileSuffixes();
            CheckCSharpBridgeEntries();
            CheckForbiddenReferences();

            foreach (string warning in _warnings)
            {
                Console.WriteLine($"[warn] {warning}");
            }

            if (_errors.Count > 0)
            {
                foreach (string error in _errors)
                {
                    Console.Error.WriteLine($"[error] {error}");
                }
                throw new InvalidOperationException($"fw check failed: {_errors.Count} error(s)");
            }

            Console.WriteLine("fw check passed.");
        }

        private void CheckGeneratedManifest()
        {
            try
            {
                GenerationManifest.Verify(_root, _config);
            }
            catch (Exception ex)
            {
                Error(ex.Message);
            }
        }

        private void CheckSchemas()
        {
            try
            {
                string systems = _config.SystemsSchemaPath(_root);
                if (File.Exists(systems))
                {
                    var schema = SystemSchemaParser.Parse(_root, systems, _config.Runtime);
                    _config.Runtime.ValidateSystems(schema);
                }
            }
            catch (Exception ex)
            {
                Error($"invalid system schema: {ex.Message}");
            }

            if (_config.Runtime.GenerateBridge) CheckBridgeSchema(_config.BridgeSchemaDir(_root));
            CheckProtoSchema(_config.ConfigSchemaDir(_root), "config");
        }

        private void CheckBridgeSchema(string dir)
        {
            try
            {
                var schema = ProtoSchema.ParseFiles(BridgeSchema.SchemaFiles(dir));
                if (string.IsNullOrWhiteSpace(schema.Package))
                {
                    Error("bridge schema must declare one shared package");
                }
            }
            catch (Exception ex)
            {
                Error($"invalid bridge schema: {ex.Message}");
            }
        }

        private void CheckProtoSchema(string dir, string label)
        {
            if (!Directory.Exists(dir))
            {
                return;
            }
            try
            {
                ProtoSchema.ParseFiles(Directory.GetFiles(dir, "*.proto").OrderBy(item => item, StringComparer.Ordinal));
            }
            catch (Exception ex)
            {
                Error($"invalid {label} schema: {ex.Message}");
            }
        }

        private void CheckFwToml()
        {
            RequireFile(Path.Combine(_root, "fw.toml"), "fw.toml");

            RequireConfigValue("project", "name");
            RequireConfigValue("schema", "system");
            if (_config.Runtime.GenerateBridge) RequireConfigValue("schema", "bridge");
            RequireConfigValue("schema", "config");
            RequireConfigValue("gen", "gdscript");
            if (_config.Runtime.GenerateCSharp) RequireConfigValue("gen", "csharp");
            RequireConfigValue("data", "config");
            RequireConfigValue("pack", "config");
            RequireConfigValue("script", "gdscript");
            if (_config.Runtime.GenerateCSharp) RequireConfigValue("script", "csharp");
            if (_config.Runtime.GameUsesCSharp) RequireConfigValue("dotnet", "game");
            RequireConfigValue("dotnet", "fwgen");
            RequireConfigValues("use", "game");
            RequireConfigValues("use", "host");
            try
            {
                Craft.ValidateProjectName(_config.ProjectName());
            }
            catch (Exception ex)
            {
                Error($"invalid [project].name: {ex.Message}");
            }
        }

        private void CheckProjectGodot()
        {
            string path = Path.Combine(_root, "project.godot");
            RequireFile(path, "project.godot");
            if (!File.Exists(path))
            {
                return;
            }

            string text = File.ReadAllText(path, Encoding.UTF8);
            if (!_config.Runtime.GameUsesCSharp)
            {
                if (System.Text.RegularExpressions.Regex.IsMatch(text, "(?m)^\\s*\\[dotnet\\]\\s*$"))
                    Error("GDScript project.godot must not contain a [dotnet] section");
                return;
            }
            var match = System.Text.RegularExpressions.Regex.Match(
                text,
                "(?m)^\\s*project/assembly_name\\s*=\\s*\"([^\"]+)\"\\s*$"
            );
            if (!match.Success)
            {
                Error("project.godot must define [dotnet] project/assembly_name");
                return;
            }

            string expected = _config.ProjectName();
            string actual = match.Groups[1].Value;
            if (!string.Equals(actual, expected, StringComparison.Ordinal))
            {
                Error($"project.godot assembly name `{actual}` must match [project].name `{expected}`");
            }
        }

        private void CheckToolchain()
        {
            string globalPath = Path.Combine(_root, "global.json");
            string propsPath = Path.Combine(_root, "Directory.Build.props");
            string gameProject = _config.CSharpProjectPath(_root);
            string generatorProject = _config.GeneratorProjectPath(_root);
            RequireFile(globalPath, "global.json");
            RequireFile(propsPath, "Directory.Build.props");
            if (_config.Runtime.GameUsesCSharp) RequireFile(gameProject, "[dotnet].game");
            RequireFile(generatorProject, "[dotnet].fwgen");
            if (_config.HasHostProject())
            {
                RequireFile(_config.HostProjectPath(_root), "[dotnet].host");
            }

            string pinnedGodotSdk = "";

            if (File.Exists(globalPath))
            {
                try
                {
                    using JsonDocument document = JsonDocument.Parse(File.ReadAllText(globalPath, Encoding.UTF8));
                    JsonElement root = document.RootElement;
                    bool hasSdk = root.TryGetProperty("sdk", out JsonElement sdk)
                        && sdk.TryGetProperty("version", out JsonElement sdkVersion)
                        && !string.IsNullOrWhiteSpace(sdkVersion.GetString());
                    string? godotSdk = null;
                    if (
                        root.TryGetProperty("msbuild-sdks", out JsonElement sdks)
                        && sdks.TryGetProperty("Godot.NET.Sdk", out JsonElement godotVersion)
                    )
                    {
                        godotSdk = godotVersion.GetString();
                    }
                    bool hasGodot = !string.IsNullOrWhiteSpace(godotSdk);
                    pinnedGodotSdk = godotSdk ?? "";
                    if (!hasSdk || (_config.Runtime.GameUsesCSharp && !hasGodot))
                    {
                        Error(_config.Runtime.GameUsesCSharp
                            ? "global.json must pin sdk.version and msbuild-sdks/Godot.NET.Sdk"
                            : "global.json must pin sdk.version for the generation tool");
                    }
                }
                catch (Exception ex) when (ex is JsonException or IOException)
                {
                    Error($"invalid global.json: {ex.Message}");
                }
            }

            string targetFramework = "";
            if (File.Exists(propsPath))
            {
                string props = File.ReadAllText(propsPath, Encoding.UTF8);
                var targetMatch = System.Text.RegularExpressions.Regex.Match(
                    props,
                    "<TargetFramework>\\s*([^<]+?)\\s*</TargetFramework>"
                );
                if (!targetMatch.Success)
                {
                    Error("Directory.Build.props must define TargetFramework");
                }
                else
                {
                    targetFramework = targetMatch.Groups[1].Value;
                }
            }

            if (_config.Runtime.GameUsesCSharp && File.Exists(gameProject))
            {
                string project = File.ReadAllText(gameProject, Encoding.UTF8);
                if (!HasProjectImport(gameProject, _config.GameKitPropsPath(_root)))
                {
                    Error($"{Rel(gameProject)} must import csharp/_gen/_fw_game.props");
                }
                var sdkMatch = System.Text.RegularExpressions.Regex.Match(
                    project,
                    "<Project\\b[^>]*\\bSdk=[\"']Godot\\.NET\\.Sdk(?:/([^\"']+))?[\"']"
                );
                if (!sdkMatch.Success)
                {
                    Error($"{Rel(gameProject)} must use Godot.NET.Sdk");
                }
                else if (
                    sdkMatch.Groups[1].Success
                    && pinnedGodotSdk.Length > 0
                    && !string.Equals(sdkMatch.Groups[1].Value, pinnedGodotSdk, StringComparison.Ordinal)
                )
                {
                    Error($"{Rel(gameProject)} Godot.NET.Sdk must match global.json ({pinnedGodotSdk})");
                }

                var projectTargetMatch = System.Text.RegularExpressions.Regex.Match(
                    project,
                    "<TargetFramework>\\s*([^<]+?)\\s*</TargetFramework>"
                );
                if (
                    projectTargetMatch.Success
                    && targetFramework.Length > 0
                    && !string.Equals(projectTargetMatch.Groups[1].Value, targetFramework, StringComparison.Ordinal)
                )
                {
                    Error($"{Rel(gameProject)} TargetFramework must match Directory.Build.props ({targetFramework})");
                }
            }

            if (_config.HasHostProject() && File.Exists(_config.HostProjectPath(_root)))
            {
                var hostProject = _config.HostProjectPath(_root);
                if (!HasProjectImport(hostProject, _config.HostKitPropsPath(_root)))
                {
                    Error($"{Rel(hostProject)} must import csharp/_gen/_fw_host.props");
                }
            }

            string? generatorDir = Path.GetDirectoryName(generatorProject);
            string? frameworkCSharpDir = generatorDir == null ? null : Directory.GetParent(generatorDir)?.FullName;
            string? frameworkRoot = frameworkCSharpDir == null ? null : Directory.GetParent(frameworkCSharpDir)?.FullName;
            string frameworkPropsPath = frameworkRoot == null
                ? ""
                : Path.Combine(frameworkRoot, "Directory.Build.props");
            if (frameworkPropsPath.Length > 0 && File.Exists(frameworkPropsPath) && targetFramework.Length > 0)
            {
                string frameworkProps = File.ReadAllText(frameworkPropsPath, Encoding.UTF8);
                var frameworkTargetMatch = System.Text.RegularExpressions.Regex.Match(
                    frameworkProps,
                    "<TargetFramework>\\s*([^<]+?)\\s*</TargetFramework>"
                );
                if (
                    !frameworkTargetMatch.Success
                    || !string.Equals(frameworkTargetMatch.Groups[1].Value, targetFramework, StringComparison.Ordinal)
                )
                {
                    Error($"{Rel(frameworkPropsPath)} TargetFramework must match Directory.Build.props ({targetFramework})");
                }
            }
        }

        private bool HasProjectImport(string projectPath, string expectedPath)
        {
            try
            {
                return ImportsProject(projectPath, expectedPath);
            }
            catch (Exception ex) when (ex is IOException or System.Xml.XmlException or InvalidOperationException)
            {
                Error($"invalid {Rel(projectPath)}: {ex.Message}");
                return false;
            }
        }

        private void CheckRequiredLayout()
        {
            foreach (var (key, path) in new[] {
                ("scenes", _config.ScenesDir(_root)), ("prefabs", _config.PrefabsDir(_root)),
                ("tools", _config.ToolsDir(_root)), ("tests", _config.TestsDir(_root)) })
            {
                if (_config.HasValue("layout", key)) RequireDir(path, $"[layout].{key}");
            }
            RequireFile(_config.SystemsSchemaPath(_root), "[schema].system");
            if (_config.Runtime.GenerateBridge) RequireDir(_config.BridgeSchemaDir(_root), "[schema].bridge");
            RequireDir(_config.ConfigSchemaDir(_root), "[schema].config");
            RequireDir(_config.ConfigDataDir(_root), "[data].config");

            string gdRoot = _config.PathValue(_root, "script", "gdscript", "scripts");
            string csharpRoot = _config.PathValue(_root, "script", "csharp", "csharp");
            string gdGen = _config.GodotGenDir(_root);
            string csharpGen = Path.GetDirectoryName(_config.CoreSystemsCsPath(_root)) ?? Path.Combine(_root, "csharp", "_gen");

            RequireDir(gdRoot, "[script].gdscript");
            RequireDir(gdGen, "[gen].gdscript");
            if (_config.Runtime.GenerateCSharp)
            {
                RequireDir(csharpRoot, "[script].csharp");
                RequireDir(csharpGen, "[gen].csharp");
            }
            if (_config.HasFweGen())
            {
                RequireDir(_config.FweGenDir(_root), "[gen].fwe");
            }

            if (_config.Runtime.GameUsesCSharp)
            {
                RequireDir(Path.Combine(csharpRoot, "bridge"), "csharp/bridge");
                RequireDir(Path.Combine(csharpRoot, "core"), "csharp/core");
                RequireDir(Path.Combine(csharpRoot, "core", "system"), "csharp/core/system");
            }
        }

        private void CheckForbiddenDirs()
        {
            var gd = _config.PathValue(_root, "script", "gdscript", "scripts");
            var cs = _config.PathValue(_root, "script", "csharp", "csharp");
            ForbidPath(Rel(Path.Combine(_config.PrefabsDir(_root), "ui")), "use prefab form or widget roles");
            ForbidPath(Rel(Path.Combine(_config.ScenesDir(_root), "main.tscn")), "use scenes app/main.tscn");
            ForbidPath(Rel(Path.Combine(gd, "gen")), "use the configured _gen directory");
            ForbidPath(Rel(Path.Combine(cs, "gen")), "use the configured _gen directory");
            ForbidPath(Rel(Path.Combine(cs, "core", "authority")), "use core");
            ForbidPath(Rel(Path.Combine(cs, "core", "run")), "use core directly");
            ForbidPath(Rel(Path.Combine(cs, "core", "domain")), "use core/{state,rules,config,const}");
            ForbidPath("data/_gen", "use the configured pack directory for packed config");
        }

        private void CheckRoleDirs()
        {
            var prefabs = Rel(_config.PrefabsDir(_root));
            var scenes = Rel(_config.ScenesDir(_root));
            CheckAllowedSubdirs(prefabs, ["actor", "form", "fx", "widget"]);
            CheckNoRootFiles(prefabs, "put prefab resources into actor, form, widget or fx roles");

            CheckAllowedSubdirs(scenes, ["app", "env"]);
            CheckNoRootFiles(scenes, "put scenes into app or env roles");

            CheckAllowedSubdirs(Rel(Path.Combine(_config.PathValue(_root, "script", "csharp", "csharp"), "core")), ["config", "const", "loader", "rules", "state", "system"]);

            string docsRoot = Path.Combine(_root, "docs");
            if (Directory.Exists(docsRoot))
            {
                foreach (string file in Directory.GetFiles(docsRoot, "*.md", SearchOption.TopDirectoryOnly))
                {
                    Error($"{Rel(file)} is not allowed; project docs must live under docs/<domain>/");
                }
            }
        }

        private void CheckPrefabRoleScripts()
        {
            var prefabs = Rel(_config.PrefabsDir(_root));
            CheckPrefabRoleScript(prefabs + "/actor", "_actor.gd", []);
            CheckPrefabRoleScript(prefabs + "/fx", "_fx.gd", ["res://fw/scripts/fw/vu/fx/_fx.gd"]);
            CheckPrefabRoleScript(prefabs + "/form", "_form.gd", ["res://fw/scripts/fw/vu/ui/form/_form.gd"]);
            CheckPrefabRoleScript(prefabs + "/widget", "_widget.gd", ["res://fw/scripts/fw/vu/ui/widget/_widget.gd"]);
        }

        private void CheckPrefabRoleScript(string relativeDir, string scriptSuffix, IReadOnlyCollection<string> allowedScripts)
        {
            string dir = Path.Combine(_root, relativeDir);
            if (!Directory.Exists(dir))
            {
                return;
            }

            foreach (string file in Directory.GetFiles(dir, "*.tscn", SearchOption.AllDirectories))
            {
                string? scriptPath = ReadRootScriptPath(file);
                if (scriptPath == null)
                {
                    Error($"{Rel(file)} root node must have a script");
                    continue;
                }
                if (scriptPath.EndsWith(scriptSuffix, StringComparison.Ordinal) || allowedScripts.Contains(scriptPath))
                {
                    continue;
                }
                Error($"{Rel(file)} root script must end with {scriptSuffix}; got {scriptPath}");
            }
        }

        private string? ReadRootScriptPath(string file)
        {
            return ReadRootScriptPath(file, new HashSet<string>(StringComparer.OrdinalIgnoreCase));
        }

        private string? ReadRootScriptPath(string file, HashSet<string> visited)
        {
            string fullPath = Path.GetFullPath(file);
            if (!File.Exists(fullPath) || !visited.Add(fullPath))
            {
                return null;
            }

            var scriptsById = new Dictionary<string, string>(StringComparer.Ordinal);
            var scenesById = new Dictionary<string, string>(StringComparer.Ordinal);
            bool inRootNode = false;
            bool sawRootNode = false;
            string? inheritedScenePath = null;

            foreach (string line in File.ReadLines(fullPath, Encoding.UTF8))
            {
                if (line.StartsWith("[ext_resource", StringComparison.Ordinal))
                {
                    string? path = ExtractQuotedAttribute(line, "path");
                    string? id = ExtractQuotedAttribute(line, "id");
                    if (path != null && id != null)
                    {
                        if (line.Contains("type=\"Script\"", StringComparison.Ordinal))
                        {
                            scriptsById[id] = path;
                        }
                        else if (line.Contains("type=\"PackedScene\"", StringComparison.Ordinal))
                        {
                            scenesById[id] = path;
                        }
                    }
                    continue;
                }

                if (line.StartsWith("[node ", StringComparison.Ordinal))
                {
                    if (sawRootNode)
                    {
                        inRootNode = false;
                        continue;
                    }
                    sawRootNode = true;
                    inRootNode = true;
                    string? inheritedId = ExtractExtResourceId(line);
                    if (inheritedId != null && scenesById.TryGetValue(inheritedId, out string? scenePath))
                    {
                        inheritedScenePath = scenePath;
                    }
                    continue;
                }

                if (!inRootNode || !line.StartsWith("script = ExtResource(", StringComparison.Ordinal))
                {
                    continue;
                }

                string? scriptId = ExtractExtResourceId(line);
                if (scriptId == null)
                {
                    return null;
                }
                return scriptsById.TryGetValue(scriptId, out string? scriptPath) ? scriptPath : null;
            }

            if (inheritedScenePath != null && inheritedScenePath.StartsWith("res://", StringComparison.Ordinal))
            {
                string inheritedFile = Path.Combine(
                    _root,
                    inheritedScenePath[6..].Replace('/', Path.DirectorySeparatorChar)
                );
                return ReadRootScriptPath(inheritedFile, visited);
            }
            return null;
        }

        private static string? ExtractQuotedAttribute(string line, string name)
        {
            var match = System.Text.RegularExpressions.Regex.Match(
                line,
                $@"(?<![A-Za-z0-9_]){System.Text.RegularExpressions.Regex.Escape(name)}=""([^""]*)"""
            );
            return match.Success ? match.Groups[1].Value : null;
        }

        private static string? ExtractExtResourceId(string line)
        {
            const string Marker = "ExtResource(\"";
            int start = line.IndexOf(Marker, StringComparison.Ordinal);
            if (start < 0)
            {
                return null;
            }
            start += Marker.Length;
            int end = line.IndexOf('"', start);
            return end < 0 ? null : line[start..end];
        }

        private void CheckGeneratedFiles()
        {
            CheckGeneratedDir(_config.GodotGenDir(_root));
            CheckGeneratedDir(Path.GetDirectoryName(_config.CoreSystemsCsPath(_root)) ?? Path.Combine(_root, "csharp", "_gen"));
            CheckGeneratedDir(_config.GodotFwDir(_root));
            if (_config.HasFweGen())
            {
                CheckGeneratedDir(_config.FweGenDir(_root));
            }
        }

        private void CheckFileSuffixes()
        {
            string gdRoot = _config.PathValue(_root, "script", "gdscript", "scripts");
            string gdGen = _config.GodotGenDir(_root);
            string gdFw = _config.GodotFwDir(_root);
            if (Directory.Exists(gdRoot))
            {
                foreach (string file in Directory.GetFiles(gdRoot, "*.gd", SearchOption.AllDirectories))
                {
                    if (IsUnder(file, gdGen) || IsUnder(file, gdFw))
                    {
                        continue;
                    }
                    CheckSuffix(file, _config.Runtime.GameUsesCSharp
                        ? GdSuffixes
                        : [.. GdSuffixes, "_rules", "_state", "_config", "_intent", "_event"]);
                }
            }

            string toolsRoot = _config.ToolsDir(_root);
            if (Directory.Exists(toolsRoot))
            {
                foreach (string file in Directory.GetFiles(toolsRoot, "*.gd", SearchOption.AllDirectories))
                {
                    CheckSuffix(file, ["_tool"]);
                }
            }

            string csharpRoot = _config.PathValue(_root, "script", "csharp", "csharp");
            string csharpGen = Path.GetDirectoryName(_config.CoreSystemsCsPath(_root)) ?? Path.Combine(_root, "csharp", "_gen");
            if (Directory.Exists(csharpRoot))
            {
                foreach (string file in Directory.GetFiles(csharpRoot, "*.cs", SearchOption.AllDirectories))
                {
                    if (IsUnder(file, csharpGen))
                    {
                        continue;
                    }
                    if (IsGodotCSharpAdapter(file))
                    {
                        continue;
                    }
                    CheckSuffix(file, CSharpSuffixes);
                }
            }

            string dsRoot = Path.Combine(_root, "ds");
            if (Directory.Exists(dsRoot))
            {
                foreach (string file in Directory.GetFiles(dsRoot, "*.cs", SearchOption.AllDirectories))
                {
                    if (IsUnder(file, Path.Combine(dsRoot, "bin")) || IsUnder(file, Path.Combine(dsRoot, "obj")))
                    {
                        continue;
                    }
                    CheckSuffix(file, CSharpSuffixes);
                }
            }
        }

        private void CheckCSharpBridgeEntries()
        {
            string csharpRoot = _config.PathValue(_root, "script", "csharp", "csharp");
            string bridgeDir = Path.Combine(csharpRoot, "bridge");
            if (!Directory.Exists(bridgeDir))
            {
                return;
            }

            foreach (string file in Directory.GetFiles(bridgeDir, "*_bridge.cs", SearchOption.TopDirectoryOnly))
            {
                string expected = Path.GetFileNameWithoutExtension(file);
                string text = File.ReadAllText(file, Encoding.UTF8);
                var matches = System.Text.RegularExpressions.Regex.Matches(
                    text,
                    @"\bpublic\s+(?:sealed\s+)?partial\s+class\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*(?:Godot\.)?Node\b"
                );
                if (matches.Count != 1)
                {
                    Error($"{Rel(file)} must expose exactly one public partial Godot.Node bridge entry");
                    continue;
                }
                var match = matches[0];
                if (!string.Equals(match.Groups[1].Value, expected, StringComparison.Ordinal))
                {
                    Error($"{Rel(file)} class `{match.Groups[1].Value}` must exactly match filename `{expected}`");
                }
            }
        }

        private void CheckForbiddenReferences()
        {
            var templateRoot = Path.Combine(FrameworkPaths.FromConfig(_root, _config), "templates", "fw_new", "default");
            var roots = new List<string>
            {
                Path.Combine(_root, "project.godot"),
                _config.PathValue(_root, "script", "gdscript", "scripts"),
                _config.PathValue(_root, "script", "csharp", "csharp"),
                _config.SystemsSchemaPath(_root),
                _config.BridgeSchemaDir(_root),
                _config.ConfigSchemaDir(_root),
                _config.PrefabsDir(_root),
                _config.ScenesDir(_root),
                templateRoot,
            };

            foreach (string root in roots)
            {
                if (File.Exists(root))
                {
                    CheckReferencesInFile(root);
                    continue;
                }
                if (!Directory.Exists(root))
                {
                    continue;
                }
                foreach (string file in Directory.GetFiles(root, "*", SearchOption.AllDirectories))
                {
                    if (IsUnder(file, Path.Combine(templateRoot, "docs")))
                    {
                        continue;
                    }
                    if (TextExtensions.Contains(Path.GetExtension(file), StringComparer.OrdinalIgnoreCase))
                    {
                        CheckReferencesInFile(file);
                    }
                }
            }
        }

        private void CheckGeneratedDir(string dir)
        {
            if (!Directory.Exists(dir))
            {
                return;
            }
            foreach (string file in Directory.GetFiles(dir, "*", SearchOption.AllDirectories))
            {
                string name = Path.GetFileName(file);
                if (!name.StartsWith("_", StringComparison.Ordinal))
                {
                    Error($"{Rel(file)} is generated output but does not start with '_'");
                }
            }
        }

        private void CheckReferencesInFile(string file)
        {
            string text;
            try
            {
                text = File.ReadAllText(file, Encoding.UTF8);
            }
            catch (Exception ex)
            {
                Warn($"cannot read {Rel(file)}: {ex.Message}");
                return;
            }

            var relocatedReferences = new[]
            {
                Rel(_config.PrefabsDir(_root)) + "/ui",
                Rel(_config.ScenesDir(_root)) + "/main.tscn",
            };
            foreach (string forbidden in ForbiddenReferenceTexts.Concat(relocatedReferences).Distinct(StringComparer.Ordinal))
            {
                if (text.Contains(forbidden, StringComparison.Ordinal))
                {
                    Error($"{Rel(file)} contains forbidden reference '{forbidden}'");
                }
            }
        }

        private void CheckAllowedSubdirs(string relativePath, IReadOnlyCollection<string> allowed)
        {
            string dir = Path.Combine(_root, relativePath);
            if (!Directory.Exists(dir))
            {
                return;
            }
            foreach (string child in Directory.GetDirectories(dir))
            {
                string name = Path.GetFileName(child);
                if (!allowed.Contains(name))
                {
                    Error($"{Rel(child)} is not an allowed directory under {relativePath}");
                }
            }
        }

        private void CheckNoRootFiles(string relativePath, string hint)
        {
            string dir = Path.Combine(_root, relativePath);
            if (!Directory.Exists(dir))
            {
                return;
            }
            foreach (string file in Directory.GetFiles(dir, "*", SearchOption.TopDirectoryOnly))
            {
                Error($"{Rel(file)} is not allowed; {hint}");
            }
        }

        private void CheckSuffix(string file, IReadOnlyCollection<string> suffixes)
        {
            string name = Path.GetFileNameWithoutExtension(file);
            if (!suffixes.Any(suffix => name.EndsWith(suffix, StringComparison.Ordinal)))
            {
                Error($"{Rel(file)} must end with one of: {string.Join(", ", suffixes)}");
            }
        }

        private static bool IsGodotCSharpAdapter(string file)
        {
            string name = Path.GetFileNameWithoutExtension(file);
            if (string.IsNullOrEmpty(name) || !char.IsUpper(name[0]))
            {
                return false;
            }

            string text;
            try
            {
                text = File.ReadAllText(file, Encoding.UTF8);
            }
            catch
            {
                return false;
            }

            return text.Contains("[GlobalClass]", StringComparison.Ordinal)
                && text.Contains($"partial class {name}", StringComparison.Ordinal);
        }

        private void RequireConfigValue(string section, string key)
        {
            if (!_config.HasValue(section, key))
            {
                Error($"fw.toml missing [{section}].{key}");
                return;
            }
            if (string.IsNullOrWhiteSpace(_config.Value(section, key, "")))
            {
                Error($"fw.toml [{section}].{key} cannot be empty");
            }
        }

        private void RequireConfigValues(string section, string key)
        {
            if (!_config.HasValues(section, key))
            {
                Error($"fw.toml missing [{section}].{key}");
            }
        }

        private void RequireDir(string path, string label)
        {
            if (!Directory.Exists(path))
            {
                Error($"{label} directory not found: {Rel(path)}");
            }
        }

        private void RequireFile(string path, string label)
        {
            if (!File.Exists(path))
            {
                Error($"{label} file not found: {Rel(path)}");
            }
        }

        private void ForbidPath(string relativePath, string hint)
        {
            string path = Path.Combine(_root, relativePath);
            if (Directory.Exists(path) || File.Exists(path))
            {
                Error($"{relativePath} is deprecated; {hint}");
            }
        }

        private bool IsUnder(string path, string parent)
        {
            return IsUnderPath(path, parent);
        }

        private string Rel(string path)
        {
            return Path.GetRelativePath(_root, path).Replace(Path.DirectorySeparatorChar, '/');
        }

        private void Error(string message)
        {
            _errors.Add(message);
        }

        private void Warn(string message)
        {
            _warnings.Add(message);
        }
    }
}
