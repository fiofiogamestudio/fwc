# FWC Spec

## 结构
- 本文宿主路径指新模板默认值；运行时读取和检查统一从 `fw.toml` 获取配置，不要求已有工程移动目录。仓库、Godot、FW 使用同一个根；`fw/` 仅是组件容器。
- FWC 是可复用代码框架仓库；新宿主默认安装在 `fw/fwc/`，只保存运行时、生成器、模板、工具和通用文档。顶层 FW 负责可选的组件编排，不成为 FWC 的运行依赖。
- `fw/fwc/core/cs`：C# 目标必带的 `Fw.Core`，GDScript 客户端不引用该程序集；`fw/fwc/kit/<id>`：`app / anim / net / rec / ai / lua`。离线能力分别位于 `fw/fwc/tool/train`、`fw/fwc/tool/e2e`、`fw/fwc/csharp/FwGen` 与 `fw/fwc/templates`；FWE 是外部可选编辑器，不是 FW 内置 Kit。
- `fw/fwc/csharp/.gdignore` 是仓库内维护的 Godot 扫描边界：生成器和验证器是命令行工具，不作为游戏资源导入；不会影响 .NET 工程引用或构建。
- `fw.toml`：宿主客户端运行时、工程路径与开发工具入口，只接受固定 section/key，所有路径必须位于工程根目录内。
- `[layout].scenes / prefabs / tools / tests` 指定场景、表现资源、宿主工具与测试根。省略时分别为 `scenes / prefabs / tools / tests`；新模板显式写入 `assets/scenes / assets/prefabs / src/tools / src/tests`。显式目录必须存在，且不得使用绝对路径、空段或 `.` / `..`；角色、禁止引用和纯 GD 的 C# 依赖扫描使用这些配置，移动目录不降低检查范围。
- 其他路径沿用 `[script] / [schema] / [gen] / [data] / [pack] / [dotnet]`，不增加重复绑定。`FwGen layout` 在加锁和生成前只读输出 JSON，字段为 `gameProject, generatorProject, scripts, csharp, systemSchema, bridgeSchema, configSchema, configSource, configPack, genGdscript, genCsharp, genFwe, scenes, prefabs, tools, tests, runtime`；路径为工程相对路径并使用 `/`，不适用项为 `null`，查询不创建文件。
- 新模板将 `start.bat` 放在根目录，唯一快捷入口转交 `src/tools/start.ps1` 的英文菜单。环境路径可来自不提交的 `.env`；菜单支持 Run、Editor、Check、Build，运行/编辑器入口先执行构建、配置校验和打包。FWE/FWA/FWD 由宿主按实际安装情况扩展，FWC 不假定可选组件存在。
- `[runtime].game`：`csharp` 或 `gdscript`，默认 `csharp`。生成、清单、Kit、检查和构建共用该运行时计划。GDScript 首批只允许 `game = ["app"]`（也可为空）、`host = []`，不支持 C# host 或其他 Kit；禁止把运行时字段当作旧游戏语言转换器。
- `[use].game / host`：必填，按目标选择 Kit；C# 目标自动引用 `Fw.Core`，GDScript 客户端只投影允许的 GD 能力。缺失时配置加载直接失败。
- `[use].game_net_adapter / host_net_adapter`：可选字符串，选择 `net` 的目标默认使用 `"lite"`，设置 `"none"` 时不引用 LiteNetLib adapter，只保留 `Fw.Net` 合同供宿主自行装配 transport。两目标互不影响，未选择 `net` 时不得声明该选项。
- `src/schema/systems.toml`：system 事实源；GDScript 模式只声明 `godot.*`，C# 模式可同时声明 Godot 与 C# core system。
- `src/schema/bridge/*.proto`：C# 模式的 intent、view、event、packet 和公共值类型事实源；GDScript 模式不生成或调用 bridge。
- `src/schema/config/*.proto`：配置结构事实源。
- `src/config/*`：人工维护的配置源数据。
- `assets/config/*`：生成的运行时配置包，不手改。
- `src/scripts/_gen`、`src/csharp/_gen`：生成代码，不手改；`src/scripts/_fw` 是启用 Kit 的 Godot 投影，同样不手改。
- `Directory.Build.props`：开发期 .NET 项目及启用的 C# 宿主/DS 的 target framework 事实源；当前以 Godot 4.6 使用的 `net8.0` 为兼容基线，并允许工具在仅安装较新运行时时按 `Major` 向前运行。
- `global.json`：固定开发工具使用的 .NET SDK；C# 客户端另使用其中的 `Godot.NET.Sdk` 固定值，游戏项目中 Godot 写回的 SDK/target 必须与配置一致。GD 模板可保留该工具文件，但游戏不引用 `Godot.NET.Sdk`。
- `<project>.sln`：C# Godot 导出查找的同名解决方案，引用游戏 `.csproj`，声明 Debug、Release、ExportDebug、ExportRelease；新模板生成稳定的 project GUID，再次 `new` 保留现有文件或恢复缺失文件。纯 GDScript 不生成 `.sln`。该文件是导出前置条件，不以普通程序集编译成功替代。
- `assets/scenes/app`、`assets/scenes/env`：应用入口和 mode 环境场景。
- `assets/prefabs/actor`、`assets/prefabs/form`、`assets/prefabs/widget`、`assets/prefabs/fx`：按表现对象角色组织的资源。
- `Fw.Rt.Net`：通用 transport 与可靠输入语义；当前内置 LiteNetLib adapter，宿主只依赖 `INetTransport`。
- `Fw.Rt.Animation`：与玩法无关的固定 tick 程序动作采样器；C# Core 与 Godot 表现可对同一组姿态键执行相同缓动、Y-X-Z 四元数插值和有界自适应子采样。

## Compatibility
- 新工程安装路径默认 `fw/fwc/`；`craft fw-new --framework-path <相对路径>` 可显式选择工程内的其他位置，包括嵌套目录和空格。入口写入 `fw.toml [dotnet].fwgen`；模板、Kit 定位和生成器指纹从实际入口解析，不另存一份组件路由。
- 组件安装路径各段只允许 ASCII 字母、数字、空格、`_`、`-`、`.`；拒绝空段、`.`/`..`、尾空格/点、绝对路径及逃出项目的符号链接。`fw.toml`、`Fw.*` 和生成协议保持兼容；Godot 投影跟随 `[script].gdscript`，新工程是 `src/scripts/_fw/fw`，旧工程可以继续 `scripts/_fw/fw`。再次 `new` 未指定组件位置时沿用已有 `[dotnet].fwgen`，不自动迁移组件或源目录。
- Godot：`4.6.2`；C# 客户端使用 .NET 版本，GDScript 客户端可使用标准版。Godot Web Release 需安装对应版本的导出模板。
- 构建 SDK：`.NET SDK 10.0.201`；只负责还原和编译，不改变游戏程序集的 API 基线。
- Target framework：`net8.0`；启用的 C# 游戏、DS、Core 与 Kit 保持一致，命令行工具在缺少 8 运行时时允许 `Major` 向前运行。GDScript 客户端没有 .NET target。
- 自动验证平台：Windows 与 Linux；macOS 在成为发布目标前再加入 CI。
- Git tag 提供人类可读的 SemVer 版本，宿主 submodule commit 提供实际的精确版本锁定；二者职责不同。
- 公共边界覆盖 Godot runtime、Core/Kit、配置入口、生成命令、schema 子集和生成合同。内部生成器类型与实现文件不属于宿主 API。
- C# 游戏工程引用 `src/csharp/_gen/_fw_game.props`；DS/host 工程引用 `_fw_host.props`。GDScript 客户端不生成 C# 工程和 props。框架不生成全模块聚合引用，也不保留旧程序集限定类型或旧 Godot 路径。
- `_fwgen_manifest.json` 负责发现生成器、输入或产物漂移，但不代替版本号；宿主升级必须同时审阅 submodule 指针与生成差异。

