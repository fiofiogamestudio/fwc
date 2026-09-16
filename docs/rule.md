# Fw Rule

## 工程布局
- 仓库根、Godot `res://` 根和 FW 宿主根保持同一个目录。新模板使用 `src`、`assets`、`docs`、`output`、`fw` 五个浅层容器；`fw` 只是组件容器，FWC 的实际安装位置由 `[dotnet].fwgen` 绑定，不把 `fw/` 本身认作 FWC。
- `src` 保存源码、schema、配置源和工具/测试；`assets` 保存场景、prefab、运行素材与生成配置包；`docs` 保存文档；`output` 默认平铺已交付报告或整组交付物，可重建的过程日志与临时构建结果保存在隐藏的 `.local`。生成代码留在对应语言源码树中，不手改。
- 本文中的路径是新模板默认值。已有宿主以 `fw.toml` 为事实源；`[layout]` 可指定 `scenes / prefabs / tools / tests`，未声明时保持历史默认 `scenes / prefabs / tools / tests`。角色规则在所配置目录内照常执行，不能通过移动目录绕过检查。
- `start.bat` 是 Windows 唯一快捷入口，转交配置的工具目录中的 `start.ps1`；菜单使用英文，命令行继续可用。组件脚本接受显式工程根，避免依赖调用工作目录。
- `.gdignore` 只放在确定不参与 Godot 导入/加载的边界；模板只隐藏 `docs`、`output`。不能整棵隐藏 `src`、游戏 C#、脚本或包含 Godot 探针的工具/测试目录。`.gdignore` 不代替 .NET Compile 排除或导出过滤。
- 游戏 C# 项目显式编译配置的 C# 源码树，不泛扫全部 `src`；工程根保留 `.csproj`、`global.json`、`Directory.Build.props`。移动运行素材/脚本须连同 `.uid` 与已有 `.import` 设置处理并修复引用，`.godot` 是可重建缓存。

## 简介
本文件定义 FWC Godot 游戏工程的长期规则，支持 GDScript 或 C# 客户端玩法运行时。
规则只描述工程边界和编码范式，不描述具体玩法、临时实现或操作步骤。

## 规则

### 权威
- `[runtime].game` 是客户端运行时事实源，只接受 `csharp / gdscript`，未声明时保持既有 C# 行为；语言切换不转换已有玩法。
- 每个游戏只维护一份玩法权威实现。C# 模式由 C# core 执行规则；GDScript 模式由 GD 玩法 system 或独立规则对象执行规则，UI 均不拥有规则状态。
- C# 模式的 Godot / GDScript 负责表现，经过 bridge 提交意图；GDScript 模式可在语言内通过 context 数据入口提交意图，无需跨语言 bridge。
- 表现层只能消费玩法层的 view、event 和配置。
- 表现层不得保存或推导核心规则真值。
- 生成器使用 .NET 不代表游戏依赖 .NET。下文 C# Core、Bridge 及依赖 C# Kit 的规则只在对应运行时能力启用时适用。

### 分层
- App 只负责全局入口和 mode 切换。
- Mode 是 Godot 独有的运行场景入口，只负责场景装配、system 装配和表现层装配。
- System 负责一个稳定阶段的运行逻辑。
- Service 负责框架能力，不属于 system。
- Logic 负责表现层逻辑。
- View 只负责渲染适配，不拥有对象生命周期。
- Form / Widget 是 UI 表现对象，负责 UI 结构、局部表现和交互信号。

### 模块
- `core` 是基础能力，不在 `fw.toml` 中重复声明；C# 目标自动引用 `Fw.Core`，GDScript 客户端不因此引用 C# 程序集。
- 运行时 Kit 固定为 `app / anim / net / rec / ai / lua`；具体玩法、物品、地图、Boss、法术和游戏 AI 留在宿主。
- Kit 只能直接依赖 `core`，不得横向依赖其他 Kit；同一 Kit 内的 adapter 子程序集可以依赖本 Kit 主程序集。
- `tool` 可以依赖 `core` 和任意 Kit；运行时 Kit 不得反向依赖 `tool`。
- `app` 保存 Godot app/mode、asset、pool、UI、本地化、音频、显示和调试能力；`anim` 保存共享动作采样、朝向、motion match、Rig、IK 和骨骼外观能力。
- `net` 保存 transport、投递、输入历史、房间、心跳和票据，不保存录像；`rec` 保存帧归档、checkpoint、恢复和 seek，不依赖网络。
- `ai` 只保存运行时决策、导航、搜索和模型推理；训练、评测和 league 属于 `tool/train`，网络故障模拟属于 `tool/e2e`。
- `lua` 只表示 MoonSharp 沙箱、query、command 和 ScriptGraph，不得伪装成包含加载、依赖、安全、版本与发布流程的完整 Mod 系统。
- `[use].game` 与 `[use].host` 是必填项，分别声明目标使用的 Kit；数组只能包含 Kit 短名，重复项、未知项和显式 `core` 必须失败。`app` 只投影给 game，host 选择它必须失败而不是静默忽略。
- GDScript 首批仅允许 game 选择 `app`、host 为空，不支持 C# host、bridge schema、core system 或 C# 运行时产物；不支持的声明必须在生成前失败。
- Godot 工程只读取 `src/scripts/_fw` 投影；`sync` 必须隐藏框架源脚本，避免重复 UID/class，并删除已禁用 Kit 的旧投影。

