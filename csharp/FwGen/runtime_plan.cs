using System.Text.RegularExpressions;

// One runtime decision supplies both generation and verification output contracts.
sealed class RuntimePlan
{
    private RuntimePlan(string game, bool hasHostProject)
    {
        Game = game;
        GenerateCSharp = GameUsesCSharp || hasHostProject;
    }

    public string Game { get; }
    public bool GameUsesCSharp => Game == "csharp";
    public bool GenerateCSharp { get; }
    public bool GenerateBridge => GameUsesCSharp;

    public static RuntimePlan From(FwConfig config)
    {
        var game = config.Value("runtime", "game", "csharp");
        if (game is not ("csharp" or "gdscript"))
        {
            throw new InvalidOperationException("fw.toml [runtime].game must be csharp or gdscript");
        }
        if (game == "gdscript")
        {
            if (config.HasValue("dotnet", "game"))
            {
                throw new InvalidOperationException("fw.toml [runtime].game=gdscript cannot declare [dotnet].game; changing runtime does not migrate existing C# gameplay");
            }
            if (config.HasHostProject() || config.HostKits().Count > 0)
            {
                throw new InvalidOperationException("fw.toml [runtime].game=gdscript does not support a host project yet; [use].host must be [] and [dotnet].host must be absent");
            }
            var unsupported = config.GameKits().Where(kit => kit != "app").ToArray();
            if (unsupported.Length > 0)
            {
                throw new InvalidOperationException($"fw.toml [runtime].game=gdscript currently supports only the app kit; unsupported [use].game: {string.Join(", ", unsupported)}");
            }
        }
        return new RuntimePlan(game, config.HasHostProject());
    }

    public IReadOnlyList<string> SystemOutputs(string root, FwConfig config)
    {
        return GenerateCSharp
            ? [config.GodotSystemsGdPath(root), config.CoreSystemsCsPath(root)]
            : [config.GodotSystemsGdPath(root)];
    }

    public IReadOnlyList<string> BridgeOutputs(string root, FwConfig config)
    {
        return GenerateBridge ? AllBridgeOutputs(root, config) : [];
    }

    public IReadOnlyList<string> ConfigOutputs(string root, FwConfig config)
    {
        var outputs = new List<string> { config.ConfigGdPath(root) };
        if (GenerateCSharp)
        {
            outputs.Add(config.ConfigContractCsPath(root));
            outputs.Add(config.ConfigCodecCsPath(root));
        }
        if (config.HasFweGen()) outputs.Add(config.ConfigFwePath(root));
        return outputs;
    }

    public void ValidateSystems(SystemSchema schema)
    {
        if (!GenerateCSharp && (schema.Core.HasDeclarations || schema.Core.Systems.Count > 0 || schema.Core.PhaseOrder.Count > 0))
        {
            throw new InvalidOperationException("[runtime].game=gdscript cannot declare core phases or systems; define gameplay systems under godot.*");
        }
    }

