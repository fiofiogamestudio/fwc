return FwGen.Run(args);

static class FwGen
{
    public static int Run(string[] args)
    {
        try
        {
            var options = CliOptions.Parse(args);
            if (options.Command.Count == 0)
            {
                throw new InvalidOperationException("missing command");
            }

            var root = Path.GetFullPath(options.Root);
            var config = FwConfig.Load(root);
            var command = options.Command[0];
            if (command == "layout")
            {
                if (options.Command.Count != 1) throw new InvalidOperationException("use layout without arguments");
                string Relative(string path) => Path.GetRelativePath(root, path).Replace('\\', '/');
                Console.WriteLine(System.Text.Json.JsonSerializer.Serialize(new
                {
                    runtime = config.Runtime.Game,
                    gameProject = config.Runtime.GameUsesCSharp ? Relative(config.CSharpProjectPath(root)) : null,
                    generatorProject = Relative(config.GeneratorProjectPath(root)),
                    scripts = Relative(config.PathValue(root, "script", "gdscript", "scripts")),
                    csharp = config.Runtime.GenerateCSharp ? Relative(config.PathValue(root, "script", "csharp", "csharp")) : null,
                    systemSchema = Relative(config.SystemsSchemaPath(root)),
                    bridgeSchema = config.Runtime.GenerateBridge ? Relative(config.BridgeSchemaDir(root)) : null,
                    configSchema = Relative(config.ConfigSchemaDir(root)),
                    configSource = Relative(config.ConfigDataDir(root)),
                    configPack = Relative(config.ConfigPackDir(root)),
                    genGdscript = Relative(config.GodotGenDir(root)),
                    genCsharp = config.Runtime.GenerateCSharp ? Relative(Path.GetDirectoryName(config.CoreSystemsCsPath(root))!) : null,
                    genFwe = config.HasFweGen() ? Relative(config.FweGenDir(root)) : null,
                    scenes = Relative(config.ScenesDir(root)),
                    prefabs = Relative(config.PrefabsDir(root)),
                    tools = Relative(config.ToolsDir(root)),
                    tests = Relative(config.TestsDir(root)),
                }));
                return 0;
            }
            if (command == "runtime")
            {
                var plan = config.Runtime;
                var commands = plan.GenerateBridge
                    ? new[] { "sync", "system", "bridge", "config", "config_check", "check" }
                    : new[] { "sync", "system", "config", "config_check", "check" };
                if (options.Command.Count == 3 && options.Command[1] == "--field")
                {
                    switch (options.Command[2])
                    {
                        case "game": Console.WriteLine(plan.Game); break;
                        case "generationCommands":
                            foreach (var item in commands) Console.WriteLine(item);
                            break;
                        default: throw new InvalidOperationException("unsupported runtime field");
                    }
                }
                else if (options.Command.Count == 1)
                {
                    Console.WriteLine(System.Text.Json.JsonSerializer.Serialize(new
                    {
                        game = plan.Game,
                        gameUsesCSharp = plan.GameUsesCSharp,
                        generateBridge = plan.GenerateBridge,
                        generateCSharp = plan.GenerateCSharp,
                        generationCommands = commands,
                    }));
                }
                else throw new InvalidOperationException("use runtime [--field game|generationCommands]");
                return 0;
            }
            if (command != "craft") config.Runtime.ValidateProject(root, config);
            using var generationLock = GenerationLock.Acquire(root);

            switch (command)
            {
                case "system":
                    var systemSchema = SystemSchemaParser.Parse(root, config.SystemsSchemaPath(root), config.Runtime);
                    SystemGen.Generate(root, config, systemSchema);
                    break;
                case "bridge":
                    BridgeGen.Generate(root, config);
                    break;
                case "config":
                    ConfigGen.Generate(root, config);
                    break;
                case "config_check":
                    ConfigGen.Check(root, config);
                    break;
                case "config_pack":
                    ConfigGen.Pack(root, config);
                    break;
                case "sync":
                    KitSync.Run(root, config);
                    break;
                case "check":
                    FwCheck.Run(root, config);
                    break;
                case "craft":
                    Craft.Run(root, config, options.Command.Skip(1).ToArray(), options);
                    break;
                default:
                    throw new InvalidOperationException($"unsupported command: {command}");
            }

            return 0;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine(ex.Message);
            return 1;
        }
    }
}