## Runtime
- Godot 运行链是 `AppRoot -> BaseMode -> SystemManager`。
- `AppRoot` 创建 mode host、app system scope、`FUI`、`FPool`、`FAsset`、`FLocalization`、`FEventBus`、`FLog`、`FAudio`、`FDisplay`、`FDebug`、`FGM` 和 `FGMLogic`，并负责 mode 切换。
- `BaseMode` 负责场景、Godot system 和 presentation 装配。
- `SystemManager` 按 phase 缓存后的顺序执行 `init / tick / shutdown`，shutdown 使用反向顺序。
- C# `SystemRuntime` 使用同样的生命周期和 phase 语义，由 `GameCore` 持有。
- C# `SystemRuntime` 为每个 system 保留有界的 tick 耗时与当前线程分配采样；`GetTimingSnapshots` 只读导出诊断，不改变 phase、依赖、故障或确定性语义。
- `AppRoot` 持有全局 system scope；`BaseMode` 持有以全局 scope 为 parent 的局部 scope。两端 runtime 都按 phase 和显式 dependency 做稳定拓扑排序。
- 两端 runtime 都显式区分 created、initializing、running、faulted、stopping、stopped；失败初始化会把失败项本身也纳入逆序回滚。
- lifecycle 按单线程串行调用；Tick 内可关闭当前 runtime，后续 system 不再推进，清理异常也不会把已完成的 stopped 改回 faulted。递归 Tick 在再次派发前拒绝；Init 内关闭会取消本次初始化，不允许恢复 running。这里不提供跨线程调度或任意嵌套生命周期修改协议。
- `AppRoot` 的 mode 切换先清理旧 mode/UI/pool；新 mode enter 失败时再次清理半成品，离开 SceneTree 时执行最终 shutdown。

### 锚点提示

- `FTipSession` 管理一个提示层的当前来源、待显示请求及首次展示的延时。同源更新延续当前计时，过期来源的移动和离开事件不能操作后来呈现的提示。
- `FAnchoredTipGroups` 从两个滚动容器的实际内容测量窗口，调用 `FAnchoredBoxLayout` 计算放置位置。左右最小可读空间足够时保持各自一侧，空间不足时再换侧、共用一侧或移到上下方。锚点与可选避让矩形留给原界面，过长内容保留在对应窗口中滚动。
- `FMeasuredBoxFlow` 负责可见子项的测量、换行、列数及阅读方向。宿主提供条目顺序、词典、对象预览场景和输入入口。旧有 `FTooltip.show_at` 可继续用于简单的指定位置提示。

## Archive
- `Fw.Rt.Archives.FrameArchive` 是与玩法无关的追加式帧归档格式；宿主自行定义 content 和 frame payload，框架不认识录像、玩家或观战语义。
- `FrameArchive.Create` 先写入 `<目标>.part`，只接受严格递增的非负 tick；每帧带 checkpoint 标记并独立使用 `WireFrame` 压缩、长度限制和 SHA-256 损坏校验。
- `Complete` 在完整 flush 后原子改名为最终文件；进程中断会保留 `.part`，`Recover` 只截断损坏或未写完的尾记录，不伪造已丢失帧。
- `FrameArchiveReader` 启动时校验并索引全部记录，提供二分 tick 定位、最近 checkpoint 定位、单帧与区间读取；宿主从 checkpoint 重建状态后再应用增量帧。
- content、单帧、编码结果和 flush 间隔都由 `FrameArchiveOptions` 显式设限；调用方必须按自己的数据规模设置有限预算。

## Rec Execution
- `Fw.Rt.Rec` 在 `rec` Kit 提供引擎无关、字段可序列化的 `RecScenario / RecStep / RecTimeline / RecCheckpoint`。初态、目标、参数和快照由宿主定义，框架不保存游戏专有语义。接入细节见框架源 `kit/rec/README.md`。
- `RecScenarioRunner` 冻结剧本并预检格式、能力和宿主动作，取得唯一输入租约后准备初态，再逐消费边界 begin/poll。内建 duration/condition 等待、condition/state 断言和 marker；其他动作经宿主正常输入路径执行，不以玩法命令兜底。暂停冻结执行预算并保留租约，宿主须同步暂停真实模拟、表现与音频时钟。
- runner 使用外部会话时间和墙钟，初始化、步骤和全程均有预算；零会话时间的墙钟停滞会超时。成功、失败、取消均清理手势并释放输入；清理失败不跳过释放。诊断轨有界，耗尽显式失败。
- `RecTimelineRecorder` 按消费 phase 保存输入、命令观测、时间步与可选状态 hash，始终使用独立 archive sequence，暂停 UI 不伪造 simulation tick。`RecTimelinePlayer` 逐阶段注入，由宿主推进并观测、验证；Input 与 Command driver 互斥，后者不承诺交互保真，拒绝/取消交互记录须使用 Input driver。未完成记录不能直接作为正常完整片段播放。
- `RecSeekPlan / IRecSnapshotHost` 提供检查点选择、恢复边界与校验合同，不自动恢复引擎场景。表现恢复由宿主明确声明并验证，普通存档不等于完整表现检查点。
- `rec_scenario.cs / rec_timeline.cs` 源兼容 `netstandard2.1`，主程序集仍为 `net8.0`。`kit/rec/adapters/unity` 不进入纯 C# 主程序集；宿主负责版本/hash 投影和引擎验证。纯 GD Kit 能力保持现有限制。

## System
- `fwgen system` 只解析一次 `src/schema/systems.toml`，形成共享 `SystemSchema`，生成 Godot 注册入口；只有启用 C# 生成的运行时计划才另生成 C# 注册入口。
- Godot system 使用独立 context；生成器创建 system/context，并把 `refs` 绑定到目标 system context。
- C# core system 当前共享聚合 `CoreContext`，结构仍是 `Refs / Config / State`。
- 两端统一的是生命周期、phase 和 context 三分法，不要求 context 实例粒度完全相同。
- 当聚合 `CoreContext` 变大时，可拆成 typed context slice；system 只接收需要的 Config/State/Refs。
- schema 会校验重复 system、重复 phase、未知 phase、缺失脚本/context/type、无效 refs，以及映射到同一 C#/GDScript 标识符的 system/phase 名。

## Core
- 本节描述 C# 模式：C# core 是玩法权威；Godot 只消费 view、event 和配置。
- `GameCore` 是 bridge 调用的唯一 core facade。
- `core/system` 保存有 phase 的权威运行阶段。
- `core/state` 保存可变权威状态。
- `core/rules` 保存无状态领域计算。
- `core/config` 负责只读配置装配。
- `core/const` 只保存少量编译期常量。
- bridge 不保存玩法真值，不把 Godot scene 或 UI 类型传入 core。

## GDScript Client
- `new --runtime gdscript` 合并共享默认模板与 `templates/fw_new/gdscript` 覆盖文件，过滤 C# 游戏源码、工程及 bridge schema，不复制一套框架。
- GD 玩法 system 通过 `GameSystemContext.take_intents()` 消费 UI 请求，依据生成的 `_config.gd` 读取 `increment_amount`，维护计数并输出 view/event；UI 使用原有 form/logic。
- 样例把计数保存到 `user://counter.cfg`，校验版本、类型、范围和大小，临时文件写入成功后替换，持久化失败时不提交该次计数变化。存档属于宿主示例，不是通用云存档服务。
- 标准 Godot 可启动客户端；`global.json`、`Directory.Build.props` 与 `[dotnet].fwgen` 保留为开发期生成器依赖，不引入游戏 C# 程序集。
- 模板使用 Compatibility 渲染与单线程 Web preset，包含 `assets/config/*.bin`，排除框架源码、开发工具、源数据和文档。改变资源布局时同步审查导出过滤。
- 浏览器运行、刷新持久化及配置包读取需要实际导出验证；Web preset 不表示微信、抖音等小游戏平台已适配。