### Context
- mode context 和 system context 都使用 `refs / config / state`。
- `refs` 只保存依赖对象引用。
- `config` 只保存启动参数和只读配置。
- `state` 只保存运行期状态。
- system 的 `refs` 只指向其他 system 的 context。
- system 默认只读其他 system context 的 `state`。
- system 如需写入其他 context，只能调用对方 context 暴露的明确数据入口方法，不得直接改写对方 `state` 字段。
- system 不直接持有其他 system 本体。
- system context 不保存 scene、camera、pool、UI、form、view 等表现层对象。
- presentation logic 通过 context 数据入口或 intent 提交操作，不持有或调用 system 本体。

### System
- system 使用 `id / phase / context / init / tick / shutdown`。
- system 顺序由 phase 决定。
- system 可以声明对同 scope 或 parent scope system 的显式依赖；依赖必须存在，且不得指向更晚 phase。
- App scope 生命周期必须长于以它为 parent 的 mode scope；parent 不得反向依赖 child。
- system 只有完成全部初始化后才能进入 running；初始化失败必须按逆序回滚所有已尝试 system。
- shutdown 必须可重复调用，并在单个 system 清理失败时继续清理其余 system。
- 非 running 状态不得 tick，也不得继续注册 system 或修改 phase。
- system 声明事实源是 `src/schema/systems.toml`。
- `src/schema/systems.toml` 用 `godot.*` 描述 GDScript system。
- `src/schema/systems.toml` 用 `core.*` 描述 C# core system。
- C# core system 由 `GameCore` 内部的 system runtime 按生成顺序推进。
- 生成的 system setup、system 注册和 bridge/config 合同不得手改。
- 生成目录统一使用 `_gen`，表示用户不应直接修改。
- 生成文件统一使用 `_` 前缀，表示用户不应直接修改。
- 生成的 GDScript 文件统一放在 `src/scripts/_gen`。
- 生成的 C# 文件统一放在 `src/csharp/_gen`。
- system/bridge/config schema 必须在写出任何产物前完成目标端能力与生成标识符校验。无法正确生成的声明必须直接失败。
- Godot 和 C# 共享 `system / context / phase / refs / config / state` 主干；GDScript 工程的权威阶段也使用 `godot.*` 声明，不复制 C# 注册。
- 共享的是运行范式，不是所有文件后缀。

### C# Core
- C# core 只负责权威状态、确定性机制和规则执行边界。
- C# 分为 `bridge / core` 两层。
- `bridge` 是边界层，只负责 Godot 调用、网络、packet、codec 和数据进出。
- `core` 是玩法权威层，只负责 `GameCore` facade、`CoreContext`、有 phase 的 core system、state、rules、config 和 const。
- `GameCore` 是对外 facade，只做启动、tick、查询和边界方法。
- `system` 只负责有 phase 的运行阶段。
- `context` 只保存 `refs / config / state`。
- `rules` 只保存无状态规则函数，不持有字段，不参与 tick。
- `rules` 只能被 core system 或 core facade 调用。
- `state` 保存可变运行期状态。
- `intent` 保存表现层整理后提交给 core 的玩家意图数据，不保存执行结果。
- `event` 保存 core 输出事件。
- `config` 保存只读配置结构。
- `codec` 只负责数据格式和 C# 类型转换；bridge codec 特指 Godot Dictionary 与 C# 类型转换。
- `const` 只保存少量编译期常量，不保存玩法调参。
- `query`、`solver` 不作为架构后缀；需要复用的计算归入 `rules`。
- 使用可编辑逻辑时，C# 只投影只读事实、提供通用能力并校验结果，不在适配层重复实现同一决策。

