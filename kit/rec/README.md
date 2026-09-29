# Rec

`Fw.Rec` contains the existing `Fw.Rt.Archives.FrameArchive` storage API and the
engine-independent `Fw.Rt.Rec` scenario/timeline runtime. Neither knows game
objects, scenes, video codecs, networking, AI, Lua, or an editor.

`rec_scenario.cs` and `rec_timeline.cs` use .NET Standard 2.1 APIs and explicit
usings. DTOs are `[Serializable]` classes with public fields for Unity
`JsonUtility` and other field serializers. The framework project remains
`net8.0`; source portability does not make the complete `Fw.Rec`/`FrameArchive`
assembly Unity compatible. Engine adapters remain outside `kit/rec/cs`.

## Scenario v1

`RecScenario` has `version`, `id`, `title`, opaque `initialStateJson`, `requires`,
`steps`, `initialStateTimeoutSeconds`, `maxDurationSeconds`, `stallTimeoutSeconds`.
`RecStep` has `id`, `op`, `target`, `to`, `value`, `durationSeconds`,
`timeoutSeconds`, and `parameters` (`{key,value}` pairs). JSON authors must write
positive budgets explicitly; serializers need not run field initializers. All
durations are finite seconds. IDs and parameter keys are unique in their scopes.

| Built-in operation | Data |
| --- | --- |
| `wait.duration` | `durationSeconds`; host world continues advancing |
| `wait.condition` | Host condition ID in `value`, host-defined parameters |
| `assert.condition` | Same query, with immediate failure |
| `assert.state` | Expected canonical state hash in `value` |
| `marker` | Marker ID in `value`, emitted in trace |

Other operations must pass host `ValidateAction` before acquiring input. They
never fall back from input to a gameplay command. Bind stable target identities
at action start; match command/fence observations against that binding, not a
selector rerun after a target is consumed.

`IRecScenarioHost` supplies capability probes, input ownership, asynchronous
initial-state preparation, begin/poll/cancel actions, conditions and state hashes.
`RecScenarioRunner.Start` freezes a defensive copy. The runner is single-use,
single-threaded and externally clocked; recursive execution is rejected.

Call `Tick(sessionDeltaSeconds, wallDeltaSeconds)` once per host consumption
boundary. It begins at most one step per call, preventing distinct input changes
from collapsing into one frame. The first delta precedes step begin and is not
counted as that step's duration. Initial-state, step and session budgets use
session time. The stall watchdog counts wall time only when session time stops,
allowing slow offline renders that continue advancing logical time.

`Pause` freezes runner budgets and retains its lease/action; the host must also
pause the actual simulation, presentation and relevant audio clocks. Success,
failure and cancellation clean gestures and release input, even if cleanup
throws. Hosts must honor lease IDs, block real gameplay input during playback,
and keep an independent stop route. Bounded trace snapshots are copied on read;
observer failure or trace exhaustion fails explicitly.

## Timeline

`RecTimelineRecorder` appends copied `RecTimelineFrame` data within a capacity
(default 36000 consumption boundaries). Each frame describes one phase,
simulation tick, presentation frame, scaled/unscaled deltas, input samples,
command observations and optional canonical state hash. Archive sequence always
increases independently from zero, including while simulation is paused.

Inputs contain ordered sequence local to their boundary, stable device slot,
type and opaque payload JSON. Commands contain ID/type/status/canonical payload
and optional `causeArchiveSequence/causeInputSequence`. Canonical JSON equality
is a host contract, not inferred by a JSON library. Accepted, rejected,
cancelled and completed observations are distinct.

`Snapshot` is incomplete; `Complete` seals a normal end or user-stopped segment.
Players reject incomplete recordings: inspect/recover and explicitly derive a
new complete segment first. Hosts may serialize frames into `FrameArchive`
using archive sequence as its key, keeping its existing byte/recovery limits.
The recorder itself is bounded memory and does not silently persist to disk.

After restoring initial state, call player `Start`, then per boundary:

1. `BeginFrame` injects only that phase's input and returns its clock data.
2. The host advances the actual phase and reports `ObserveCommand` in order.
3. `CompleteFrame(actualStateHash)` verifies commands and nonempty state hashes.

The first missing, extra, changed or reordered command or hash fails. Input
mode never submits the Command track. Command mode never injects Input; it
submits accepted commands and observes lifecycle records. It rejects logs with
rejected/cancelled interactions, whose input causes cannot be reconstructed.
That mode is logical reexecution and requires host correlation IDs, not visual
fidelity. Never batch historical phases into one update or skip simulation.

## Checkpoints

`RecCheckpoint` contains timeline identity, next archive sequence, opaque
snapshot JSON, expected state hash, and explicitly declared presentation
restorability. `IRecSnapshotHost` captures/restores actual host state.
`RecSeekPlan.Create` selects a compatible checkpoint before the target boundary
and identifies the interval still requiring faithful reexecution.
`StartFromCheckpoint` checks identity, restored hash and requested presentation
support before acquiring input.

The host owns random streams, entity IDs, pending work, version/content checks
and all claimed presentation state. Logical-only checkpoints require explicitly
disabling presentation requirements. No API automatically rebuilds scenes or
promises arbitrary-frame visual seek from an ordinary save.

## Scope

`FwGenTests` covers validation, copying, single writer, clock/pause/timeout,
cleanup, paused-tick archives, driver separation, divergence and checkpoint
selection. Field-only JSON tests do not replace actual Unity serializer/AOT
tests. Unity adapters are compiled in engine hosts, outside `Fw.Rec`.

The current Unity adapter targets legacy UGUI pointer input and explicitly
sampled keys, not IME, text entry, multitouch or the new Input System. Raw replay
setters preserve simultaneous down/up edges independently of held state.
Cancellation sends pointer-up/end-drag without click/drop, deactivates the
owned module and restores its previous override. Legacy UGUI's protected
pointer dictionary is accessed by a checked field lookup; unsupported or
stripped metadata refuses acquisition. This requires engine/version and AOT
validation rather than claiming all Unity targets work automatically.

`RecUnityClock` supplies an exclusive, explicit script clock in the Unity adapter.
`Begin(owner, scaledDelta, unscaledDelta, time = 0, unscaledTime = 0)` establishes
the epoch; `Advance` consumes one boundary and accumulates both clocks; `Release`
restores live Unity time. Validate and store the actual consumed deltas. Rebuild
initial state under the same epoch, and drive script consumers through these
properties during both recording and replay. `Time.captureFramerate` alone does
not fix Unity's unscaled wall delta. Native Animator, physics, particles and DSP
are separate clock consumers: this adapter does not silently control them or
claim pixel/audio determinism. Cleanup and domain reload release ownership.

Godot C#/pure GD integration remain separate capabilities; pure GD Kit selection
is unchanged. This runtime does not provide rendering, audio, encoding, a disk
codec for these DTOs, external-response recording, or a persistent capture job
queue. Host capture success must be verified independently of runner success.
