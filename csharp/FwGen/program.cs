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
