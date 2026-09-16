[project]
name = "__PROJECT_NAME__"

[runtime]
game = "gdscript"

[schema]
system = "src/schema/systems.toml"
config = "src/schema/config"

[gen]
gdscript = "src/scripts/_gen"

[data]
config = "src/config"

[pack]
config = "assets/config"

[script]
gdscript = "src/scripts"

[use]
game = ["app"]
host = []

[dotnet]
fwgen = "__FW_PATH__/csharp/FwGen/FwGen.csproj"

[layout]
scenes = "assets/scenes"
prefabs = "assets/prefabs"
tools = "src/tools"
tests = "src/tests"