## AI
- `Fw.Rt.AI` 是纯 C# 通用算法库，不是第二套 system runtime；宿主 system 负责生命周期、读取 context 和把结果转换成自己的 intent。
- `Core` 提供固定工作量 `DecisionBudget`、确定性 `DecisionScope` 和有界 `DecisionTrace`；真实耗时只能监控，不得决定权威算法的停止位置。
- `Environment` 用 `IGameEnvironment<TState,TObservation,TAction>` 描述 reset、clone、状态 key、当前行动者、玩家观察、合法动作、机会结果、终局收益和 step；搜索只操作 clone，不直接修改宿主权威状态。
- 同时行动游戏使用 `IParallelGameEnvironment<TState,TObservation,TAction>`；每个决策点必须返回全部 active actor 的独立观察与合法动作，并一次提交每个 actor 恰好一个动作。`ParallelEnvironmentGuard` 统一检查 actor 和动作集合。
- 环境元数据显式声明确定/随机、完全/不完全信息、顺序/同时行动和收益类型；`GameActors` 保留 chance、terminal 与 simultaneous 特殊行动者，终局和资源上限截断不得混为一类。
- `Model` 的 `IPolicyValueModel` 只接收玩家观察和当前合法动作，返回可变动作集合上的先验与逐玩家价值；高容量模型运行时由宿主注入。框架另提供由宿主特征编码器驱动、可导出 checkpoint 的 `LinearPolicyValueModel`，作为无外部 ML 依赖的可训练基线和接入探针。
- 固定离散动作空间可使用 `DenseActorCriticModel`：单隐层 actor-critic 同时输出动作概率与有界价值，推理始终应用合法动作 mask；`DenseActorCriticCheckpoint` 固定版本、schema id、维度和有限权重，不保存宿主玩法语义。
- `Search` 提供可暂停的确定性 `BeamSearch` 和 PUCT。Beam 只接受单人或合作型确定性规划；PUCT 支持完全信息的顺序玩家与显式 chance 节点，按稳定动作顺序打破平局。不完全信息必须先由宿主做确定化或实现信息集算法，框架不会把完全信息搜索伪装成公平策略。
- 搜索预算分别按展开节点数和模拟次数计量；终局 `Payoffs` 是完整局面价值，`Transition.Rewards` 留给训练轨迹，搜索不会把两者重复累计。
- `tool/train` 提供策略目标、策略价值样本、完整/截断轨迹、确定性定容 replay buffer、训练器、批量评测和 league；它依赖 `Fw.AI`，但不会被 `[use].game/host` 带入运行时。
- `DensePpoTrainer` 支持带动作 mask 的行为克隆和 PPO clipped surrogate、价值回归、熵正则、梯度裁剪与 Adam；近似 KL 使用非负形式 `ratio - 1 - log(ratio)`，宿主可配置目标 KL 在完整 epoch 后提前停止，`0` 表示关闭。宿主负责生成 advantage/value target、冻结 rollout 旧概率并执行晋级门槛。`ZeroSumLeague` 保存双向零和对局收益，用确定性元策略采样历史对手。
- `Utility` 按稳定注册顺序评分，支持权重、确定性噪声与切换阈值；分数相同保持先注册项。
- `Behavior` 使用 `Success / Failure / Running / Suspended`，只读树定义与 `BehaviorSession` 分离，同一棵树可供多个会话使用；响应式节点抢占分支时会递归清理旧分支游标。
- `DecisionGraph.Parse` 读取并冻结运行时节点/连线 IR；`DecisionGraph.Compose` 合并多个 IR 片段，并只在同类型、同名且参数完全一致时合并根节点。`Blackboard` 提供 typed fact 读取，`DecisionExpression` 执行有预算的数字、布尔和确定性随机表达式；表达式递归路径由本次 `DecisionScope` 复用并在每个入口退出时清空，不产生逐表达式临时集合。
- `DecisionAssets.Parse` 装载可复用条件与严格行为树；常规接入用 `Utility / State / Plan` 直接得到运行程序，只有检查或组合 IR 时才用 `BuildUtility / BuildState / BuildPlan`。策划数据不需要直接书写 IR 节点和端口。
- 行为树资产使用单根、单父级结构；状态机资产使用根级 `initial`、`states` 和每个状态的 `transitions`，转换目标必须存在，触发时机只允许 `tick / success / failure`。
- `UtilityProgram` 把 `UtilityRoot / UtilityGoal` 与 Behavior Tree 编译为唯一目标选择程序；目标条件先于评分执行，不可用目标不会参与选择，当前目标条件失效时即使 `reselect: false` 也会退出并重新选择。`Tick(..., reselect: false)` 只在当前目标仍可用时保持目标并继续行为，适合宿主的原子动作承诺。`TickGoal` 只供训练、仿真和确定性测试执行调用方已验证的目标；`IsAvailable` 可在不执行行为树时复用目标条件。`StateProgram` 把层级 `StateTreeRoot / State / Transition` 与 Behavior Tree 编译为状态程序。状态在首次执行后计为一个 tick，后置转换的新状态保持 tick 0 到下一次执行。
- `DecisionSession` 保存当前目标、Behavior Tree 游标和 StateTree 状态；定义可共享，会话必须按权威对象隔离。预算不足时返回 `Suspended`，不会使用部分评分结果。
- `ITaskHost` 是图与宿主的唯一动作边界。图决定流程，宿主实现最小能力并验证参数；框架不认识游戏实体、伤害、动画或网络。
- `Plan` 提供基于 typed fact/action/goal 的增量 GOAP；`PlanSearch` 在预算耗尽后保留搜索状态，下一 tick 继续。
- `PlanGraph` 把 `GoapRoot / GoapGoal / GoapAction` 编译为同一套增量 GOAP 搜索，不强制 Utility、StateTree 或 GOAP 同时使用。
- `Nav` 提供增量 A*、LRU `PathCache`、反向邻接流场和基于 `System.Numerics.Vector2` 的 Steering，不依赖 Godot 类型。
- `Policy` 只定义本地、远程和回退策略合同；HTTP、API key、prompt、模型供应商、输入过滤与游戏语义留在宿主工程。
- AI 模块不读取宿主 context、不直接修改世界、不生成具体游戏命令，也不要求游戏同时使用全部算法；状态/动作编码、奖励、胜负、课程和训练参数始终属于宿主游戏。

## Optional Script
- `lua` Kit 提供 `Fw.Rt.Script` 独立可选能力；可用于确实适合文本脚本的玩法扩展，但可视决策图无需加载 Lua，未选 Kit 的目标不引用 MoonSharp。
- `Fw.Rt.Script.ScriptRuntime` 使用纯 C# Lua 解释器，并只启用基础表、字符串、数学和错误处理模块。
- `os / io / package / require / load / loadfile / dofile / debug / collectgarbage` 与 Lua 随机函数不可用；宿主不会注册 CLR userdata。
- `ScriptRuntime.Load(id, source)` 要求模块返回函数表；`RequireFunction` 用于启动阶段验证公开入口。
- `ScriptRuntime.Call` 为本次调用创建独立 API，只暴露 `api.query(name, ...)` 与 `api.command(name, ...)`。
- `ScriptHost` 保存宿主白名单 query；一次调用的输入、query 返回、command 参数和脚本结果共享 JSON-like 总预算，拒绝 CLR/DynValue、非有限数字、过深结构、过多集合项与过长字符串。
- `ScriptCallResult` 同时返回纯数据结果、事务化 command 列表和指令计数；command 数量也受限，宿主先校验完整结果，再修改权威状态。
- `ScriptGraph.Parse` 限制 JSON 源码与标识符长度，校验根、节点/边唯一性和边端点完整性，并把图、节点值和数组冻结为只读集合；具体节点类型与字段仍由宿主定义和验证。
- 启动校验可把 JSON-like 配置编译成脚本模块内的只读索引；运行期调用只传动态事实，可变权威状态仍必须显式进入调用输入和返回值。
- 同一个已加载模块的调用串行执行；不同 `ScriptRuntime` 实例互不共享全局表。

