# FWC

FWC 是 Godot 代码框架，客户端玩法可选择 GDScript 或 C#，仓库为 `fiofiogamestudio/fwc`。新工程默认安装在 `fw/fwc/`，可由顶层 FW 统一初始化，也可独立安装。

安装位置与代码合同分开：`fw.toml`、`Fw.*` 命名空间与生成协议保持兼容；Godot 投影跟随配置的脚本根，新工程为 `src/scripts/_fw/fw`，旧工程可继续 `scripts/_fw/fw`。FWC 不依赖 FW、FWE、FWA 或 FWS 才能生成和运行游戏。

它提供四类能力：
- Godot 运行时骨架：`AppRoot -> BaseMode -> SystemManager`
- Godot UI / View 子框架：`FUI`、`FForm`、`FWidget`、`FViewRoot`、`FViewStore`、`FRefs`、`FProps`、`FBinding`、`FViewModel`，以及程序姿态采样与人形两段 IK
- 通用运行时服务：资源、本地化、对象池、事件、状态机、日志、2D/3D 音频、显示、调试开关，以及可替换 transport 的 `Fw.Rt.Net`
- C# 工具链：`fw/fwc/tools/new.*`、`gen.*`、`build.*`、`test.*`

框架维护文档在：
- `fw/fwc/docs/rule.md`
- `fw/fwc/docs/spec.md`
- `fw/fwc/docs/use.md`

## 接入前提
- Godot 4.6.2：C# 客户端使用 .NET 版，GDScript 客户端可使用标准版
- .NET SDK 10.0.201（由 `global.json` 固定）
- 已有 Godot 工程，或允许模板创建最小 `project.godot`
- 框架位于工程内；默认 `fw/fwc/`，显式路径也支持嵌套目录和空格
- `fw.toml [runtime].game` 选择 `csharp / gdscript`，缺省保持 C#；.NET SDK 仍用于开发期生成器

目录形态：

```text
<game_root>/
  src/          # csharp、scripts、schema、config、tools、tests
  assets/       # scenes、prefabs、运行素材、配置包
  docs/
  output/       # 已交付报告或整组交付物
  fw/fwc/       # fw 是普通组件容器
  start.bat     # 宿主唯一快捷入口
  project.godot
  fw.toml
  global.json
  Directory.Build.props
  <game>.csproj  # 仅 C# 客户端
  <game>.sln     # C# Godot 导出入口，不能只保留 csproj
```

