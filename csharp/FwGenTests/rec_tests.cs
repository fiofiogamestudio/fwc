using Fw.Rt.Rec;
using static TestKit;

static class RecTests
{
    internal static TestCase[] Cases =>
    [
        new("rec scenario validates before acquiring input", ValidationBeforeInput),
        new("rec scenario freezes caller data and uses host actions", ScenarioRoundTrip),
        new("rec pause excludes both clock budgets", PauseAndClock),
        new("rec times out waits and stalled initialization", TimeoutAndStall),
        new("rec single writer blocks a concurrent runner", SingleWriter),
        new("rec cancellation and cleanup failure release input", CancellationAndCleanup),
        new("rec action exception produces a failed trace", ActionFailure),
        new("rec cancellation during input acquisition cannot resurrect execution", AcquisitionCancellation),
        new("rec timeline assigns archive sequence independently of simulation tick", TimelineClock),
        new("rec interactive replay observes commands without submitting twice", InteractiveReplay),
        new("rec command replay never injects input", CommandReplay),
        new("rec rejects first command or state divergence", Divergence),
        new("rec timeline capacity and consumer phase boundaries are explicit", TimelineBoundaries),
        new("rec seek requires compatible restored checkpoint", CheckpointSeek),
        new("rec DTOs serialize with field-only JSON", FieldSerialization),
    ];

    private static RecScenario Scenario(params RecStep[] steps) => new() { id = "test", steps = steps };
    private static RecStep Step(string id, string op, string value = "") => new() { id = id, op = op, value = value };

    private static void ValidationBeforeInput()
    {
        var host = new Host();
        var run = new RecScenarioRunner(host);
        var scenario = Scenario(Step("same", "marker", "one"), Step("same", "marker", "two"));
        run.Start(scenario);
        Equal(RecRunStatus.Failed, run.Status, "duplicate ids fail");
        Equal(0, host.Acquisitions, "validation has no input effects");
        scenario.steps[1].id = "two";
        scenario.requires = ["missing"];
        run = new RecScenarioRunner(host);
        run.Start(scenario);
        Equal(RecRunStatus.Failed, run.Status, "missing capability fails");
        Equal(0, host.Acquisitions, "capability probe is read-only");
        scenario.requires = [];
        scenario.steps[0].durationSeconds = double.NaN;
        True(RecScenarioValidation.Validate(scenario).Length > 0, "NaN rejected");
        scenario.steps[0].durationSeconds = 0;
        scenario.steps[0].parameters = [new() { key = "x" }, new() { key = "x" }];
        True(RecScenarioValidation.Validate(scenario).Length > 0, "duplicate parameter rejected");
    }

    private static void ScenarioRoundTrip()
    {
        var host = new Host();
        var action = Step("use", "pointer.click", "original");
        action.parameters = [new() { key = "binding", value = "stable-id" }];
        var scenario = Scenario(action, Step("verify", "assert.state", "after"), Step("out", "marker", "out"));
        var run = new RecScenarioRunner(host);
        run.Start(scenario);
        action.value = "changed";
        action.parameters[0].value = "changed";
        run.CurrentStep!.op = "changed";
        run.Tick(0, 0);
        Equal("original", host.LastStep!.value, "source frozen");
        Equal("stable-id", host.LastStep.parameters[0].value, "parameter frozen");
        Equal(1, host.Actions, "one action begins");
        run.Tick(0.1, 1);
        run.Tick(0.1, 1);
        run.Tick(0.1, 1);
        Equal(RecRunStatus.Succeeded, run.Status, "run succeeded");
        Equal(1, host.Cancellations, "held input cleaned");
        Equal("", host.Owner, "lease released");
        True(run.Trace.Any(item => item.kind == "marker" && item.detail == "out"), "marker recorded");
        run.Trace[0].detail = "changed";
        True(run.Trace[0].detail != "changed", "trace snapshot isolated");
    }