## Present
- `FUI` 使用 `open / close` 管理 form 与 UI layer。
- `FUI.open` 拒绝空 id，先实例化并 setup 新 form，成功后才关闭同 id/同层旧 form；screen stack 只在提交后隐藏前一项。
- `FForms.setup` 与 `FFormLogic.attach_ui/detach_ui` 具有幂等清理语义；form 被外部 `free/queue_free` 时，查询或关闭会剔除失效项并恢复上一层 screen。
- `FPool` 使用 `register_prefab / warmup / spawn / recycle / flush` 管理 actor 和 fx，并跟踪容量、generation、active/free 与重复回收。
- `spawn(key, parent, owner, props)` 把生命周期 owner 和 props 显式传给对象；Pool 同时追踪 active/free 对象。
- `FAsset` 保留 `load / unload` 固定缓存，并提供引用句柄、异步加载、路径归一化和自定义 provider；同路径并发异步请求只执行一次 provider load，加载失败不缓存空值。
- `FAsset` 为每个缓存项保存实际加载 provider，保证 provider 从注册表移除后仍能成对 release；默认不允许在活动 handle 或加载请求存在时替换/注销 provider，`force` 只用于明确接受句柄失效的整体 teardown。
- `FLocalization` 按“请求语言优先、provider 优先级次之”的确定顺序解析消息和资源；高优先级 provider 缺少当前语言时，先使用低优先级 provider 的当前语言，再进入配置回退链。
- `FLocalizationCatalog` 使用稳定的点分消息 ID、显式 locale 字典、alias 和可选资源值；目录校验拒绝 alias 悬空/循环、空翻译和语言间参数漂移。
- 文本格式支持命名参数、`plural/select/selectordinal`、显式数值分支和转义花括号；缺失消息与格式错误进入可查询诊断并只在首次出现时发 signal。
- `bind_property/bind_asset_property` 在绑定时立即赋值，并在 locale 改变或 provider 变化时刷新；目标释放后自动剔除弱引用绑定。
- C# core 只产生 `LocalizedMessage/LocalizedAsset` 语义引用，不选择语言、不读取目录；宿主 bridge 负责把 ID、参数和 fallback 传给表现层。
- `FEventBus` 提供去重订阅、优先级、once 和安全快照派发；C# 同一 key 只允许一种 payload 类型，并在调用任何 listener 前完成类型预检。
- `FStateMachine` 提供 guard、payload 与受限链式 transition；C# 自定义状态比较器同时作用于 state 和 transition，生命周期/事件回调抛错后清空当前状态并允许重新启动，`Clear` 即使 exit 失败也会移除注册。
- `FGuideSession` 是 `app` 内的 GDScript 通用引导会话（`scripts/fw/rt/guide/_guide_session.gd`），由宿主按需创建；不增加 Kit，不内置玩法、UI 遮罩、目标几何或存档路径。既有 app 源扫描将服务及 UID 纳入投影与生成完整性记录。
- `FLog` 提供 level、category threshold、结构化数据和固定容量历史；C# `LogBuffer / ILogSink` 的配置、写入与读取可并发使用，入队时固定结构化字典的浅快照，并拒绝直接或间接的 buffer 转发环。
- C# `DeterministicRandomStream` 提供可恢复的 seed/step 和无模偏的 32/64 位整数采样；step 耗尽会明确失败，不允许溢出后重复序列。
- `FAudio` 同时提供 BGM/SFX 注册、淡入淡出、intro-loop、voice 限制、bus 控制，以及 `create_player_3d / play_3d`；它不保存玩法声音或感知真值。
- `FDisplay` 管理 pending/applied 窗口尺寸、原生独占全屏、vsync 和可选持久化；全屏始终使用当前屏幕原生尺寸，`size` 保留退出全屏后恢复的窗口尺寸，不伪装成显示器视频模式；`FDebug` 只管理调试能力是否启用。
- `actor / form / widget / fx` 对外统一使用 `setup / clear`，内部扩展点为 `on_setup / on_clear`。
- `actor / form / widget` 使用 `apply(vm, dt)`；`fx` 使用 `play(payload)`，完成后发出 `finished`。
- `view` 使用 `setup(root) / render(root, vm, dt) / clear(root)`，只做渲染适配，不管理对象生命周期。
- `FViewStore` 只为 `FViewRoot/FWidget` 保存 refs、props、binding、节点缓存和当前 VM；它不是 feature view。
- `ProceduralActionSampler / FProceduralPose` 是一对跨 Core/Godot 的纯采样器：宿主提供按整数 tick 排序的语义轨道，两端执行相同缓动、位置/缩放插值、Y-X-Z Quaternion slerp，并按旋转角与位移上限计算有界子采样。框架不定义游戏动作或命中语义，但宿主可以让权威规则与表现共同消费这一个轨道，禁止复制第二套曲线。
- `FMotionMatcher` 是与模型和 AnimationPlayer 解耦的特征匹配器。宿主提交带 `gait / velocity / trajectory / pose / pose_velocity / phase / contacts` 的候选数据库和同结构查询，框架按配置权重、切换代价、最短保持时间与最小收益选择候选，并返回 phase 对齐时间、过渡时长和分项误差。它不采样模型、不推进动画、不读取输入，也不产生 root motion；候选采样、查询频率、缓存和动画播放均由宿主持有。
- `FProceduralRigAdapter` 是模型无关的语义姿态合同。宿主只向它提交 `pose_family`、语义目标、socket 查询和目标拟合请求，不得让动作 view 直接依赖模型骨骼名、Skin 或 AnimationPlayer。`FSegmentedHumanoidRigAdapter` 是无 Skin 的刚性分段实现，适合调试、原型或特定美术风格；`FProceduralHumanoidRigAdapter` 驱动完整 skinned humanoid。两种实现必须暴露相同 readiness、socket、fit 和 metrics 语义，使宿主可替换外观而不重写动作。
- `FProceduralHumanoidModifier` 是完整 skinned humanoid 适配器使用的低层解算器。它通过宿主提供的语义骨骼 profile 解算可选双臂/双腿两段 IK，以及可选 `hips -> spine -> chest` 躯干链的独立附加姿态、定长可达倾斜和受限肩部摆动，并可在宿主给定的平移轴上预拟合多个手部目标。`torso_reach_offset` 必须通过固定长度的髋-脊柱-胸段映射为倾斜，`*_shoulder_swing_degrees` 必须受框架硬上限约束；不得平移胸骨或拉长肩臂来伪造可达。躯干和目标四肢的姿态都必须相对当前基础动画叠加、不得逐帧累积；清空或重新配置时只恢复仍等于 Modifier 上次输出的局部位置/旋转通道，并保留 AnimationPlayer 或其他 Modifier 已独立更新的通道。IK 必须夹取不可达目标并通过 `metrics.torso_reach / shoulder_offsets / endpoint_errors / reach_clamps` 报告真实结果；刚体道具先由共享轨道定位，身体、手和脚只能追随，IK 不得反向移动权威道具。
- `FBodyOrientation` 是不读取输入或场景树的纯表现解析器。它把移动朝向、权威瞄准、动作状态和宿主策略解析为下身朝向、动作坐标系朝向、目标上身扭转与平滑后的可见扭转。移动时下身始终由移动朝向所有，`committed` 权重只可在站立时带动下身；站立且超过软限制时才允许归中。动作坐标系必须立即跟随权威瞄准，不得被归中速度、可见扭转平滑或扭转上限修改。
- `FSkeletonAppearanceModifier` 是与具体模型无关的非权威骨骼比例层。宿主用语义骨骼 profile 映射 Rig，并为每根骨骼声明正数最小/最大缩放；Modifier 会在应用前夹取请求、忽略未映射或非法调整、保留原始姿态基准，并在清空或重新配置时恢复该基准。它只处理骨骼局部缩放，不负责换装资源、材质、碰撞体或属性。
- logic 读取 context 中的 VM/event，通过 context 数据入口或 intent 提交操作，不持有 system 本体。

