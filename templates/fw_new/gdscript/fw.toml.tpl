[project]
name = "__PROJECT_NAME__"

[runtime]
game = "gdscript"

[schema]
system = "schema/systems.toml"
config = "schema/config"

[gen]
gdscript = "scripts/_gen"

[data]
config = "data/config"

[pack]
config = "pack/config"

[script]
gdscript = "scripts"

[use]
game = ["app"]
host = []

[dotnet]
fwgen = "__FW_PATH__/csharp/FwGen/FwGen.csproj"
