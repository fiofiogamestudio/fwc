static class ConfigGen
{
    public static void Generate(string root, FwConfig config)
    {
        config.Runtime.ValidateProject(root, config);
        var model = ConfigSchema.Resolve(root, config);
        var batch = new GenerationBatch(root);

        if (config.Runtime.GenerateCSharp)
        {
            ConfigCs.Stage(batch, root, config, model);
        }
        ConfigGd.Stage(batch, root, config, model);
        if (config.HasFweGen())
        {
            ConfigFwe.Stage(batch, root, config, model);
        }
        GenerationManifest.StageConfig(batch, root, config);
        batch.Commit();
        Console.WriteLine($"generated config gd script: {config.ConfigGdPath(root)}");
        if (config.Runtime.GenerateCSharp)
        {
            Console.WriteLine($"generated config csharp contract: {config.ConfigContractCsPath(root)}");
            Console.WriteLine($"generated config csharp codec: {config.ConfigCodecCsPath(root)}");
        }
        if (config.HasFweGen())
        {
            Console.WriteLine($"generated config FWE schema: {config.ConfigFwePath(root)}");
        }
    }

    public static void Check(string root, FwConfig config)
    {
        config.Runtime.ValidateProject(root, config);
        ConfigData.Check(root, config);
    }

    public static void Pack(string root, FwConfig config)
    {
        config.Runtime.ValidateProject(root, config);
        ConfigData.Pack(root, config);
    }
}
