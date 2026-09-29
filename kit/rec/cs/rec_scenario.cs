using System;
using System.Collections.Generic;

namespace Fw.Rt.Rec;

[Serializable]
public sealed class RecParameter
{
    public string key = "";
    public string value = "";
}

[Serializable]
public sealed class RecStep
{
    public string id = "";
    public string op = "";
    public string target = "";
    public string to = "";
    public string value = "";
    public double durationSeconds;
    public double timeoutSeconds = 30;
    public RecParameter[] parameters = Array.Empty<RecParameter>();
}

[Serializable]
public sealed class RecScenario
{
    public int version = 1;
    public string id = "";
    public string title = "";
    public string initialStateJson = "";
    public string[] requires = Array.Empty<string>();
    public RecStep[] steps = Array.Empty<RecStep>();
    public double initialStateTimeoutSeconds = 30;
    public double maxDurationSeconds = 300;
    public double stallTimeoutSeconds = 30;
}

public enum RecActionStatus { Running, Succeeded, Failed }
public enum RecRunStatus { Idle, Preparing, Running, Paused, Succeeded, Failed, Cancelled }

public readonly struct RecActionResult
{
    public RecActionStatus Status { get; }
    public string Error { get; }
    private RecActionResult(RecActionStatus status, string error)
    {
        Status = status;
        Error = error;
    }
    public static RecActionResult Running() => new RecActionResult(RecActionStatus.Running, "");
    public static RecActionResult Succeeded() => new RecActionResult(RecActionStatus.Succeeded, "");
    public static RecActionResult Failed(string error) => new RecActionResult(RecActionStatus.Failed, error ?? "Action failed.");
}

public interface IRecInputOwner
{
    bool TryAcquireInput(string owner);
    void ReleaseInput(string owner);
}

/// <summary>All methods run on the host game thread. Actions use the normal input route.</summary>
public interface IRecScenarioHost : IRecInputOwner
{
    bool HasCapability(string capability);
    string ValidateAction(RecStep step);
    RecActionResult BeginInitialState(string initialStateJson);
    RecActionResult PollInitialState();
    RecActionResult BeginAction(RecStep step);
    RecActionResult PollAction(RecStep step, double elapsedSeconds);
    void CancelAction();
    bool EvaluateCondition(string condition, RecParameter[] parameters);
    string GetStateHash();
}

[Serializable]
public sealed class RecTraceEvent
{
    public long sequence;
    public string kind = "";
    public string stepId = "";
    public double timeSeconds;
    public string detail = "";
}

public static class RecScenarioValidation
{
    public const int CurrentVersion = 1;
    public const int MaxSteps = 10000;
    public const int MaxTextLength = 1024 * 1024;

    public static string[] Validate(RecScenario scenario)
    {
        var errors = new List<string>();
        if (scenario == null) return new[] { "Scenario is required." };
        if (scenario.version != CurrentVersion) errors.Add("Unsupported scenario version.");
        Text(errors, scenario.id, "Scenario id", true);
        Text(errors, scenario.title, "Scenario title", false);
        Text(errors, scenario.initialStateJson, "Initial state", false);
        Positive(errors, scenario.initialStateTimeoutSeconds, "Initial state timeout");
        Positive(errors, scenario.maxDurationSeconds, "Maximum duration");
        Positive(errors, scenario.stallTimeoutSeconds, "Stall timeout");
        var requirements = new HashSet<string>(StringComparer.Ordinal);
        if (scenario.requires == null || scenario.requires.Length > 256) errors.Add("Invalid capability list.");
        else foreach (string requirement in scenario.requires)
        {
            Text(errors, requirement, "Capability", true);
            if (requirement != null && !requirements.Add(requirement)) errors.Add("Duplicate capability: " + requirement);
        }
        if (scenario.steps == null || scenario.steps.Length == 0 || scenario.steps.Length > MaxSteps)
        {
            errors.Add("Scenario must have 1 to 10000 steps.");
            return errors.ToArray();
        }
        var ids = new HashSet<string>(StringComparer.Ordinal);
        foreach (RecStep step in scenario.steps)
        {
            if (step == null) { errors.Add("Null step."); continue; }
            Text(errors, step.id, "Step id", true);
            Text(errors, step.op, "Step operation", true);
            Text(errors, step.target, "Step target", false);
            Text(errors, step.to, "Step destination", false);
            Text(errors, step.value, "Step value", false);
            if (step.id != null && !ids.Add(step.id)) errors.Add("Duplicate step id: " + step.id);
            Positive(errors, step.timeoutSeconds, "Step timeout: " + step.id);
            if (!Finite(step.durationSeconds) || step.durationSeconds < 0) errors.Add("Invalid step duration: " + step.id);
            if (step.durationSeconds > step.timeoutSeconds) errors.Add("Duration exceeds timeout: " + step.id);
            if ((step.op == "wait.condition" || step.op == "assert.condition" || step.op == "assert.state" || step.op == "marker")
                && string.IsNullOrWhiteSpace(step.value)) errors.Add("Operation requires a value: " + step.id);
            if (step.parameters == null || step.parameters.Length > 256) errors.Add("Invalid parameters: " + step.id);
            else
            {
                var keys = new HashSet<string>(StringComparer.Ordinal);
                foreach (RecParameter parameter in step.parameters)
                {
                    if (parameter == null) { errors.Add("Null parameter: " + step.id); continue; }
                    Text(errors, parameter.key, "Parameter key", true);
                    Text(errors, parameter.value, "Parameter value", false);
                    if (parameter.key != null && !keys.Add(parameter.key)) errors.Add("Duplicate parameter: " + parameter.key);
                }
            }
        }
        return errors.ToArray();
    }