    private static void PauseAndClock()
    {
        var wait = Step("wait", "wait.duration");
        wait.durationSeconds = 1;
        var run = new RecScenarioRunner(new Host());
        run.Start(Scenario(wait));
        run.Tick(0, 0);
        run.Tick(0.25, 1);
        run.Pause();
        run.Tick(10000, 10000);
        Equal(0.25, run.ElapsedSeconds, "paused clock frozen");
        run.Resume();
        run.Tick(0.75, 1000);
        Equal(RecRunStatus.Succeeded, run.Status, "slow offline wall time is permitted with simulation progress");
    }

    private static void TimeoutAndStall()
    {
        var host = new Host { Condition = false };
        var wait = Step("wait", "wait.condition", "ready");
        wait.timeoutSeconds = 1;
        var run = new RecScenarioRunner(host);
        run.Start(Scenario(wait));
        run.Tick(0, 0);
        run.Tick(1.01, 1.01);
        Equal(RecRunStatus.Failed, run.Status, "wait timeout");
        True(run.Error.Contains("timed out"), "timeout diagnosis");
        host = new Host { Preparing = true };
        run = new RecScenarioRunner(host);
        run.Start(Scenario(Step("end", "marker", "out")));
        run.Tick(0, 31);
        Equal(RecRunStatus.Failed, run.Status, "zero-clock init cannot hang forever");
        Equal("", host.Owner, "stalled init released");
    }

    private static void SingleWriter()
    {
        var host = new Host();
        var one = new RecScenarioRunner(host);
        var two = new RecScenarioRunner(host);
        var scenario = Scenario(Step("wait", "wait.condition", "ready"));
        one.Start(scenario);
        string owner = host.Owner;
        two.Start(scenario);
        Equal(RecRunStatus.Failed, two.Status, "second writer rejected");
        Equal(owner, host.Owner, "first writer lease remains");
        Equal(0, host.Cancellations, "failed acquisition must not clear other writer");
        one.Cancel();
        Equal("", host.Owner, "owner can release");
    }

    private static void CancellationAndCleanup()
    {
        var host = new Host { ThrowCleanup = true };
        var run = new RecScenarioRunner(host);
        run.Start(Scenario(Step("action", "pointer.click")));
        run.Tick(0, 0);
        run.Cancel();
        Equal(RecRunStatus.Failed, run.Status, "cleanup failure disclosed");
        Equal("", host.Owner, "release despite cleanup throw");
        run.Dispose();
        Equal(1, host.Cancellations, "terminal cancellation idempotent");
        host = new Host();
        run = new RecScenarioRunner(host);
        run.Traced += item => { if (item.kind == "step.begin") run.Cancel(); };
        run.Start(Scenario(Step("action", "pointer.click")));
        run.Tick(0, 0);
        Equal(RecRunStatus.Cancelled, run.Status, "callback cancellation preserved");
        Equal(0, host.Actions, "no action after cancellation");
    }

    private static void ActionFailure()
    {
        var host = new Host { ThrowAction = true };
        var run = new RecScenarioRunner(host);
        run.Start(Scenario(Step("action", "pointer.click")));
        run.Tick(0, 0);
        Equal(RecRunStatus.Failed, run.Status, "host exception captured");
        True(run.Error.Contains("host action failed"), "real exception retained");
        Equal("", host.Owner, "exception releases writer");
        True(run.Trace.Last().kind == "finished", "failure trace finalized");
    }

    private static void AcquisitionCancellation()
    {
        var host = new Host();
        var run = new RecScenarioRunner(host);
        host.Acquired = run.Cancel;
        run.Start(Scenario(Step("action", "pointer.click")));
        Equal(RecRunStatus.Cancelled, run.Status, "cancel during acquisition preserved");
        Equal("", host.Owner, "late-acquired lease released");
        Equal(0, host.Actions, "cancelled start executes no actions");
        var player = new RecTimelinePlayer(host, Timeline());
        host.Acquired = player.Cancel;
        player.Start();
        Equal(RecRunStatus.Cancelled, player.Status, "timeline acquisition cancellation preserved");
        Equal("", host.Owner, "timeline late-acquired lease released");
    }