### Bridge
- bridge 是 Godot 和 C# core 的唯一运行时边界。
- GDScript 不直接依赖 C# core 内部类型。
- C# core 不依赖 Godot scene、form、view 或 GDScript system。
- bridge 协议事实源是 `src/schema/bridge/*.proto`。
- bridge schema 固定由 `value / intent / view / event / packet.proto` 五个语义文件组成，并声明同一个 package；不得增加同级私有分类文件。
- bridge 派生的输入命令、事件和字典字段合同由生成器生成。
- bridge 的生成合同和基础 codec 放在 `src/csharp/_gen`。
- fwgen 只支持文档声明的 proto3 子集；未知语法、重复字段或未闭合结构必须直接失败，不得静默忽略。
- message 的 `reserved` 声明必须阻止退役字段号和字段名被后续字段复用。
- bridge 字段只允许文档声明的可移植标量、同 schema message 与 enum；不得接受 codec 无法双端还原的标量。
- proto enum 未赋值时保持 unspecified 空值，不得擅自选择第一个业务枚举；数值保持 proto3 零值。
- intent action、event 和 packet 的 variant root 各自只能有一个 oneof group。
- 联机 wire codec 必须能被 Godot 客户端和纯 C# DS 同时读取；不得依赖 Godot 引擎私有二进制格式作为网络协议。
- wire frame 必须校验 magic、版本、flags、编码/解码长度和 checksum，并在解压过程中执行硬上限。
- 联机 packet 必须校验协议版本；加入战局后的 connected packet 必须校验会话身份。

### Network
- `Fw.Rt.Net` 只提供跨游戏的 transport、投递语义、命令 journal、命令去重和输入历史，不定义宿主 packet、玩家 intent、房间规则或测试故障模拟。
- 宿主 bridge 负责把 packet 类型映射到 channel 与投递语义；玩法 core 不直接依赖 transport 实现。
- transport 必须通过 `INetTransport` 隔离，宿主不得泄漏 LiteNetLib、Steam 或平台 SDK 类型。
- 一次性命令必须进入有界 journal，直到收到权威终态确认才移除；容量耗尽必须显式背压，禁止静默丢弃。
- 可覆盖状态使用 latest 语义，并由宿主决定短时保持或输入历史窗口；不得把旧状态当一次性命令反复执行。
- authority 必须对命令 id 去重并保留有界终态记录；重传、重复和重连不得导致命令重复执行。
- transport 接收队列必须有界；不可靠消息溢出可丢弃但必须计数，可靠消息溢出必须中断连接并依靠未确认 journal 重连重放，禁止伪装成正常接收。
- 未连接消息只用于发现、探测等无会话用途；建立会话后的 packet 必须使用 connected transport 并继续执行宿主协议与身份校验。

### Config
- 配置 schema 事实源是 `src/schema/config/*.proto`。
- 配置数据事实源是 `src/config/*`。
- 配置打包产物放在 `assets/config/*`，不作为规则事实源，不手工修改。
- Godot config 入口由配置 schema 生成。
- 启用 C# 运行时的工程另由配置 schema 生成 C# typed config、config path 和 config codec。
- 玩法参数优先配置化。
- 生成配置文件不得作为规则事实源。
- config 的 GDScript 合同放在 `src/scripts/_gen`，C# 合同只在启用时生成到 `src/csharp/_gen`；两种模式共用 schema 与 pack 格式。
- config 字段只允许文档声明的标量、`Fixed32` 与同 schema message；未支持的 enum 或标量必须在生成前失败。
- `Fixed32` 是可选的空 marker，表示 signed Q24.8；不得给 marker 添加字段或改变 256 scale。
- config pack 必须包含 magic、版本、schema hash、payload length 和 payload checksum，并使用原子替换写入。
- config pack 的 C# 编解码合同只允许由纯 C# `Fw.Rt.Config.ConfigPack` 实现；生成器和生成 codec 不得各自复制格式解析。
- 调整数据行只需 check/pack；只有 schema 或 CSV/JSON 文件布局变化才需要重新生成 config 代码。