## Guide

### FGuideOverlay

- `FGuideOverlay`（`scripts/fw/vu/ui/comp/guide/_guide_overlay.gd`）是独立的 `Control` 表现组件，随 `app` 投影。宿主装配大小、层次及本地目标矩形；组件不识别游戏目标、不推进步骤。独立 ShaderMaterial 绘制软边暗色圆角孔，真实输入区域始终按传入 Rect2 判断，羽化不扩展合法输入。
- `present(options) -> bool` 接受 `mode=spotlight/full/hidden`、`input_mode=target/hover/blocked`、`target_ready`、`target_rects`、`clear_rects`、`passthrough_rects`，以及 `shade_color/feather/corner_radius`。target/clear 矩形总数最多 16；错误模式或超限保持全屏阻断并返回 false。目标未就绪或没有有效矩形时不挖目标孔、不放行目标输入，退出透传区仍可用。`full` 总是阻断目标；`hidden` 只隐藏视觉，保留当前输入门禁。
- `clear_rects` 清除提示区视觉，但空白仍拦截输入；`passthrough_rects` 仅放行宿主明确的退出/推进按钮，不改变视觉。宿主可将提示绘在遮罩上层而不传 clear 区。hover 只放行目标鼠标悬停，点击、滚轮和触摸仍被阻断。组件在 `_input` 拦截指针激活，GUI 使用精确 `_has_point` 和 STOP；键盘及轮询动作由宿主权威入口另行门禁。
- 合法目标或透传区的按下建立逐鼠标按钮/触摸 index 的手势捕获；跨 `present` 切步保留该手势的移动和松开，松开即释放，洞外起手不能因目标变化获得权限。宿主仍必须验证最终动作，捕获不授权新目标。`close()` 同步隐藏并清除全部门禁、目标和捕获；重复关闭安全。`blocks_event` 与 `blocks_pointer_at` 是查询，前者将 viewport 指针位置转换到组件本地坐标。
### FGuideSession

- `configure(definition) -> bool` 严格验证并冻结深拷贝；根只接受 `id / version / steps`。`version` 是 `1..9007199254740991` 的整数，JSON 解析得到的等值 float 会归一为 int；步骤非空且 `id` 唯一。
- 每步必须包含 `id / target / prompt / allow / complete`，可选非空 `title` 和 bool `pause_simulation`（默认 false）。`target` 是非空语义 ID，不接受 Godot Object；空或缺失目标使配置失败。宿主负责把 ID 解析为真实交互区域，解析失败时只保留取消入口，不能把全屏当作目标。
- `allow` 是 `{action, payload?: Dictionary}` 数组，可为空用于等待步骤；`complete` 是非空事实字典。payload 和 complete 按顶层字段子集匹配，字段内部的字典与数组完整比较；数组顺序有效，有限 int/float 按数值比较，bool 与 number 不等价。
- 定义、输入、事实和保存进度接受 JSON-compatible 数据：null、bool、整数、有限浮点数、String、Array 及字符串键 Dictionary。为兼容 Godot 字典点号赋值，各入口在有界校验后将 StringName 字典键递归规范为 String，不改变调用者数据；StringName 值仍被拒绝，不做任意值的隐式字符串转换。拒绝 Object、Callable、引擎向量、循环、超过 32 层或 10000 个值的结构，以及规范化后重名的键。字典键和标识符不能空白或带首尾空白；未知定义字段直接失败，查询与快照只返回 String 键。
- `start(saved = {}) -> bool` 启动或恢复；`current() -> Dictionary` 返回当前步骤的独立深拷贝；`allows(action, payload = {}) -> bool` 只查询，不推进。active 时未知输入被拒绝，保留动作 `guide_cancel` 始终放行；idle/completed/skipped 不拦输入。未配置的 start 或失败的 configure 进入 invalid，只允许取消且暴露 `error`。
- 只有 `observe(authoritative_facts) -> bool` 匹配当前 complete 时推进，每次调用最多一步；宿主从权威状态构造事实，不把点击意图或动画完成当作玩法结果。`skip()` 只将 active 变为 skipped。宿主落实 `pause_simulation`，框架不暂停 SceneTree 或表现时钟。
- `snapshot()` 返回纯数据 `{guide_id, version, status, step_id}`。恢复必须匹配 guide ID、版本和有效步骤 ID；不匹配、非法状态或多余字段安全回到第一步，不信任旧版本 completed/skipped。匹配版本的完成/跳过记录可以恢复；宿主改变定义语义时必须提升版本，并负责存储、清除和重玩策略。`status/error` 是只读查询；会话按单线程同步调用，无信号回调或隐式推进。

