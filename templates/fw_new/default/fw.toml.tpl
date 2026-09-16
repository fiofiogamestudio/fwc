[project]
name = "__PROJECT_NAME__"

[runtime]
game = "csharp"

[schema]
system = "src/schema/systems.toml"
bridge = "src/schema/bridge"
config = "src/schema/config"

[gen]
gdscript = "src/scripts/_gen"
csharp = "src/csharp/_gen"

[data]
config = "src/config"

[pack]
config = "assets/config"

[script]
gdscript = "src/scripts"
csharp = "src/csharp"

[use]
game = ["app", "anim", "net", "rec"]
host = ["anim", "net", "rec", "ai"]

[dotnet]
game = "__PROJECT_NAME__.csproj"
fwgen = "__FW_PATH__/csharp/FwGen/FwGen.csproj"

[layout]
scenes = "assets/scenes"
prefabs = "assets/prefabs"
tools = "src/tools"
tests = "src/tests"