    public static bool IsBuiltIn(string operation) => operation == "wait.duration" || operation == "wait.condition"
        || operation == "assert.condition" || operation == "assert.state" || operation == "marker";

    internal static bool Finite(double value) => !double.IsNaN(value) && !double.IsInfinity(value);
    private static void Positive(List<string> errors, double value, string label)
    {
        if (!Finite(value) || value <= 0) errors.Add(label + " must be finite and positive.");
    }
    private static void Text(List<string> errors, string? value, string label, bool required)
    {
        if (value == null || value.Length > MaxTextLength || (required && string.IsNullOrWhiteSpace(value)))
            errors.Add(label + " is invalid.");
    }

    internal static RecStep Copy(RecStep source)
    {
        var parameters = new RecParameter[source.parameters.Length];
        for (int i = 0; i < parameters.Length; i++)
            parameters[i] = new RecParameter { key = source.parameters[i].key, value = source.parameters[i].value };
        return new RecStep { id = source.id, op = source.op, target = source.target, to = source.to,
            value = source.value, durationSeconds = source.durationSeconds, timeoutSeconds = source.timeoutSeconds, parameters = parameters };
    }
    internal static RecScenario Copy(RecScenario source)
    {
        var steps = new RecStep[source.steps.Length];
        for (int i = 0; i < steps.Length; i++) steps[i] = Copy(source.steps[i]);
        return new RecScenario { version = source.version, id = source.id, title = source.title,
            initialStateJson = source.initialStateJson, requires = (string[])source.requires.Clone(), steps = steps,
            initialStateTimeoutSeconds = source.initialStateTimeoutSeconds, maxDurationSeconds = source.maxDurationSeconds,
            stallTimeoutSeconds = source.stallTimeoutSeconds };
    }
}

/// <summary>Single-use, externally clocked scenario run. Pause also requires the host to pause its game clock.</summary>
public sealed class RecScenarioRunner : IDisposable
{
    private readonly IRecScenarioHost _host;
    private readonly List<RecTraceEvent> _trace = new List<RecTraceEvent>();
    private readonly string _owner = "rec.scenario/" + Guid.NewGuid().ToString("N");
    private RecScenario? _scenario;
    private bool _ownsInput;
    private bool _insideCall;
    private bool _stepStarted;
    private RecRunStatus _resumeStatus;
    private double _stepElapsed;
    private double _stallElapsed;

    public RecScenarioRunner(IRecScenarioHost host) { _host = host ?? throw new ArgumentNullException(nameof(host)); }
    public RecRunStatus Status { get; private set; } = RecRunStatus.Idle;
    public int StepIndex { get; private set; }
    public double ElapsedSeconds { get; private set; }
    public string Error { get; private set; } = "";
    public RecStep? CurrentStep => _scenario != null && StepIndex < _scenario.steps.Length ? RecScenarioValidation.Copy(_scenario.steps[StepIndex]) : null;
    public IReadOnlyList<RecTraceEvent> Trace
    {
        get
        {
            var result = new RecTraceEvent[_trace.Count];
            for (int i = 0; i < result.Length; i++) result[i] = CopyTrace(_trace[i]);
            return result;
        }
    }
    public event Action<RecTraceEvent>? Traced;