## GM
- `app` Kit 提供通用 GM 服务 `FGM`（`scripts/fw/rt/gm/_gm.gd`）和面板 `FGMLogic`；`FDebug` 负责能力开关，服务拥有命令、收藏和执行历史，logic 只管理面板会话。C# 与 GDScript 客户端共用这套 Godot 服务，不增加独立 Kit 或 Lua 依赖。内置界面、校验和执行提示使用中文；宿主负责命令显示文案，机器 ID、字段和错误码保持稳定。
- `AppRoot.gm_service()` / `gm_panel()` 分别提供服务和面板，`BaseMode.gm_service()` 转发服务。宿主显式启用 `FDebug` 后，默认 F1 切换面板；`FGMLogic.set_open_key(key)` 可指定其他非空、非 Escape 快捷键，`is_open_shortcut(event)` 用于统一识别。Escape 优先关闭当前下拉或文本菜单，否则关闭 GM。面板开关不停止 system tick；展开和收起时都阻断游戏输入，收起后遮罩透明但仍拦截事件；轮询输入的宿主须检查 root/mode 的 `blocks_gameplay_input()`。
- `FGMLogic.set_minimized(value: bool)` 收起或展开已打开的面板，`is_minimized()` 仅在打开且收起时为 `true`。两种状态的标题栏均可拖动，收起／展开保持窗口中心，并按视口边界恢复可操作位置。收起保留当前命令、参数草稿和待确认操作；关闭则清理这些会话状态，下次默认居中展开“最近使用”。窗口尺寸和边界适配是框架策略，不规定与其他引擎逐像素相同。
- 面板提供 `section / category` 两层目录、收藏、最近使用和注册诊断。搜索独立于当前目录，在全部已注册命令的 ID、标题、说明及两层目录中进行不区分大小写的多词 AND 匹配。同一次打开期间按命令缓存参数草稿，切换命令后可恢复；关闭或 `clear/setup` 清理草稿。选择其他命令、修改参数和注册表变化会撤销待确认操作，普通收藏／历史／诊断刷新不会撤销。
- 展开面板提供“执行”及“执行并关闭”；收起后的快捷栏执行当前命令，最近使用页则执行所选历史。`caution / destructive` 首次执行会展开并显示宿主的 `confirmation` 文案；用户确认后重新校验再执行。待确认状态下收起后再次点击同一命令及参数的快捷执行，视为第二次确认；改变命令、参数或注册表后必须重新确认。历史重新执行同样不能绕过风险门禁。
- `FGM.setup(debug, log = null, history_limit = 100)` 绑定启用门禁、可选日志和有界历史，默认只使用内存。`register_command(owner, definition, handler, options_provider, availability)` 按 owner 注册，`unregister_owner(owner)` / `unregister_command(id)` 注销；重复 ID 和无效定义返回结构化失败，不覆盖当前命令。`clear()` 清理内存和存储路径绑定，绝不删除或重写磁盘缓存。
- 命令定义字段为 `id / title / description / section / category / scope / source / target_name / confirmation / order / risk / args`；未知字段拒绝。旧合法定义兼容：`section / category` 默认“通用”，`scope` 默认 `global` 且仅支持 `global / target`，`source / target_name / confirmation / description` 默认空字符串，`order` 默认整数 `0`；风险为 `normal / caution / destructive`。同目录按 `order`、标题排序，面板展示范围、来源和当前目标环境。
- 参数包含 `id / label / kind / required / default / min / max / options / depends_on`，类型为 `text / text_area / int / float / bool / dropdown`；`depends_on` 只用于 dropdown，且只引用前面已声明的参数。下拉选项为 `{value: String, label: String}`；静态选项放在 `options`，动态选项通过 `options_provider(arg_id, normalized_previous_values)` 返回 `{ok, message?, options}`。`availability(values)` 返回 `{ok, message?}`，`handler(values)` 返回 `{ok, message?, data?}`；回调须把预期失败转换成结构化结果。
- `commands()` 返回描述快照；`inspect_command(id, values = {})` 返回 `{ok, code, message, command, values, options, errors, available}`。`execute(id, values = {}, confirmed = false)` 根据当前注册 ID 重新检查门禁、参数、实时选项和可用性；两类风险命令都必须确认，结果为 `{ok, code, message, data?}`，业务拒绝不得当作成功。发布构建许可、参数类型及边界、实时目标校验保持框架的严格策略。
- `favorites()` 返回 `{id, title, section, category, source, scope, target_name}` 快照，不保存参数；`is_favorite(id)` 查询，`toggle_favorite(id)` 返回结构化结果，`remove_favorite(id)` 幂等删除。新增收藏要求当前命令已注册；owner 注销后收藏仍保留，面板显示不可用原因并允许取消收藏。
- `history()` 返回有界记录 `{sequence, time_msec, time_text, id, title, section, category, source, scope, target_name, values, result}`。面板提供完整记录详情、“载入参数”和“再次执行”；载入只恢复表单，执行必须查询当前注册命令，重新校验参数及可用性。未注册历史保留显示信息但禁止执行。结果 `data` 接受可复制的标量、Godot 数学值、PackedArray 及无循环容器，不接受 `Object / Callable / Signal` 或嵌套超过 32 层的容器。
- `set_storage_path(path: String) -> Dictionary` 显式启用收藏和历史持久化，接受 `user://` 文件或绝对文件路径，拒绝 `res://`、相对路径和父目录跳转；空字符串只关闭写盘，保留内存。AppRoot 默认使用 `user://gm/history_and_favorites.dat`，环境变量 `FW_GM_STORAGE_PATH` 可覆盖为独立调试产物路径。私有 `_gm_storage.gd` 使用版本化、长度和 SHA-256 校验的 Variant 二进制包，禁用对象反序列化，完整保留 int64；文件上限 2 MiB，收藏和可持久化历史各最多 10000 项，加载前校验结构、类型、长度及历史序号。同目录临时写入和原子替换保护已有缓存，损坏文件不会污染当前状态，读写失败进入诊断而不伪造已落盘。
- `diagnostics()` 返回 `{owner, id, message, code}` 快照；同 owner 和 ID 的注册失败替换旧条目，成功注册及 owner 注销清理对应诊断，最多保留 256 项；存储错误使用 `@storage` owner。`clear_diagnostics(owner = &"")` 清理指定 owner，空 owner 清理全部。`registry_changed()` 仅通知命令注册表变化，`changed()` 通知界面刷新，`executed(entry)` 通知执行记录；收藏、历史和诊断更新不能冒充注册表变化。
- 宿主提供具体命令及状态来源。C# handler 经 bridge 向 `GameCore` 提交意图，GD handler 经 context 数据入口提交；服务和面板不直接访问玩法 system 或状态。GM 不提供脚本沙箱、远程身份鉴权、跨语言事务或业务回滚，GDScript 回调错误也不具有 C# 异常捕获语义。

## Bridge
- bridge 是 Godot 与 C# core 的唯一运行时边界。
- proto 是合同 DSL，当前不是严格 protobuf wire runtime。
- bridge 只接受固定五文件；parser 先收集完整文件集，再验证 import、共享 package 和类型引用。import 禁止父目录穿越、大小写漂移与歧义匹配。
- 支持的 proto3 子集：`syntax`、`package`、`import`、`message`、`enum`、普通字段、`repeated`、`oneof`，以及 message 内的 `reserved` 字段号/范围/名称。
- bridge 字段支持 `string / bool / float / double / int32 / int64 / uint32 / uint64 / sint32 / sint64`、同 schema message 和 enum；其他 protobuf 标量在生成前失败。
- C# 的 `double / uint32 / int64 / uint64` 分别保留 `double / uint / long / ulong`，scalar 与 repeated 字段使用同一数值检查；Variant 整数不先转成 int32 再写入宽整数。Godot 的有符号整数及 `uint32` 使用 `int`，`uint64` 使用规范十进制 `String`；`float / double` 分别检查有限 binary32 / binary64。手组 Godot 字典时也必须遵守这个表示合同。
- oneof 的 typed payload 始终保留原字段类型。兼容平铺字段若合并了同名 signed64 与 uint64，则以 C# `decimal` 表达两者的精确并集，再按实际 variant 校验；这不是新的 schema 标量。Godot 数值 creator 使用 Variant 入参检查原始类型，避免引擎提前把小数截成整数。
- 保留既有空 ID marker 约定：`PlayerId` 表示 signed64，`EntityId` 与其他 `*Id` 表示 signed32，均按对应整数完整校验。带真实字段的 `*Id` message 及 `*Id` enum 在生成前拒绝，不能把消息字段悄悄丢掉；需要结构化 ID 或枚举时使用不歧义的类型名。
- `optional`、`map`、`service`、`option` 等未声明语法会直接报错；`reserved` 会校验字段冲突、重叠范围和非法编号。
- parser 会拒绝未知类型、重复 message/enum、重复 field 名/编号、重复 enum 名/编号、非法 tag、proto3 enum 首项非零和未闭合 block。
- schema 会按实际 C#/GDScript 命名规则检查生成的字段、成员、类型和 wrapper；不同声明映射到同一标识符时，在写文件前失败。
- `fwgen bridge` 生成 Godot 统一入口、C# bridge 类型、基础 codec、intent/event/packet codec。
- bridge schema 在一次 parse 后派生全部产物；同名 oneof payload 字段只有兼容类型才能合并，否则生成失败。
- 基础 codec 的协议版本由解析后的五文件语义生成稳定 SHA-256 指纹并截取为正整数；注释、空白和声明顺序不改变版本，package、文件角色、类型、字段、编号、重复性、oneof 或 enum 变化会自动改变版本。
- 包含 `double / uint32 / int64 / sint64 / uint64` 或既有 `*Id` 字段的 schema 还把数值 codec 版本加入协议指纹，旧的缩窄 codec 与新 codec 不允许假装同版本互通。升级须两端同时重新生成；未使用这些类型的 schema 保持原指纹规则。
- 生成 DTO 保留 proto3 零值：整数为 0、bool 为 false、string/enum unspecified 为 `""`。
- intent 表达“想做什么”，view 表达“允许看到什么”，event 表达“一次发生了什么”，packet 只做信封。
- `Fw.Rt.Bridge.WireFrame` 是纯 C# 传输帧：`FWIR + version + flags + decoded length + payload length + SHA-256 + payload`；Brotli 只在确实缩小时启用，长度校验避免整数溢出。SHA-256 只提供损坏检测，不代替认证或加密。