    public void ValidateProject(string root, FwConfig config)
    {
        if (GameUsesCSharp) return;

        // Inspect only the configured game paths. FwGen and other development tools
        // inside the framework may remain C# and are not game dependencies.
        var csharpGen = config.PathValue(root, "gen", "csharp", "csharp/_gen");
        var forbidden = AllBridgeOutputs(root, config).Concat(new[]
        {
            config.CSharpProjectPath(root),
            config.CoreSystemsCsPath(root),
            config.ConfigContractCsPath(root),
            config.ConfigCodecCsPath(root),
            config.GameKitPropsPath(root),
            config.HostKitPropsPath(root),
            Path.Combine(csharpGen, "_fwgen_manifest.json"),
            Path.Combine(config.GodotGenDir(root), "_bridge.gd.uid"),
        });
        foreach (var path in forbidden.Distinct(StringComparer.Ordinal))
        {
            // A shared custom GD/CS generation directory may hold the current manifest.
            if (Path.GetFullPath(path).Equals(config.GenerationManifestPath(root),
                    OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal))
            {
                continue;
            }
            if (File.Exists(path)) RejectDependency(root, path);
        }

        var csharpScripts = config.PathValue(root, "script", "csharp", "csharp");
        foreach (var directory in new[] { csharpScripts, csharpGen }.Distinct(StringComparer.Ordinal))
        {
            if (!Directory.Exists(directory)) continue;
            var script = Directory.EnumerateFiles(directory, "*.cs", SearchOption.AllDirectories).FirstOrDefault();
            if (script != null) RejectDependency(root, script);
        }

        var bridgeDir = config.BridgeSchemaDir(root);
        if (Directory.Exists(bridgeDir))
        {
            var schema = Directory.EnumerateFiles(bridgeDir, "*.proto", SearchOption.TopDirectoryOnly).FirstOrDefault();
            if (schema != null) RejectDependency(root, schema);
        }
        var project = Path.Combine(root, "project.godot");
        if (File.Exists(project)
            && Regex.IsMatch(File.ReadAllText(project), @"(?m)^\s*config/features\s*=\s*PackedStringArray\([^\r\n]*""C#"""))
        {
            throw new InvalidOperationException("[runtime].game=gdscript conflicts with the C# feature in project.godot; changing runtime does not migrate an existing game");
        }
        ValidateGodotReferences(root, config);
    }

    private static void ValidateGodotReferences(string root, FwConfig config)
    {
        // Catch direct script/resource references in the host's Godot sources, even
        // when the referenced C# file is outside [script].csharp. Dynamic loading
        // still needs an exported-runtime check; this is not a dependency resolver.
        var roots = new[]
        {
            config.PathValue(root, "script", "gdscript", "scripts"),
            Path.Combine(root, "scenes"),
            Path.Combine(root, "prefabs"),
        };
        foreach (var file in roots.Distinct(StringComparer.Ordinal).SelectMany(GodotSourceFiles)
            .Append(Path.Combine(root, "project.godot")))
        {
            if (!File.Exists(file)) continue;
            if (Path.GetExtension(file).Equals(".cs", StringComparison.OrdinalIgnoreCase)) RejectDependency(root, file);
            var text = Regex.Replace(File.ReadAllText(file), @"(?m)^\s*#.*$", "");
            var reference = Regex.Match(text,
                "[\"']res://[^\"'\\r\\n]*(?:\\.cs|/_csharp\\.gd)[\"']|\\bCSharpScript\\b",
                RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
            if (reference.Success)
            {
                throw new InvalidOperationException($"[runtime].game=gdscript has a C# resource reference in {Path.GetRelativePath(root, file).Replace('\\', '/')}: {reference.Value}; remove the runtime dependency before generating a GDScript project");
            }
        }
    }

    private static IEnumerable<string> GodotSourceFiles(string directory)
    {
        if (!Directory.Exists(directory) || File.Exists(Path.Combine(directory, ".gdignore"))) yield break;
        foreach (var file in Directory.EnumerateFiles(directory))
        {
            if (Path.GetExtension(file).ToLowerInvariant() is ".gd" or ".cs" or ".tscn" or ".tres") yield return file;
        }
        foreach (var child in Directory.EnumerateDirectories(directory))
        {
            if (Path.GetFileName(child).StartsWith(".", StringComparison.Ordinal)
                || new DirectoryInfo(child).LinkTarget != null) continue;
            foreach (var file in GodotSourceFiles(child)) yield return file;
        }
    }

    private static IReadOnlyList<string> AllBridgeOutputs(string root, FwConfig config)
    {
        return
        [
            Path.Combine(config.GodotGenDir(root), "_bridge.gd"),
            config.BridgeTypesCsPath(root),
            config.BridgeCodecCsPath(root),
            config.BridgeIntentCodecCsPath(root),
            config.BridgeEventCodecCsPath(root),
            config.BridgePacketCodecCsPath(root),
        ];
    }

    private static void RejectDependency(string root, string path)
    {
        throw new InvalidOperationException($"[runtime].game=gdscript has a C# runtime or bridge artifact: {Path.GetRelativePath(root, path).Replace('\\', '/')}; migrate existing gameplay explicitly before generating a GDScript project");
    }
}