    public void Start(RecScenario scenario)
    {
        if (Status != RecRunStatus.Idle) throw new InvalidOperationException("A scenario runner is single-use.");
        Enter();
        try
        {
            string[] errors = RecScenarioValidation.Validate(scenario);
            if (errors.Length != 0) { Finish(RecRunStatus.Failed, string.Join(" ", errors)); return; }
            _scenario = RecScenarioValidation.Copy(scenario);
            foreach (string capability in _scenario.requires)
            {
                bool supported = _host.HasCapability(capability);
                if (IsTerminal(Status)) return;
                if (!supported) { Finish(RecRunStatus.Failed, "Missing capability: " + capability); return; }
            }
            foreach (RecStep step in _scenario.steps)
                if (!RecScenarioValidation.IsBuiltIn(step.op))
                {
                    string error = _host.ValidateAction(RecScenarioValidation.Copy(step));
                    if (IsTerminal(Status)) return;
                    if (!string.IsNullOrEmpty(error)) { Finish(RecRunStatus.Failed, "Invalid action " + step.id + ": " + error); return; }
                }
            if (!_host.TryAcquireInput(_owner)) { Finish(RecRunStatus.Failed, "Input is owned by another session."); return; }
            _ownsInput = true;
            if (IsTerminal(Status)) { ReleaseLease(); return; }
            Status = RecRunStatus.Preparing;
            Emit("preparing", "");
            if (Status != RecRunStatus.Preparing) return;
            ApplyPreparation(_host.BeginInitialState(_scenario.initialStateJson));
        }
        catch (Exception exception) { Finish(RecRunStatus.Failed, exception.Message); }
        finally { _insideCall = false; }
    }

    /// <summary>Call at one declared host consumption boundary. Does not advance the host simulation.</summary>
    public void Tick(double deltaSeconds, double wallDeltaSeconds)
    {
        if (!RecScenarioValidation.Finite(deltaSeconds) || deltaSeconds < 0 || !RecScenarioValidation.Finite(wallDeltaSeconds) || wallDeltaSeconds < 0)
            throw new ArgumentOutOfRangeException(nameof(deltaSeconds), "Clock deltas must be finite and nonnegative.");
        if (Status != RecRunStatus.Preparing && Status != RecRunStatus.Running) return;
        Enter();
        try
        {
            ElapsedSeconds += deltaSeconds;
            _stepElapsed += deltaSeconds;
            _stallElapsed = deltaSeconds > 0 ? 0 : _stallElapsed + wallDeltaSeconds;
            if (!RecScenarioValidation.Finite(ElapsedSeconds) || ElapsedSeconds > _scenario!.maxDurationSeconds)
            { Finish(RecRunStatus.Failed, "Maximum session duration exceeded."); return; }
            if (_stallElapsed > _scenario.stallTimeoutSeconds)
            { Finish(RecRunStatus.Failed, "Session clock stalled."); return; }
            if (Status == RecRunStatus.Preparing)
            {
                if (_stepElapsed > _scenario.initialStateTimeoutSeconds) Finish(RecRunStatus.Failed, "Initial state timed out.");
                else ApplyPreparation(_host.PollInitialState());
                return;
            }
            RecStep step = _scenario.steps[StepIndex];
            if (!_stepStarted)
            {
                // The delta belongs to the interval before this step began, not its duration.
                _stepElapsed = 0;
                _stepStarted = true;
                Emit("step.begin", step.op);
                if (Status != RecRunStatus.Running) return;
                ApplyStep(RecScenarioValidation.IsBuiltIn(step.op) ? EvaluateBuiltIn(step) : _host.BeginAction(RecScenarioValidation.Copy(step)));
            }
            else if (_stepElapsed > step.timeoutSeconds) Finish(RecRunStatus.Failed, "Step timed out: " + step.id);
            else ApplyStep(RecScenarioValidation.IsBuiltIn(step.op) ? EvaluateBuiltIn(step) : _host.PollAction(RecScenarioValidation.Copy(step), _stepElapsed));
        }
        catch (Exception exception) { Finish(RecRunStatus.Failed, exception.Message); }
        finally { _insideCall = false; }
    }