## Network
- `INetTransport` 统一 server、client、无连接端点、connected/unconnected 收发、主动断开、channel、投递语义和诊断快照；实现可替换，宿主无需改 packet 或 core。
- `LiteNetTransport` 是当前默认 adapter，使用独立逻辑线程与有界线程安全接收队列；提供 8 个 channel、可靠有序、可靠无序、可靠 latest、不可靠 latest 与未连接消息。队列溢出时不可靠消息计入 drop，可靠消息会断开连接以触发宿主 journal 重放。
- `NetTransportSnapshot` 同时区分应用消息 payload 与底层 wire 数据报统计，包含连接数、字节、包数、传输层丢失、错误和队列丢弃。
- `NetCommandJournal` 按单调 id 保存待确认命令，支持累计完成和显式背压；`NetCommandLedger` 为 authority 保存有界终态并保证相同 id 首次结果不被覆盖。
- `NetInputHistory<TState>` 保存有界 latest 状态历史并正确处理 `uint` tick 回绕；状态重复 tick 只替换最新值，过期 tick 不回退。
- `NetFaultSimulator<T>` 以固定 seed 注入丢失、重复、乱序和延迟，用于 transport 之外的确定性协议测试。
- LiteNetLib 只存在于 adapter 文件和 NuGet 依赖中；宿主 bridge 决定哪些 packet 是 command、state、snapshot、map 或 discovery，框架不认识这些业务分类。

## Config
- `fwgen config` 从 config schema 生成 Godot config 入口，C# 模式另生成 C# typed config、路径常量和 codec；配置打包仍复用既有格式实现。
- 宿主在 `fw.toml` 配置可选 `[gen].fwe` 后，`fwgen config` 还会生成 `_config_schema.json`，包含 schema hash、根表来源与格式、CSV 表头、字段编辑类型、嵌套 message 和 config 引用。
- 该输出是编辑器可消费的数据合同，不是对某个编辑器进程的依赖，也不等于 FWE 已原生导入全部 FW 格式。CSV/JSON 来源与编辑模型转换由可选宿主适配器承担；fw、fwe 和自动化工具可各自使用，不应通过互相加载核心模块完成接入。
- config 字段支持 bridge 的基础标量、空 `Fixed32` marker 和同 schema message；enum、`bytes`、`fixed*`、`sfixed*` 当前不进入生成阶段。
- 配置的数值映射独立于 Bridge codec：C# 的 `float / double / uint32 / int32 / int64 / uint64` 分别生成 `float / double / uint / int / long / ulong`，`sint*` 使用对应有符号类型。所有数值必须有限且在声明范围内，整数不得接受小数或 bool；`float` 按 IEEE 754 binary32 舍入，`double` 保留 binary64 精度。
- 数值原文最多 4096 个字符，包括符号、指数与首尾空白，超限拒绝而非截取。生成的 Godot 读取器保留 JSON 数值 token 的原文与数值身份，并以整数比值进行 IEEE 最近值、中点取偶舍入；不依赖 Godot 的近似十进制转换，也不通过先舍入 double 再缩成 float 处理源 `float`。这一适配只在配置加载时运行，不进入逐帧系统，不改变编辑器读源与发布读 pack 的分工。
- C# 检查、打包与生成 codec 在浮点解析前做不丢有效数字的科学记数归一，避免 .NET 8 对超长整数系数与抵消指数组合错误归零；无需升级宿主运行时。
- JSON 源中 `int64 / sint64 / uint64` 的数值字面量只接受 `[-9007199254740991, 9007199254740991]` 内的合法整数；完整 64 位范围必须写十进制字符串，CSV 单元格本身是文本，可直接写全范围。pack 对三种 64 位整数统一写规范十进制字符串，避免 Godot JSON 数值解析经过 binary64 时丢失精度。
- Godot 配置中 `int32 / uint32 / int64 / sint*` 使用 `int`，`uint64` 始终使用规范十进制 `String`（零值为 `"0"`），不把超过 signed int64 的值转换成负数；`float / double / Fixed32` 使用 `float`，其中 schema `float` 的值先按 binary32 舍入。
- C# typed config 的属性保留 `init` 装配入口，repeated 字段为防御复制后的 `IReadOnlyList<T>`，底层是不可变访问包装，调用方修改传入列表不会改变配置。嵌套 message 使用相同合同，路径列表也不泄漏可变数组。Godot 公开配置入口返回递归只读的缓存快照；无效配置不标记 loaded、不缓存部分值、不伪造默认配置，返回空结果并报告错误，宿主应在启动时拒绝继续。
- 可选 FWE 合同把 64 位整数字段映射为 string 编辑器并标记 `valueEncoding: "decimal-integer"`；整数 `minimum/maximum` 使用十进制字符串，浮点字段标记 `finite: true`。这些是普通数据元信息，不引入 FWE 运行时依赖。
- schema 会检查生成的 C# 字段、类型、配置路径和 GDScript parser 名；保留名或名称归一化冲突在写文件前失败。
- `config_check` 检查 schema 与 `src/config` 的字段一致性。
- `config_pack` 把源配置打包到 `assets/config`。
- CSV 空白单元格按字段缺省处理；Godot 编辑器态读取源 CSV 与 `config_check / config_pack` 使用相同语义，标量回落到 proto3 零值，数组回落为空数组，配置引用回落到默认项。
- config pack 使用 76-byte `WCFG` header，校验版本、schema SHA-256、payload length 和 payload SHA-256；纯 C# `Fw.Rt.Config.ConfigPack` 是格式实现，生成器负责调用它，生成 codec 只负责文件读取与 typed 映射。
- 空 `message Fixed32 {}` 是 signed Q24.8 marker；源数据在两端均乘 256、按中点远离零舍入并检查 int32 范围，读取时除 256。C# 使用 `double` 承载结果，从而精确保留整个 Q24.8 范围，包含最大值 `8388607.99609375`；它不是未量化的任意浮点配置。
- 生成清单只把 config schema 与数据文件布局视为结构输入，普通数据值变化不会要求重生成代码。
- 默认模板自带最小 `src/config/game.csv.txt`，生成后可立即通过 check/build。
- 默认 C# 模板是 `Godot intent -> C# GameSystem -> view/event -> Godot VM` 计数器闭环；GDScript 覆盖模板使用 `GD intent -> GD GameSystem -> view/event -> Godot VM`，包含配置驱动增量与本地存档。

