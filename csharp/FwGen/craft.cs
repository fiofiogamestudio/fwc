using System.Text;
using System.Text.RegularExpressions;

static class Craft
{
    public static void Run(string root, FwConfig config, string[] args, CliOptions options)
    {
        if (args.Length == 0 || args[0] != "fw-new")
        {
            throw new InvalidOperationException("supported craft command: craft fw-new");
        }

        var name = string.IsNullOrWhiteSpace(options.Name) ? config.Value("project", "name", "Game") : options.Name;
        ValidateProjectName(name);
        var frameworkPath = FrameworkPaths.ValidateRelative(options.FrameworkPath);
        var frameworkRoot = FrameworkPaths.ForScaffold(root, frameworkPath);
        var runtime = string.IsNullOrWhiteSpace(options.GameRuntime) ? config.Runtime.Game : options.GameRuntime;
        ValidateRuntimeSelection(root, config, runtime);
        var templateRoot = Path.Combine(frameworkRoot, "templates", "fw_new", "default");
        if (!Directory.Exists(templateRoot))
        {
            throw new DirectoryNotFoundException($"template not found: {templateRoot}");
        }

        CopyTemplate(templateRoot, root, name, frameworkPath, runtime, options.Force);
        var nextConfig = FwConfig.Load(root);
        nextConfig.Runtime.ValidateProject(root, nextConfig);
        var systemSchema = SystemSchemaParser.Parse(root, nextConfig.SystemsSchemaPath(root), nextConfig.Runtime);
        SystemGen.Generate(root, nextConfig, systemSchema);
        if (nextConfig.Runtime.GenerateBridge)
        {
            BridgeGen.Generate(root, nextConfig);
        }
        ConfigGen.Generate(root, nextConfig);
        ConfigGen.Check(root, nextConfig);
        KitSync.Run(root, nextConfig);
        FwCheck.Run(root, nextConfig);
        Console.WriteLine($"created fw project scaffold: {root}");
    }

    private static void ValidateRuntimeSelection(string root, FwConfig config, string runtime)
    {
        if (runtime is not ("csharp" or "gdscript"))
        {
            throw new InvalidOperationException("game runtime must be csharp or gdscript");
        }
        if (File.Exists(Path.Combine(root, "fw.toml")))
        {
            if (runtime != config.Runtime.Game)
            {
                throw new InvalidOperationException("new cannot change an existing project's runtime, including with --force; migrate the game explicitly in a separate project");
            }
            config.Runtime.ValidateProject(root, config);
            return;
        }
        var godotProject = Path.Combine(root, "project.godot");
        if (File.Exists(godotProject))
        {
            var text = File.ReadAllText(godotProject);
            var existingRuntime = Regex.IsMatch(text, @"(?m)^\s*\[dotnet\]\s*$")
                || Regex.IsMatch(text, "(?m)^\\s*config/features\\s*=.*\\\"C#\\\"")
                || Directory.EnumerateFiles(root, "*.csproj", SearchOption.TopDirectoryOnly).Any()
                ? "csharp" : "gdscript";
            if (existingRuntime != runtime)
            {
                throw new InvalidOperationException("new cannot replace an existing Godot project's runtime, including with --force; select its existing runtime or create a separate project");
            }
        }
    }

    private static void CopyTemplate(string templateRoot, string outputRoot, string projectName, string frameworkPath, string runtime, bool force)
    {
        var fullOutputRoot = Path.GetFullPath(outputRoot);
        var outputPrefix = fullOutputRoot + Path.DirectorySeparatorChar;
        var projectNamespace = TextUtil.PascalName(projectName);
        var batch = new GenerationBatch(fullOutputRoot);
        var templates = new SortedDictionary<string, string>(StringComparer.Ordinal);
        foreach (var source in Directory.GetFiles(templateRoot, "*", SearchOption.AllDirectories))
        {
            var relative = Path.GetRelativePath(templateRoot, source).Replace('\\', '/');
            if (relative.StartsWith("extension/", StringComparison.Ordinal)
                || (runtime == "gdscript" && (relative.StartsWith("csharp/", StringComparison.Ordinal)
                    || relative.StartsWith("schema/bridge/", StringComparison.Ordinal)
                    || relative.EndsWith(".csproj.tpl", StringComparison.Ordinal))))
            {
                continue;
            }
            templates[relative] = source;
        }
        if (runtime == "gdscript")
        {
            var overlayRoot = Path.Combine(Path.GetDirectoryName(templateRoot)!, "gdscript");
            if (!Directory.Exists(overlayRoot))
            {
                throw new DirectoryNotFoundException($"template not found: {overlayRoot}");
            }
            foreach (var source in Directory.GetFiles(overlayRoot, "*", SearchOption.AllDirectories))
            {
                templates[Path.GetRelativePath(overlayRoot, source).Replace('\\', '/')] = source;
            }
        }
        foreach (var (relative, source) in templates)
        {

            var targetRelative = relative.EndsWith(".tpl", StringComparison.Ordinal)
                ? relative[..^".tpl".Length]
                : relative;
            targetRelative = targetRelative.Replace("__PROJECT_NAME__", projectName, StringComparison.Ordinal);
            var target = Path.GetFullPath(Path.Combine(fullOutputRoot, targetRelative));
            if (!target.StartsWith(outputPrefix, StringComparison.OrdinalIgnoreCase))
            {
                throw new InvalidOperationException($"template target escapes project root: {targetRelative}");
            }

            if (File.Exists(target) && !force)
            {
                continue;
            }

            var text = File.ReadAllText(source, Encoding.UTF8)
                .Replace("__PROJECT_NAMESPACE__", projectNamespace, StringComparison.Ordinal)
                .Replace("__PROJECT_NAME_PASCAL__", projectNamespace, StringComparison.Ordinal)
                .Replace("__PROJECT_NAME__", projectName, StringComparison.Ordinal)
                .Replace("__FW_PATH__", frameworkPath, StringComparison.Ordinal)
                .Replace("__LIB_NAME__", Slug(projectName), StringComparison.Ordinal);
            batch.StageText(target, text);
        }
        batch.Commit();
    }

    internal static void ValidateProjectName(string value)
    {
        if (!Regex.IsMatch(value, @"^[A-Za-z][A-Za-z0-9_]*$"))
        {
            throw new InvalidOperationException(
                $"project name `{value}` must start with a letter and use only letters, digits and underscores"
            );
        }
    }

    private static string Slug(string value)
    {
        var text = Regex.Replace(value.Trim().ToLowerInvariant(), @"[^a-z0-9_]+", "_");
        return string.IsNullOrWhiteSpace(text) ? "game" : text.Trim('_');
    }
}