### AI
- `Fw.Rt.AI` 只提供跨游戏的黑板、决策图、Utility、Behavior Tree、StateTree、GOAP、导航、预算和确定性执行机制，不保存宿主玩法。
- `Fw.Rt.AI` 运行时只做决策和推理；训练数据、训练器、批量评测和 league 只能进入 `tool/train`。
- `DecisionGraph` 是运行时只读 IR，不是策划编辑格式；可视资产应按条件、目标、行为树、状态机和 GOAP 的本来语义编写，再由 `DecisionAssets` 在启动阶段编译。
- 行为树必须是单根、单父级的严格树；状态机以状态为节点、转换为边；Utility 编辑目标及评分，GOAP 编辑目标和动作，不得重新混成一张通用蓝图。
- 每个权威对象必须独立保存 `DecisionSession`、随机状态和需要续算的搜索状态。
- 图只能通过 `ITaskHost` 请求宿主能力；框架不读取宿主 context，不直接修改世界，也不生成游戏专用 intent 或 command。
- 宿主负责定义可用 task、黑板键和语义资产合同，并在启动阶段校验全部树、条件、目标、状态、规划和配置引用。
- 同一决策层只能有一个最终选择器；模型、搜索或脚本若不完全替代该选择器，只能提供事实、评分或候选，不得并行提交另一份目标。
- Utility 目标条件是硬约束；条件不满足的目标不得参与评分，也不得因切换阈值或既有会话继续执行。
- 生产运行使用 Utility 自己的最终选择；训练、仿真和确定性测试需要执行指定合法目标时，必须通过 Utility 的显式目标入口，不得直接改会话内部选择状态。
- 决策预算按确定性工作量计数；预算耗尽必须挂起或安全失败，不得用真实耗时截断，也不得提交部分结果。

### Optional Script
- `Fw.Rt.Script` 是可选的跨游戏 Lua 沙箱和 JSON-like 值边界，不是 AI 或决策图的必需依赖，也不保存宿主玩法。
- 该能力由 `lua` Kit 装配；未选择 `lua` 的目标不得获得 MoonSharp 包引用。
- 脚本事实源、函数合同、图节点语义和 FWE 编辑器定义属于宿主工程。
- 脚本不得自动访问 CLR、文件、网络、系统时间或进程环境；只能调用宿主显式注册的只读 query。
- 脚本 command 先收集，函数成功返回后才交给宿主校验和执行；异常或预算超限时整批 command 作废。
- 脚本输入、输出和 command 参数只允许空值、布尔、数字、字符串、数组和字符串键对象。
- 权威脚本不得使用 Lua 自带随机数；随机性必须由宿主注入确定性 query。
- 脚本模块全局只能缓存启动时已校验的只读配置；可变权威状态必须经由每次调用的输入和返回值传递。
- 模块加载和单次调用必须有指令预算、深度限制和集合数量限制。
- 宿主必须在启动阶段加载模块、验证入口函数和图结构，不能把内容错误推迟到战局中。

