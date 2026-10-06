using static TestKit;

static class GdscriptTests
{
    internal static TestCase[] Cases =>
    [
        new("GDScript scaffold, relocated paths and generated integrity", TestScaffold),
        new("runtime selection rejects unsupported capabilities and implicit migration", TestRuntimeSelection),
        new("runtime query is read-only and reports the generation pipeline", TestRuntimeQuery),
    ];

    private static void TestScaffold()
    {
        foreach (var relative in new[] { "fwc", "modules/code kit" })
        {
            WithTempDir(root =>
            {
                InstallFramework(root, relative);
                var options = CliOptions.Parse(["--name", "GdProbe", "--runtime", "gdscript", "--framework-path", relative]);
                Craft.Run(root, FwConfig.Load(root), ["fw-new"], options);
                var config = FwConfig.Load(root);
                Equal("gdscript", config.Runtime.Game, "explicit game runtime");
                True(!Directory.Exists(Path.Combine(root, "src/csharp")), "no game C# directory");
                True(!File.Exists(Path.Combine(root, "GdProbe.csproj")), "no game C# project");
                True(!File.Exists(Path.Combine(root, "GdProbe.sln")), "no unused C# solution");
                True(!Directory.Exists(Path.Combine(root, "src/schema/bridge")), "no unused bridge schema");
                True(!File.Exists(Path.Combine(config.GodotFwDir(root), "fw/rt/_csharp.gd")), "no C# runtime adapter projection");
                True(File.Exists(Path.Combine(config.GodotFwDir(root), "fw/rt/system/_app_root.gd")), "shared app runtime projected");
                var guideSource = Path.Combine(root, relative, "scripts/fw/rt/guide/_guide_session.gd");
                var guideProjection = Path.Combine(config.GodotFwDir(root), "fw/rt/guide/_guide_session.gd");
                Equal(File.ReadAllText(guideSource), File.ReadAllText(guideProjection), "guide service projects through app without a new Kit");
                Equal(File.ReadAllText(guideSource + ".uid"), File.ReadAllText(guideProjection + ".uid"), "guide projection preserves UID");
                True(File.ReadAllText(Path.Combine(root, "export_presets.cfg")).Contains(relative + "/*", StringComparison.Ordinal), "export excludes installed framework source");
                var manifestPath = config.GenerationManifestPath(root);
                var before = File.ReadAllText(manifestPath);
                True(before.Contains("_guide_session.gd", StringComparison.Ordinal), "guide source and projection participate in generated integrity");
                True(!before.Contains(".cs\"", StringComparison.Ordinal), "manifest requires no game C# artifacts");
                // The recovery path must infer the saved runtime when --runtime is omitted.
                Craft.Run(root, config, ["fw-new"], CliOptions.Parse(["--name", "GdProbe", "--framework-path", relative]));
                Equal(before, File.ReadAllText(manifestPath), "idempotent generation and runtime recovery");
                File.AppendAllText(config.ConfigGdPath(root), "\n# tampered\n");
                Throws<InvalidOperationException>(() => GenerationManifest.Verify(root, config), "generated config tampering is detected");
                ConfigGen.Generate(root, config);
                GenerationManifest.Verify(root, config);
                ConfigGen.Pack(root, config);
                True(Directory.EnumerateFiles(config.ConfigPackDir(root), "*.bin").Any(), "real configuration package exists");
                Throws<InvalidOperationException>(() => BridgeGen.Generate(root, config), "unsupported bridge cannot silently succeed");
                var configBefore = File.ReadAllText(Path.Combine(root, "fw.toml"));
                Throws<InvalidOperationException>(() => Craft.Run(root, config, ["fw-new"],
                    CliOptions.Parse(["--runtime", "csharp", "--force", "--framework-path", relative])), "force cannot change runtime");
                Equal(configBefore, File.ReadAllText(Path.Combine(root, "fw.toml")), "rejected migration preserves config");
                Write(root, "csharp/core/game_core.cs", "// legacy gameplay\n");
                Throws<InvalidOperationException>(() => config.Runtime.ValidateProject(root, config), "C# gameplay artifact cannot be ignored");
            });
        }
    }