    public void Pause()
    {
        if (Status != RecRunStatus.Preparing && Status != RecRunStatus.Running) return;
        _resumeStatus = Status;
        Status = RecRunStatus.Paused;
        Emit("paused", "");
    }
    public void Resume()
    {
        if (Status != RecRunStatus.Paused) return;
        Status = _resumeStatus;
        Emit("resumed", "");
    }
    public void Cancel()
    {
        if (!IsTerminal(Status)) Finish(RecRunStatus.Cancelled, "Cancelled.");
    }
    public void Dispose() => Cancel();

    private void Enter()
    {
        if (_insideCall) throw new InvalidOperationException("Scenario execution cannot be reentered.");
        _insideCall = true;
    }
    private void ApplyPreparation(RecActionResult result)
    {
        if (Status != RecRunStatus.Preparing) return;
        if (result.Status == RecActionStatus.Failed) Finish(RecRunStatus.Failed, result.Error);
        else if (result.Status == RecActionStatus.Succeeded)
        {
            Status = RecRunStatus.Running;
            _stepElapsed = 0;
            Emit("ready", "");
        }
    }
    private RecActionResult EvaluateBuiltIn(RecStep step)
    {
        switch (step.op)
        {
            case "wait.duration": return _stepElapsed >= step.durationSeconds ? RecActionResult.Succeeded() : RecActionResult.Running();
            case "wait.condition": return _host.EvaluateCondition(step.value, RecScenarioValidation.Copy(step).parameters) ? RecActionResult.Succeeded() : RecActionResult.Running();
            case "assert.condition": return _host.EvaluateCondition(step.value, RecScenarioValidation.Copy(step).parameters) ? RecActionResult.Succeeded() : RecActionResult.Failed("Condition failed: " + step.value);
            case "assert.state": return string.Equals(_host.GetStateHash(), step.value, StringComparison.Ordinal) ? RecActionResult.Succeeded() : RecActionResult.Failed("State hash mismatch.");
            case "marker": Emit("marker", step.value); return RecActionResult.Succeeded();
            default: return RecActionResult.Failed("Unknown built-in operation.");
        }
    }
    private void ApplyStep(RecActionResult result)
    {
        if (Status != RecRunStatus.Running) return;
        if (result.Status == RecActionStatus.Failed) Finish(RecRunStatus.Failed, result.Error);
        else if (result.Status == RecActionStatus.Succeeded)
        {
            Emit("step.end", "");
            if (Status != RecRunStatus.Running) return;
            StepIndex++;
            _stepStarted = false;
            _stepElapsed = 0;
            if (StepIndex == _scenario!.steps.Length) Finish(RecRunStatus.Succeeded, "");
        }
    }
    private void Finish(RecRunStatus status, string error)
    {
        if (IsTerminal(Status)) return;
        Status = status;
        Error = error ?? "";
        ReleaseLease();
        Emit("finished", Status + (Error.Length == 0 ? "" : ": " + Error));
    }
    private void ReleaseLease()
    {
        if (_ownsInput)
        {
            // Release is attempted even when gesture cleanup throws.
            try { _host.CancelAction(); }
            catch (Exception exception) { Status = RecRunStatus.Failed; Error += " Cleanup: " + exception.Message; }
            finally
            {
                _ownsInput = false;
                try { _host.ReleaseInput(_owner); }
                catch (Exception exception) { Status = RecRunStatus.Failed; Error += " Release: " + exception.Message; }
            }
        }
    }
    private void Emit(string kind, string detail)
    {
        if (_trace.Count >= 40032)
        {
            if (!IsTerminal(Status)) Finish(RecRunStatus.Failed, "Trace capacity exhausted.");
            return;
        }
        var entry = new RecTraceEvent { sequence = _trace.Count, kind = kind, stepId = CurrentStep?.id ?? "",
            timeSeconds = ElapsedSeconds, detail = detail };
        // At most two records per bounded step plus lifecycle/markers; user pause spam is capped.
        _trace.Add(entry);
        try { Traced?.Invoke(CopyTrace(entry)); }
        catch (Exception exception)
        {
            if (!IsTerminal(Status)) Finish(RecRunStatus.Failed, "Trace observer failed: " + exception.Message);
        }
    }
    private static RecTraceEvent CopyTrace(RecTraceEvent entry) => new RecTraceEvent
        { sequence = entry.sequence, kind = entry.kind, stepId = entry.stepId, timeSeconds = entry.timeSeconds, detail = entry.detail };
    private static bool IsTerminal(RecRunStatus status) => status == RecRunStatus.Succeeded || status == RecRunStatus.Failed || status == RecRunStatus.Cancelled;
}