### 表现
- UI 使用 `form + logic + widget`。
- world-space 对象使用 `actor / view / logic / vm`。
- Godot 入口场景放在 `assets/scenes/app`。
- mode 环境场景放在 `assets/scenes/env`。
- 表现资源目录按对象角色拆分为 `assets/prefabs/actor`、`assets/prefabs/form`、`assets/prefabs/widget`、`assets/prefabs/fx`。
- 不使用 `assets/prefabs/ui` 这类混合目录；UI 顶层对象是 `form`，UI 局部对象是 `widget`。
- prefab 根节点脚本必须匹配所在目录角色；例如 `assets/prefabs/actor` 使用 `_actor.gd`，`assets/prefabs/fx` 使用 `_fx.gd`。
- view model 是表现层数据，不是 core 状态。
- `vm_builder` 是纯转换器，只负责把 core/bridge view 转成 Godot VM，可被 system 调用。
- 表现层可以做动画、渐变和缓存，但不得改变 core 结果。
- service 使用领域 API，不使用表现对象生命周期名；例如 FUI 使用 `open / close`，FPool 使用 `spawn / recycle / flush`，FAsset 使用 `load / unload`。
- 事件、状态机、日志、音频、显示和调试服务只提供跨游戏机制，不保存具体玩法状态或内容表。
- core 只输出稳定本地化 ID、结构化参数和可选 fallback，不读取当前语言，不把显示文本作为规则分支条件或存档主键。
- 本地化目录、fallback、字体和 locale 资源属于表现层；基础游戏、DLC 与 Mod 通过独立 provider 接入，覆盖顺序必须显式且确定。
- UI 不缓存已经翻译的字符串作为事实源；需要响应语言变化的控件使用 binding 或由 VM 重新生成。
- 翻译参数名和富文本结构必须跨语言保持合同一致，缺失翻译、占位值和参数漂移由宿主 CI 阻止。
- presentation object 包括 `actor / form / widget / fx`，对外统一使用 `setup / clear`，内部扩展点统一使用 `on_setup / on_clear`。
- UI 打开采用事务语义：新 form 完成 setup 后才能替换旧 form；失败不得破坏现有 UI stack。
- UI wrapper 与 form logic 的 `setup/attach` 必须先清理旧 owner，`clear/detach` 必须关闭其持有的 form；外部释放 form 后仍要修复 stack。
- 状态型表现对象使用 `apply(vm, dt)`，包括 `actor / form / widget`。
- 事件型表现对象使用 `play(payload)`，主要用于 `fx`。
- `fx` 必须继承 `FFx` 或遵守同等协议，结束时通过 `finished` signal 通知持有方回收或清理。
- 可交互表现对象使用 `action(name, payload)` 输出交互，不直接调用 core。
- 标准 feature view 使用 `setup(root) / render(root, vm, dt) / clear(root)`，不管理对象生命周期。
- `FViewStore` 是框架内部 refs/props/binding/VM 存储器，不是业务 `view`，不得作为 feature view 基类。
- 自包含 visual component 可以使用更窄的 `update_*` API，但只能被上层 object/view 持有，不得读写 system context。
- 程序化 Rig 通过 `FProceduralRigAdapter` 消费语义目标并写入 `Skeleton3D`；上层只能依赖 `pose_family`、语义骨骼、socket、fit 和 metrics，不能依赖具体模型骨骼名、Skin 或 AnimationPlayer。Adapter 不得读取输入、产生权威 root motion、修改 core 状态或反向移动道具。刚性分段与完整 skinned humanoid 后端必须遵守同一合同；每次清空或重新配置时必须恢复自己写入且仍未被外部动画改写的通道，不能让上一帧解算结果成为下一帧语义目标。宿主若让程序动作参与权威判定，Core 与表现必须通过框架纯采样器消费同一份固定 tick 轨道，不能把骨骼结果或另一套表现关键帧当作命中事实源。
- `FMotionMatcher` 只输出表现候选，不得拥有输入、角色状态、动画播放器、场景节点或位移权限。宿主可以缓存由真实动画采样出的数据库并限制查询频率，但方向、步态或当前 clip 所有权改变时必须立即查询；未查询帧只能继续播放已选候选，不能伪造新匹配。匹配结果不得作为 Core 速度、碰撞、体力或命中的事实源。
- 上下身分层只能改变表现所有权：移动中下身根与基础步态归速度所有，上身扭转应沿连续躯干链分配并平滑进出；普通上身动作不得提交脚 IK 后反向覆盖步态。手部可达补偿只能使用保持髋-脊柱-胸、胸-肩与手臂段长的受限关节解算，不得平移内部躯干骨、缩放骨骼或移动权威道具来掩盖残差。武器或施法动作坐标系必须始终使用权威动作朝向，不得用腿部平滑、躯干限制或 IK 结果反推 Core 朝向和命中。
- logic 只编排表现对象，不直接绕过对象协议操作 view。
- `logic` 是表现层逻辑词，不用于 C# core 规则层。
- `view / vm / vm_builder / actor / fx / form / widget` 是表现层角色词，不用于 C# core。
- `ui` 不作为手写文件角色后缀；UI 局部组件统一使用 `widget`。