## Rooms
- `Fw.Rt.Rooms` 提供与游戏无关的房间目录合同、内存目录存储、HTTP 客户端和 HMAC 入场票据；框架不默认启动目录进程，也不规定游戏网络协议。
- `RoomDirectoryStore` 只保存房间发现与准入元数据，不保存玩家档案、玩法状态或游戏网络连接；当前实现是单进程内存存储，不提供持久化或多实例一致性。
- DS 使用目录注册密钥注册房间，目录返回心跳 token、该房间独享的 admission secret 和基于租约计算的建议心跳间隔；注册密钥不直接签发玩家票据，单台 DS 不能伪造其他房间的票据。
- DS 按不大于目录建议值的间隔提交人数、状态以及可变的地图、容量和标签；超过 stale 时间未心跳的房间自动移除。客户端按 `game id + protocol version` 查询，因此不兼容版本不会互相显示。
- 客户端普通加入前向目录申请短期 ticket；创建房间使用带可选 `CreatePayload` 的原子 `Allocate` 预留一台无人房间，避免并发创建者取得同一台 DS。`RoomAllocationRequest.PreferredHost / PreferredPort` 可把候选限制到已注册的 endpoint，空字符串和端口 `0` 表示不限制；它们不能绕过目录直接连接未注册服务。目录不解释 payload 的游戏语义，只限制其为最多 1024 个 UTF-8 字节，并把原文签入 ticket 后返回。预留随 ticket 到期自动释放，首名玩家加入并被心跳确认后转为普通开放房间。
- 游戏 authority 应在分配玩家身份与创建权威状态前验证 game、room、过期时间、签名和 `CreatePayload`，自行限制 ticket 重放，并由宿主规则原子校验和应用创建参数；不得先创建默认玩法状态再用普通房间命令补改。
- `RoomStatus.Playing` 表示已开始且允许宿主提供观战的房间；普通 `List` 只返回可加入状态，`ListSpectatable` 单独返回 playing，避免玩家加入与观战准入混用。
- `RoomTicket` v3 把 `play / spectate` purpose 与规范化 permission 列表纳入 HMAC；v2 票据只按 `play` 兼容读取。`Join` 只签发 play ticket，`Spectate` 只签发 spectate ticket，具体视角、延迟和人数策略仍由宿主 authority 执行。
- `RoomDirectoryClient` 仅允许 loopback 使用 HTTP；非本机目录必须使用 HTTPS。注册密钥、心跳 token 和 admission secret 都不得进入客户端或源码配置。

## 生成
- `fwgen sync` 读取 `[runtime] / [use]`；C# 模式为 game/host 生成只含 `core + 所选 Kit` 的 props。game 端把启用 Kit 的 GDScript 投影到 `src/scripts/_fw`，重写内部 `res://` 路径，并按上一版清单删除已禁用 Kit 或旧投影根中的受控输出。GDScript 模式不输出程序集引用。
- `sync` 在被 Git 忽略的框架脚本根写入 `.gdignore`，让 Godot 只扫描 `[use].game` 选择的投影。
- `SystemGen`、`BridgeGen`、`ConfigGen` 只编排流程；schema 层先解析并校验完整语义模型，Godot/C# renderer 只消费同一模型，不再各自推断 root、enum 或字段集合。
- `BridgeModel` 固定一次解析得到 intent/action/event/packet root、enum、view 和字段集合；`ConfigModel` 固定一次解析得到 message、root、字段集合与 schema hash。校验器和 renderer 因此不会使用两套命名或分类规则。
- 所有输出使用确定性排序；重复生成内容保持一致。
- 所有文本产物统一使用 LF、移除行尾空白，并且文件末尾恰好保留一个换行，避免编辑器规范化造成清单误报。
- `sync / system / bridge / config / config_pack` 先把本次写入和删除全部放入内存批次，再准备同目录临时文件并提交；进程内任一步失败都会逆序恢复旧文件，新建文件会删除。
- 生成清单与对应代码在同一批次提交；清单 hash 直接基于待提交字节计算，不会提前认可磁盘旧产物。
- 内容未变化的文件不会重写；`config_pack` 同批删除不再对应当前 config root 的旧 `.bin`。
- `_fwgen_manifest.json` 记录生成器、输入和完整输出集合的 hash，包括启用的 FWE 契约；C# 模式放在 `src/csharp/_gen`，GDScript 模式放在 `src/scripts/_gen`。`fw check` 拒绝缺失、过期、集合异常或被手改的生成产物，两种模式均保留生成保障。
- `fw check` 同时检查路径、目录、角色后缀、禁止引用以及 system/bridge/config schema。
- `new` 在返回成功前自动完成生成、`config_check` 和 `fw check`；非法框架路径在模板写出前拒绝。
- `new` 默认保留已有文件与 `fw.toml` 运行时；显式 `--runtime` 与既有工程不一致时在模板写出前拒绝，`--force` 也不能转换运行时。

## 测试
- `FwGenTests` 按 `proto / system / bridge / config / runtime / api` 分组，覆盖合法/非法 proto、import/package/oneof、proto 零值、生成标识符冲突、system phase/回滚/fault 清理、生成锁、批次新增/替换/删除回滚、生成清单、config pack 和 wire frame，包括 import 穿越/歧义、数字溢出、格式头、版本、校验和、长度边界与逐字节变异。
- `tools/test.ps1`、`tools/test.sh` 会构建模块与生成器，运行 `FwGenTests` 与 `Fw.Verify`，并在全新临时目录验证 `new -> sync -> check -> config_pack -> build`。
- 测试会比较规范源与模板镜像，并验证重复生成、重复打包的内容完全一致。路径回归覆盖默认 `fwc`、`modules/code kit`、非法路径拒绝和移动后生成器源码变化检测；CI 在 Windows/Linux 对两种安装位置分别执行完整链路。
- 本地存在 Godot .NET 时继续执行 headless editor 扫描、编辑器改写后的二次 check/build、runtime 故障注入、通用服务探针和主场景启动；可用 `GODOT_BIN` 显式指定可执行文件。
- 完整脚本在生成代码测试之前解析 Godot，并让数值探针与模板探针使用同一引擎；CI 缺失 Godot 或尝试跳过时失败。Windows/Linux 编辑器验证均等待 `--import` 完成，不在资源导入完成前退出。
- `.github/workflows/ci.yml` 使用只读仓库权限，在 Windows 与 Linux 安装固定 Godot .NET，并执行同一完整测试链；同一引用的新任务会取消旧任务，单个 job 最长运行 30 分钟。
- `fw/fwc/Directory.Build.props` 统一 core、Kit、tool 与测试工程的 target framework，并把 C# 警告视为错误；`fw/fwc/csharp/Directory.Build.props` 只负责向生成器和验证器导入该事实源。
- C# snapshot 冻结 `Fw.Rt.*` 的公开类型、继承关系、构造、字段、属性访问器、事件、方法和运算符；Godot snapshot 自动扫描 `fw/fwc/scripts/fw` 下全部 `class_name`，冻结直接基类、方法签名与默认值、signal、属性和常量值。
- `fw/fwc/tests/runtime_test.gd` 覆盖 binding 所有权、pool 状态互斥、ViewStore 缓存、UI wrapper/form logic、失效 UI stack、GDScript system 与 mode 回滚；`fw/fwc/tools/verify_runtime.gd` 覆盖 event/FSM/system、asset 并发与 provider 生命周期、pool/log/audio/display/debug。普通 Godot `ERROR` 默认会让测试失败，仅逐条列出的故障注入可放行。

## 治理
- FWC 的 `docs/rule.md`、`docs/spec.md`、`docs/use.md` 是框架规范源；宿主安装后位于 `fw/fwc/docs/`。
- 默认模板中的 `docs/fw/` 是上述文档的派生产物，不作为反向维护源。
- 通用 `fw-code` 技能源唯一位于独立 FWS 的 `skills/fw-code/`；FWC 与默认模板不再分发旧 `fw` 或另一份 `fw-code` 技能。FWC 的代码和规范不依赖 FWS 才能使用。
- `hooks/pre-commit` 只做 FWC 文档源到默认模板的同步；若更新派生文件会中止提交，要求审阅并重新暂存。
- hook 不读取父工程、不自动 `git add`，`new/gen/build` 也不修改 Git 配置。