    private static RecTimelineFrame Frame(long presentation = 0) => new()
    {
        simulationTick = 8, presentationFrame = presentation, phase = "input", deltaSeconds = 0,
        unscaledDeltaSeconds = 1.0 / 60, stateHash = "after",
        inputs = [new() { sequence = 0, deviceSlot = "pointer:0", type = "press", payloadJson = "{\"x\":0.5}" }],
        commands = [new() { id = "cmd:1", type = "use", status = "accepted", payloadJson = "{}", causeInputSequence = 0 }],
    };
    private static RecTimeline Timeline()
    {
        var recorder = new RecTimelineRecorder("take");
        recorder.Append(Frame());
        return recorder.Complete();
    }

    private static void TimelineClock()
    {
        var recorder = new RecTimelineRecorder("pause");
        var source = Frame();
        recorder.Append(source);
        source.inputs[0].type = "mutated";
        recorder.Append(Frame(1));
        var timeline = recorder.Complete();
        Equal(0L, timeline.frames[0].archiveSequence, "sequence zero");
        Equal(1L, timeline.frames[1].archiveSequence, "sequence advances with paused simulation");
        Equal(8L, timeline.frames[1].simulationTick, "simulation tick does not advance");
        Equal("press", timeline.frames[0].inputs[0].type, "recorded input immutable");
        timeline.frames[0].inputs[0].type = "mutated";
        Equal("press", recorder.Snapshot().frames[0].inputs[0].type, "snapshot immutable");
    }

    private static void InteractiveReplay()
    {
        var host = new Host();
        var timeline = Timeline();
        var player = new RecTimelinePlayer(host, timeline);
        timeline.frames[0].inputs[0].type = "changed";
        player.Start();
        var frame = player.BeginFrame();
        Equal(1, host.Inputs, "input injected once");
        Equal(0, host.Commands, "command not also submitted");
        Equal("press", host.LastInput!.type, "player freezes input timeline");
        player.ObserveCommand(frame.commands[0]);
        player.CompleteFrame("after");
        Equal(RecRunStatus.Succeeded, player.Status, "frame validated");
        Equal("", host.Owner, "playback releases lease");
    }

    private static void CommandReplay()
    {
        var host = new Host();
        var player = new RecTimelinePlayer(host, Timeline(), RecReplayDriver.Command);
        player.Start();
        var frame = player.BeginFrame();
        Equal(0, host.Inputs, "command mode never injects pointer");
        Equal(1, host.Commands, "command submitted once");
        player.ObserveCommand(frame.commands[0]);
        player.CompleteFrame("after");
        Equal(RecRunStatus.Succeeded, player.Status, "command driver verifies result");
    }

    private static void Divergence()
    {
        var host = new Host();
        var player = new RecTimelinePlayer(host, Timeline());
        player.Start();
        var frame = player.BeginFrame();
        frame.commands[0].payloadJson = "{\"wrong\":true}";
        player.ObserveCommand(frame.commands[0]);
        Equal(RecRunStatus.Failed, player.Status, "first divergence stops");
        Equal("", host.Owner, "divergence released writer");
        player = new RecTimelinePlayer(host, Timeline());
        player.Start();
        frame = player.BeginFrame();
        player.ObserveCommand(frame.commands[0]);
        player.CompleteFrame("wrong");
        Equal(RecRunStatus.Failed, player.Status, "state divergence stops");
    }

    private static void TimelineBoundaries()
    {
        var recorder = new RecTimelineRecorder("bounded", capacity: 1);
        recorder.Append(Frame());
        Throws(() => recorder.Append(Frame()), "capacity");
        var player = new RecTimelinePlayer(new Host(), recorder.Complete());
        player.Start();
        player.BeginFrame();
        Throws(() => player.BeginFrame(), "ready");
        player.CompleteFrame("after");
        Equal(RecRunStatus.Failed, player.Status, "missing command cannot be skipped");
        Throws(() => recorder.Append(Frame()), "complete");
        var incomplete = Timeline();
        incomplete.complete = false;
        Throws(() => new RecTimelinePlayer(new Host(), incomplete), "Incomplete");
        incomplete.complete = true;
        incomplete.frames[0].commands[0].status = "cancelled";
        Throws(() => new RecTimelinePlayer(new Host(), incomplete, RecReplayDriver.Command), "input driver");
    }