    private static void TestRuntimeSelection()
    {
        WithTempDir(root =>
        {
            WriteProjectConfig(root);
            Equal("csharp", FwConfig.Load(root).Runtime.Game, "legacy runtime remains C#");
            foreach (var invalid in new[]
            {
                "[runtime]\ngame = \"unknown\"\n[use]\ngame = []\nhost = []\n",
                "[runtime]\ngame = \"gdscript\"\n[use]\ngame = [\"net\"]\nhost = []\n",
                "[runtime]\ngame = \"gdscript\"\n[use]\ngame = [\"app\"]\nhost = []\n[dotnet]\ngame = \"Game.csproj\"\n",
                "[runtime]\ngame = \"gdscript\"\n[use]\ngame = [\"app\"]\nhost = [\"ai\"]\n",
            })
            {
                Write(root, "fw.toml", invalid);
                Throws<InvalidOperationException>(() => FwConfig.Load(root), "invalid runtime combination rejected");
            }
            Write(root, "fw.toml", "[runtime]\ngame = \"gdscript\"\n[use]\ngame = [\"app\"]\nhost = []\n");
            var config = FwConfig.Load(root);
            var schema = new SystemSchema(new RuntimeSystemSchema("godot"), new RuntimeSystemSchema("core"));
            schema.Core.PhaseOrder.Add("simulation");
            Throws<InvalidOperationException>(() => config.Runtime.ValidateSystems(schema), "C# phases cannot silently disappear");
            Write(root, "project.godot", "config/features=PackedStringArray(\"4.6\", \"C#\")\n");
            Throws<InvalidOperationException>(() => config.Runtime.ValidateProject(root, config), "C# feature conflicts with GDScript runtime");
        });
    }

    private static void TestRuntimeQuery()
    {
        WithTempDir(root =>
        {
            Write(root, "fw.toml", "[runtime]\ngame = \"gdscript\"\n[use]\ngame = [\"app\"]\nhost = []\n");
            var before = Directory.GetFileSystemEntries(root).Order().ToArray();
            var savedOut = Console.Out;
            using var output = new StringWriter();
            try
            {
                Console.SetOut(output);
                Equal(0, FwGen.Run(["--root", root, "runtime"]), "runtime query exit");
            }
            finally { Console.SetOut(savedOut); }
            using var json = System.Text.Json.JsonDocument.Parse(output.ToString());
            Equal("gdscript", json.RootElement.GetProperty("game").GetString(), "runtime query result");
            True(!json.RootElement.GetProperty("generationCommands").EnumerateArray().Any(item => item.GetString() == "bridge"), "bridge absent from GDScript build pipeline");
            True(before.SequenceEqual(Directory.GetFileSystemEntries(root).Order()), "runtime query does not create lock or artifacts");
        });
    }

    internal static void InstallFramework(string root, string relative)
    {
        var framework = FindFramework();
        var installed = Path.Combine(root, relative);
        foreach (var sourceRoot in new[] { "templates", "scripts", "core", "kit", "csharp/FwGen" })
        {
            foreach (var source in Directory.EnumerateFiles(Path.Combine(framework, sourceRoot), "*", SearchOption.AllDirectories))
            {
                var name = Path.GetRelativePath(framework, source).Replace('\\', '/');
                if (name.Split('/').Any(part => part is "bin" or "obj" or ".godot")) continue;
                Write(installed, name, File.ReadAllText(source));
            }
        }
        foreach (var name in new[] { "Directory.Build.props", "csharp/Directory.Build.props" })
            Write(installed, name, File.ReadAllText(Path.Combine(framework, name)));
    }

    private static string FindFramework()
    {
        for (var directory = new DirectoryInfo(AppContext.BaseDirectory); directory != null; directory = directory.Parent)
            if (File.Exists(Path.Combine(directory.FullName, "core/cs/Fw.Core.csproj"))) return directory.FullName;
        throw new DirectoryNotFoundException("cannot find FWC for GDScript fixtures");
    }
}