### 命名
- 文件名使用 `snake_case`。
- GDScript `class_name` 使用 PascalCase。
- C# 类型使用 PascalCase。
- 被 GDScript 按路径加载的 C# 脚本入口例外：类型名必须和 `.cs` 文件名完全一致，这是 Godot C# 运行时约束。
- GDScript 创建 C# Node 必须通过 `FCSharp.create_node()` 或同等的 `Node + set_script` 流程，不直接假设 `CSharpScript.new()` 可用。
- 私有字段使用 `_camelCase`。
- `fw.toml` 中的普通路径表示工程约定入口，路径名不能随意漂移。
- `fw.toml` 只允许框架声明的 section/key；未知字段、重复字段、空值和逃出工程根目录的路径必须失败。
- `fw.toml` 中的 `gen` 表示生成代码根路径，内容不能手改。
- `fw.toml` 中的 `pack` 表示生成数据包路径，内容不能手改。
- 跨 Godot / C# 的共同架构概念：`system`、`context`、`config`、`state`、`event`、`bridge`。
- 应用入口后缀：`app`，用于 Godot 全局入口或纯 C# DS 入口。
- Godot mode 入口后缀：`mode`。
- Godot 表现层后缀：`logic`、`view`、`vm`、`vm_builder`、`actor`、`fx`、`form`、`widget`。
- Godot 工具脚本后缀：`tool`，仅用于 `tools` 下的编辑器或命令行辅助脚本，不参与运行时分层。
- C# core 后缀：`core`、`state`、`system`、`rules`、`intent`、`event`、`config`、`codec`、`const`。
- C# bridge 内部运行层后缀：`runtime`。
- C# DS 兼容层后缀：`compat`，仅用于纯 C# DS 替代 Godot 基础类型或集合 API 的适配层。
- Bridge / 生成后缀：`packet`、`types` 只用于 bridge schema 或 `_gen` 生成产物，手写业务文件不得使用。
- 宿主游戏手写代码文件必须以明确角色后缀结尾；没有明确角色的文件，要么合并到已有角色里，要么先证明它是必要的新角色。
- `fw` 内部基础设施可以使用框架角色词，例如 `root`、`manager`、`store`、`refs`、`props`、`binding`、`gen`；这些名字不得扩散到宿主游戏业务代码。
- 领域名可以出现在文件名中，但不得伪装成新的架构角色词。
- 名字应短而明确，避免无意义缩写和冗余后缀。

### 工具链
- 根 `global.json` 是开发工具 .NET SDK 的版本事实源；C# 客户端还在其中固定 `Godot.NET.Sdk`，GDScript 客户端不使用该 SDK 加载游戏。
- 根 `Directory.Build.props` 是开发期 .NET 项目及启用的 C# 宿主/DS 的 `TargetFramework` 事实源；C# 模式中 Godot 可能在游戏 `.csproj` 显式写回同一值，两处必须一致。
- FWC 实际安装目录中的 `Directory.Build.props` 是框架程序集的 `TargetFramework` 事实源，其 `csharp/Directory.Build.props` 只能导入它，避免不同目录下的 Kit 漂移。
- 框架以 Godot 支持的运行时版本为 target baseline；命令行工具可通过 `RollForward` 使用已安装的更高兼容运行时，不能反向抬高游戏程序集 target。
- C# 模式的游戏 `.csproj` 可省略 `Godot.NET.Sdk` 版本或显式写出版本；显式版本必须与 `global.json` 一致。
- C# 模式的 `project.godot [dotnet].project/assembly_name` 必须等于 `fw.toml [project].name`；GDScript 模式不得声明 Godot `[dotnet]` 段或 C# 功能标记。
- C# 导出必须保留工程根与程序集同名的 `.sln`，其中引用实际游戏 `.csproj` 并包含 `ExportDebug / ExportRelease` 配置。单独 `.csproj` 构建通过不等于 Godot 导出通过；导出入口须检查错误日志和实际托管程序集/运行库产物，再启动导出包验收，不能只判断退出码为 0。
- 本地和 CI 应按启用的运行时执行 generator test、模板生成、构建和 Godot headless 测试；C# 路线执行 Release/Debug 程序集构建，GDScript 路线执行标准 Godot 检查与目标平台导出验收。

### 版本
- 框架公共合同包括 Godot 基类与 service、Kit 公共 API、`fw.toml`、生成命令、schema 子集和生成类型；改名、删除或改变既有语义都属于破坏性变更。
- fw 不提供聚合程序集、类型转发或旧 Godot 路径回退。升级到破坏性版本时，宿主必须更新 `[use]`、重新执行 `sync` 并修正直接 API 调用。
- 对外发布使用 Semantic Versioning Git tag；破坏兼容性升级 major，向后兼容能力升级 minor，只修复既有行为升级 patch。
- 宿主工程必须通过 submodule commit 锁定精确框架版本，不跟随浮动分支运行或发布。
- 框架升级后必须重新生成并完成 check、build、test；submodule 指针与对应生成产物必须在同一宿主变更中收束。
- 破坏性变更必须在 `CHANGELOG.md` 说明影响和迁移方法，不允许只靠编译错误提示使用者猜测。

### 复用
- 具体玩法留在宿主项目。
- 同一 feature 内先局部实现。
- 同一 mode 复用后再上提到 mode shared。
- 跨 mode 复用后再上提到 scripts shared。
- 只有跨游戏复用能力才能进入 `fw`。
- FWC 实际安装目录中的 `docs` 只描述通用框架；宿主项目文档不得反向覆盖框架文档。宿主的 `docs/fw` 是这些规范的镜像，组件容器本身不产生第二份规范事实源。