仓库、Godot 与 FW 使用同一个根。新模板显式配置 `[layout].scenes/prefabs/tools/tests`；省略时保留历史默认目录，旧工程不会自动迁移。`FwGen layout` 只读返回所有生效路径的 JSON；目录角色、分层与运行时检查跟随配置，详见 [布局合同](docs/spec.md#结构)。

## 快速开始

Windows 新建游戏的根 `start.bat` 提供英文 Run / Editor / Check / Build 菜单，调用 `src/tools/start.ps1`；Check 只检查已有产物，Run / Editor 先构建并打包配置。下文的组件自身 [start.bat](start.bat) 则用于浏览 FWC 源码或打开显式指定的已有工程，不是第二个宿主入口。

要打开已有游戏，可把其 `project.godot` 拖到 `start.bat` 上，或传入工程目录：

```powershell
.\fw\fwc\start.bat "D:\Games\My Game\project.godot"
.\fw\fwc\start.bat "D:\Games\My Game" --godot "D:\Godot\Godot_mono.exe"
.\fw\fwc\start.bat --check
```

已有游戏通过 Godot `--editor` 打开；Godot 从 `--godot`、`GODOT_BIN` / `GODOT` / `GODOT4` 或 PATH 查找，C# 游戏请使用 Godot .NET。相对路径基于调用命令时所在目录。`--check` 仅检查源码路径；加上工程参数时还检查 `project.godot` 和 Godot 可执行文件路径，不启动编辑器、不导入资源。`--help` 显示参数；正常双击及启动失败会保留控制台，`--check` 不暂停。

在已有 Git 游戏工程中添加框架：

```powershell
git submodule add https://github.com/fiofiogamestudio/fwc.git fw/fwc
```

初始化最小工程骨架：

```powershell
powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File .\fw\fwc\tools\new.ps1 -ProjectRoot . -Name MyGame
```

或：

```bash
bash ./fw/fwc/tools/new.sh --project-root . --name MyGame
```

纯 GDScript 客户端使用 `new.ps1 -ProjectRoot . -Name MyGame -Runtime gdscript`，Unix 使用 `new.sh --project-root . --name MyGame --runtime gdscript`。它复用 app/system/UI 与配置生成，只启用 `app`、不使用 C# host 或 bridge，提供配置驱动计数和本地存档样例。已有工程的运行时不能通过 `new --force` 切换。

纯 GD 模板包含单线程 Web 导出预设；先运行 Release 构建生成配置包，再用标准 Godot 与相同版本导出模板导出 `Web`。发布前验证实际浏览器交互和存档恢复。详细命令、资源过滤与已支持能力见 [GDScript 与 Web](docs/use.md#gdscript-与-web)。

生成和构建：

```powershell
.\fw\fwc\tools\gen.ps1 system
.\fw\fwc\tools\gen.ps1 bridge
.\fw\fwc\tools\gen.ps1 config
.\fw\fwc\tools\build.ps1
```

GDScript 工程跳过 `bridge` 命令；两种运行时都可以直接执行 `build.ps1` 完成各自的生成和检查。

如果使用 `just`：

```powershell
just build
```

完整验证：

```powershell
.\fw\fwc\tools\test.ps1
```

`new` 会在返回成功前完成生成、配置检查和框架检查。测试会在临时目录创建全新工程，并验证生成、篡改检测、配置打包、Release/Debug 构建、Godot 运行时和主场景启动。

非默认位置使用 `new.ps1 -ProjectRoot . -FrameworkPath "modules/code kit"`，或 `new.sh --project-root . --framework-path "modules/code kit"`。路径必须在工程内，拒绝 `..`、绝对路径和 shell 元字符；安装目录需已包含 FWC。模板、`justfile`、Kit 引用及生成器源码指纹都使用该路径。之后的入口来自 `fw.toml [dotnet].fwgen`，嵌套安装的命令需显式传 `-ProjectRoot` / `--project-root`；生成的 `justfile` 已传入项目根。

宿主通过 submodule commit 锁定实际框架版本；升级时选择明确的 SemVer tag 或 commit，并把更新后的 `fwc` 指针与重新生成的 `_gen` 产物放在同一宿主提交中。

## Hook
框架维护者需要时显式启用：

```powershell
git -C fw/fwc config core.hooksPath hooks
```

hook 只把 FWC 的 `docs/rule.md`、`docs/spec.md`、`docs/use.md` 同步到默认模板的 `docs/fw/`；产生差异时会中止提交等待审阅，不会读取宿主工程或自动暂存。

## 可选 Agent 技能

通用 `fw-code` 技能的唯一维护源在独立 FWS 仓库的 `skills/fw-code/`。FWC 不再维护项目内旧 `fw` 技能副本，默认模板也不安装技能。需要 Agent 工作流时单独安装 FWS；FWC 的规范、生成、构建和运行无需 FWS 或任何 Agent 技能。

已有宿主若保留旧 `.codex/skills/fw/SKILL.md`，先检查其中是否有宿主定制，再显式迁移到 FWS 提供的 `fw-code`；框架升级不会自动删除或覆盖宿主技能。

## 边界
`fw/fwc/` 只承载可复用代码框架能力，不放当前游戏玩法；顶层 FW 是独立的工程编排工具。

FWC、FWE、FWA 和 FWS 是可独立使用的组件。FWC 游戏不要求安装或运行 FWE/FWA/FWS；需要编辑器时，通过可选宿主适配器把生成的配置合同接到 FWE 的 source/model/view。只输出 `_config_schema.json` 不等于已经支持全部 FW CSV/JSON 格式。Kit 也按目标选择；自有网络 transport 可以关闭默认 LiteNetLib adapter，见 [使用说明](docs/use.md)。

属于 `fw/fwc/`：
- Godot 通用运行时
- Godot UI / View 子框架
- C# 通用网络 transport、可靠命令语义和故障模拟
- 框架生成器、工具脚本、模板

不属于 `fw/fwc/`：
- 当前游戏的 `scripts/app`
- 当前游戏的 `scripts/mode`
- 当前游戏的 `schema/*`
- 当前游戏的 `csharp/core`
- 当前游戏的 `csharp/bridge`