    private static void CheckpointSeek()
    {
        var timeline = Timeline();
        var logical = new RecCheckpoint { timelineId = "take", stateHash = "start", snapshotJson = "{}" };
        Throws(() => RecSeekPlan.Create(timeline, [logical], 1, true), "compatible");
        var plan = RecSeekPlan.Create(timeline, [logical], 1, false);
        Equal(0L, plan.FirstSequence, "must replay from beginning boundary");
        Equal(1L, plan.TargetSequence, "target is boundary after frame");
        logical.nextArchiveSequence = 1;
        Equal(0L, plan.FirstSequence, "seek plan freezes checkpoint");
        var player = new RecTimelinePlayer(new Host(), timeline);
        Throws(() => player.StartFromCheckpoint(plan.Checkpoint, "wrong", false), "incompatible");
        player.StartFromCheckpoint(plan.Checkpoint, "start", false);
        Equal(RecRunStatus.Running, player.Status, "validated logical resume allowed explicitly");
        player.Cancel();
    }

    private static void FieldSerialization()
    {
        var options = new System.Text.Json.JsonSerializerOptions { IncludeFields = true };
        var original = Scenario(Step("out", "marker", "shot.out"));
        string json = System.Text.Json.JsonSerializer.Serialize(original, options);
        var copy = System.Text.Json.JsonSerializer.Deserialize<RecScenario>(json, options)!;
        Equal("shot.out", copy.steps[0].value, "public field data survives JSON");
        Equal(0, RecScenarioValidation.Validate(copy).Length, "JSON scenario valid");
        True(typeof(RecScenario).IsDefined(typeof(SerializableAttribute), false), "Unity DTO serializable marker");
        True(typeof(RecStep).GetFields().Length > 0 && typeof(RecStep).GetProperties().Length == 0, "step data has fields only");
    }

    private sealed class Host : IRecScenarioHost, IRecTimelineHost
    {
        internal string Owner = "";
        internal int Acquisitions, Cancellations, Actions, Inputs, Commands;
        internal bool Condition = true, Preparing, ThrowCleanup, ThrowAction;
        internal RecStep? LastStep;
        internal RecInputSample? LastInput;
        internal Action? Acquired;
        public bool HasCapability(string capability) => capability != "missing";
        public string ValidateAction(RecStep step) => step.op == "pointer.click" ? "" : "unsupported";
        public bool TryAcquireInput(string owner)
        {
            if (Owner != "") return false;
            Owner = owner;
            Acquisitions++;
            Acquired?.Invoke();
            return true;
        }
        public void ReleaseInput(string owner) { if (Owner != owner) throw new InvalidOperationException("wrong lease"); Owner = ""; }
        public RecActionResult BeginInitialState(string json) => Preparing ? RecActionResult.Running() : RecActionResult.Succeeded();
        public RecActionResult PollInitialState() => Preparing ? RecActionResult.Running() : RecActionResult.Succeeded();
        public RecActionResult BeginAction(RecStep step)
        {
            if (ThrowAction) throw new InvalidOperationException("host action failed");
            Actions++;
            LastStep = step;
            return RecActionResult.Running();
        }
        public RecActionResult PollAction(RecStep step, double elapsedSeconds) => RecActionResult.Succeeded();
        public void CancelAction() { Cancellations++; if (ThrowCleanup) throw new InvalidOperationException("cleanup failed"); }
        public bool EvaluateCondition(string condition, RecParameter[] parameters) => Condition;
        public string GetStateHash() => "after";
        public void InjectInput(RecInputSample input) { Inputs++; LastInput = input; }
        public void SubmitCommand(RecCommandObservation command) { Commands++; }
        public void CancelInput() => CancelAction();
    }
}
