using System;
using System.Collections.Generic;

namespace Fw.Rt.Rec;

[Serializable]
public sealed class RecInputSample
{
    public long sequence;
    public string deviceSlot = "";
    public string type = "";
    public string payloadJson = "";
}

[Serializable]
public sealed class RecCommandObservation
{
    public string id = "";
    public string type = "";
    public string status = "";
    public string payloadJson = "";
    public long causeInputSequence = -1;
    public long causeArchiveSequence = -1;
}

/// <summary>One actual host consumption boundary, even while simulationTick stays paused.</summary>
[Serializable]
public sealed class RecTimelineFrame
{
    public long archiveSequence;
    public long simulationTick;
    public long presentationFrame;
    public string phase = "";
    public double deltaSeconds;
    public double unscaledDeltaSeconds;
    public RecInputSample[] inputs = Array.Empty<RecInputSample>();
    public RecCommandObservation[] commands = Array.Empty<RecCommandObservation>();
    public string stateHash = "";
}

[Serializable]
public sealed class RecTimeline
{
    public int version = 1;
    public string id = "";
    public string initialStateJson = "";
    public string[] requires = Array.Empty<string>();
    public bool complete;
    public RecTimelineFrame[] frames = Array.Empty<RecTimelineFrame>();
}

public enum RecReplayDriver { Input, Command }

public interface IRecTimelineHost : IRecInputOwner
{
    bool HasCapability(string capability);
    void InjectInput(RecInputSample input);
    void SubmitCommand(RecCommandObservation command);
    void CancelInput();
}

[Serializable]
public sealed class RecCheckpoint
{
    public int version = 1;
    public string timelineId = "";
    public long nextArchiveSequence;
    public string snapshotJson = "";
    public string stateHash = "";
    public bool presentationRestorable;
}

public interface IRecSnapshotHost
{
    RecCheckpoint CaptureCheckpoint(string timelineId, long nextArchiveSequence);
    RecActionResult BeginRestore(RecCheckpoint checkpoint);
    RecActionResult PollRestore();
}

/// <summary>Restore this checkpoint, then reexecute [FirstSequence, TargetSequence) at original clock deltas.</summary>
public sealed class RecSeekPlan
{
    private readonly RecCheckpoint _checkpoint;
    public RecCheckpoint Checkpoint => RecTimelineData.Copy(_checkpoint);
    public long FirstSequence => _checkpoint.nextArchiveSequence;
    public long TargetSequence { get; }
    private RecSeekPlan(RecCheckpoint checkpoint, long target)
    {
        _checkpoint = RecTimelineData.Copy(checkpoint);
        TargetSequence = target;
    }

    public static RecSeekPlan Create(RecTimeline timeline, RecCheckpoint[] checkpoints, long targetSequence, bool requirePresentation)
    {
        RecTimelineData.RequireValid(timeline);
        if (checkpoints == null) throw new ArgumentNullException(nameof(checkpoints));
        if (targetSequence < 0 || targetSequence > timeline.frames.Length) throw new ArgumentOutOfRangeException(nameof(targetSequence));
        RecCheckpoint? selected = null;
        foreach (RecCheckpoint checkpoint in checkpoints)
        {
            if (checkpoint == null || checkpoint.version != 1 || checkpoint.timelineId != timeline.id
                || checkpoint.nextArchiveSequence < 0 || checkpoint.nextArchiveSequence > targetSequence
                || string.IsNullOrWhiteSpace(checkpoint.stateHash) || checkpoint.snapshotJson == null
                || (requirePresentation && !checkpoint.presentationRestorable)) continue;
            if (selected == null || checkpoint.nextArchiveSequence > selected.nextArchiveSequence) selected = checkpoint;
        }
        if (selected == null) throw new InvalidOperationException("No compatible checkpoint before the requested boundary.");
        return new RecSeekPlan(selected, targetSequence);
    }
}

/// <summary>Bounded in-memory recorder; Snapshot returns defensive copies for host persistence.</summary>
public sealed class RecTimelineRecorder
{
    private readonly RecTimeline _header;
    private readonly int _capacity;
    private readonly List<RecTimelineFrame> _frames = new List<RecTimelineFrame>();
    private bool _complete;
    public RecTimelineRecorder(string id, string initialStateJson = "", int capacity = 36000, string[]? requires = null)
    {
        if (string.IsNullOrWhiteSpace(id)) throw new ArgumentException("Timeline id is required.", nameof(id));
        if (capacity <= 0) throw new ArgumentOutOfRangeException(nameof(capacity));
        _capacity = capacity;
        _header = new RecTimeline { id = id, initialStateJson = initialStateJson ?? "", requires = requires == null ? Array.Empty<string>() : (string[])requires.Clone() };
        RecTimelineData.RequireValid(_header);
    }
    public int Count => _frames.Count;
    public bool IsComplete => _complete;
    public void Append(RecTimelineFrame frame)
    {
        if (_complete) throw new InvalidOperationException("Recording is already complete.");
        if (_frames.Count == _capacity) throw new InvalidOperationException("Timeline capacity exhausted.");
        if (frame == null) throw new ArgumentNullException(nameof(frame));
        RecTimelineData.ValidateFrame(frame);
        RecTimelineFrame copy = RecTimelineData.Copy(frame);
        copy.archiveSequence = _frames.Count;
        if (_frames.Count > 0)
        {
            RecTimelineFrame previous = _frames[_frames.Count - 1];
            if (copy.simulationTick < previous.simulationTick || copy.presentationFrame < previous.presentationFrame)
                throw new ArgumentException("Timeline clocks cannot move backwards.", nameof(frame));
        }
        _frames.Add(copy);
    }
    public RecTimeline Snapshot()
    {
        var frames = new RecTimelineFrame[_frames.Count];
        for (int i = 0; i < frames.Length; i++) frames[i] = RecTimelineData.Copy(_frames[i]);
        return new RecTimeline { id = _header.id, initialStateJson = _header.initialStateJson,
            requires = (string[])_header.requires.Clone(), complete = _complete, frames = frames };
    }
    public RecTimeline Complete() { _complete = true; return Snapshot(); }
}

/// <summary>
/// Caller restores initial state before Start, then calls BeginFrame, advances exactly the returned
/// host phase/deltas, reports actual commands, and calls CompleteFrame. Never skips or batches frames.
/// </summary>
public sealed class RecTimelinePlayer : IDisposable
{
    private readonly IRecTimelineHost _host;
    private readonly RecTimeline _timeline;
    private readonly RecReplayDriver _driver;
    private readonly string _owner = "rec.timeline/" + Guid.NewGuid().ToString("N");
    private bool _ownsInput;
    private bool _frameOpen;
    private bool _dispatching;
    private int _observed;
    public RecTimelinePlayer(IRecTimelineHost host, RecTimeline timeline, RecReplayDriver driver = RecReplayDriver.Input)
    {
        _host = host ?? throw new ArgumentNullException(nameof(host));
        RecTimelineData.RequireValid(timeline);
        if (!timeline.complete) throw new ArgumentException("Incomplete recordings must first be explicitly derived into a complete segment.", nameof(timeline));
        if (driver != RecReplayDriver.Input && driver != RecReplayDriver.Command) throw new ArgumentOutOfRangeException(nameof(driver));
        if (driver == RecReplayDriver.Command)
            foreach (RecTimelineFrame frame in timeline.frames)
                foreach (RecCommandObservation command in frame.commands)
                    if (command.status == "rejected" || command.status == "cancelled")
                        throw new ArgumentException("Command replay cannot reconstruct rejected or cancelled interactions; use the input driver.", nameof(timeline));
        _timeline = RecTimelineData.Copy(timeline);
        _driver = driver;
    }
    public RecRunStatus Status { get; private set; } = RecRunStatus.Idle;
    public long NextArchiveSequence { get; private set; }
    public string Error { get; private set; } = "";
    public RecTimelineFrame? CurrentFrame => NextArchiveSequence < _timeline.frames.Length ? RecTimelineData.Copy(_timeline.frames[(int)NextArchiveSequence]) : null;

    public void Start() => StartAt(0);
    public void StartFromCheckpoint(RecCheckpoint checkpoint, string restoredStateHash, bool requirePresentation = true)
    {
        if (checkpoint == null || checkpoint.version != 1 || checkpoint.timelineId != _timeline.id
            || string.IsNullOrWhiteSpace(checkpoint.stateHash) || checkpoint.stateHash != restoredStateHash
            || (requirePresentation && !checkpoint.presentationRestorable))
            throw new ArgumentException("Checkpoint identity, state or presentation capability is incompatible.", nameof(checkpoint));
        StartAt(checkpoint.nextArchiveSequence);
    }
    private void StartAt(long sequence)
    {
        if (Status != RecRunStatus.Idle) throw new InvalidOperationException("A timeline player is single-use.");
        if (sequence < 0 || sequence > _timeline.frames.Length) throw new ArgumentOutOfRangeException(nameof(sequence));
        Status = RecRunStatus.Preparing;
        try
        {
            foreach (string capability in _timeline.requires)
            {
                bool supported = _host.HasCapability(capability);
                if (Status != RecRunStatus.Preparing) return;
                if (!supported) { Finish(RecRunStatus.Failed, "Missing capability: " + capability); return; }
            }
            if (!_host.TryAcquireInput(_owner)) { Finish(RecRunStatus.Failed, "Input is owned by another session."); return; }
            _ownsInput = true;
            if (Status != RecRunStatus.Preparing) { ReleaseLease(); return; }
            NextArchiveSequence = sequence;
            Status = RecRunStatus.Running;
            if (sequence == _timeline.frames.Length) Finish(RecRunStatus.Succeeded, "");
        }
        catch (Exception exception) { Finish(RecRunStatus.Failed, exception.Message); }
    }
    public RecTimelineFrame BeginFrame()
    {
        if (Status != RecRunStatus.Running || _frameOpen || _dispatching) throw new InvalidOperationException("Player is not ready for a new frame.");
        RecTimelineFrame frame = _timeline.frames[(int)NextArchiveSequence];
        _frameOpen = true;
        _observed = 0;
        _dispatching = true;
        try
        {
            if (_driver == RecReplayDriver.Input)
            {
                foreach (RecInputSample input in frame.inputs)
                {
                    _host.InjectInput(RecTimelineData.Copy(input));
                    if (Status != RecRunStatus.Running) break;
                }
            }
            else
            {
                foreach (RecCommandObservation command in frame.commands)
                {
                    // Only accepted records are commands to execute; rejection/cancellation are observations.
                    if (command.status == "accepted") _host.SubmitCommand(RecTimelineData.Copy(command));
                    if (Status != RecRunStatus.Running) break;
                }
            }
        }
        catch (Exception exception) { Finish(RecRunStatus.Failed, exception.Message); }
        finally { _dispatching = false; }
        return RecTimelineData.Copy(frame);
    }
    public void ObserveCommand(RecCommandObservation actual)
    {
        if (Status != RecRunStatus.Running || !_frameOpen) throw new InvalidOperationException("Commands require an open replay frame.");
        RecCommandObservation[] expected = _timeline.frames[(int)NextArchiveSequence].commands;
        if (actual == null || _observed >= expected.Length || !RecTimelineData.Same(expected[_observed], actual))
        { Finish(RecRunStatus.Failed, "Command divergence at archive sequence " + NextArchiveSequence + ", observation " + _observed + "."); return; }
        _observed++;
    }
    public void CompleteFrame(string actualStateHash)
    {
        if (Status != RecRunStatus.Running || !_frameOpen || _dispatching) throw new InvalidOperationException("No completed host frame is awaiting verification.");
        RecTimelineFrame frame = _timeline.frames[(int)NextArchiveSequence];
        if (_observed != frame.commands.Length) { Finish(RecRunStatus.Failed, "Missing command observation at archive sequence " + NextArchiveSequence + "."); return; }
        if (frame.stateHash.Length > 0 && frame.stateHash != actualStateHash) { Finish(RecRunStatus.Failed, "State hash divergence at archive sequence " + NextArchiveSequence + "."); return; }
        _frameOpen = false;
        NextArchiveSequence++;
        if (NextArchiveSequence == _timeline.frames.Length) Finish(RecRunStatus.Succeeded, "");
    }
    public void Cancel() { if (Status == RecRunStatus.Idle || Status == RecRunStatus.Preparing || Status == RecRunStatus.Running) Finish(RecRunStatus.Cancelled, "Cancelled."); }
    public void Dispose() => Cancel();
    private void Finish(RecRunStatus status, string error)
    {
        if (Status == RecRunStatus.Succeeded || Status == RecRunStatus.Failed || Status == RecRunStatus.Cancelled) return;
        Status = status;
        Error = error;
        _frameOpen = false;
        ReleaseLease();
    }
    private void ReleaseLease()
    {
        if (_ownsInput)
        {
            try { _host.CancelInput(); }
            catch (Exception exception) { Status = RecRunStatus.Failed; Error += " Cleanup: " + exception.Message; }
            finally
            {
                _ownsInput = false;
                try { _host.ReleaseInput(_owner); }
                catch (Exception exception) { Status = RecRunStatus.Failed; Error += " Release: " + exception.Message; }
            }
        }
    }
}

internal static class RecTimelineData
{
    internal static void RequireValid(RecTimeline timeline)
    {
        if (timeline == null) throw new ArgumentNullException(nameof(timeline));
        if (timeline.version != 1 || string.IsNullOrWhiteSpace(timeline.id) || timeline.initialStateJson == null
            || timeline.requires == null || timeline.requires.Length > 256 || timeline.frames == null)
            throw new ArgumentException("Invalid timeline header.", nameof(timeline));
        var capabilities = new HashSet<string>(StringComparer.Ordinal);
        foreach (string capability in timeline.requires)
            if (string.IsNullOrWhiteSpace(capability) || !capabilities.Add(capability)) throw new ArgumentException("Invalid timeline capabilities.", nameof(timeline));
        long tick = -1, presentation = -1;
        for (int i = 0; i < timeline.frames.Length; i++)
        {
            RecTimelineFrame frame = timeline.frames[i];
            ValidateFrame(frame);
            if (frame.archiveSequence != i || frame.simulationTick < tick || frame.presentationFrame < presentation)
                throw new ArgumentException("Timeline sequence or clocks are invalid.", nameof(timeline));
            tick = frame.simulationTick;
            presentation = frame.presentationFrame;
        }
    }
    internal static void ValidateFrame(RecTimelineFrame frame)
    {
        if (frame == null || frame.simulationTick < 0 || frame.presentationFrame < 0 || string.IsNullOrWhiteSpace(frame.phase)
            || !RecScenarioValidation.Finite(frame.deltaSeconds) || frame.deltaSeconds < 0
            || !RecScenarioValidation.Finite(frame.unscaledDeltaSeconds) || frame.unscaledDeltaSeconds < 0
            || frame.inputs == null || frame.inputs.Length > 65536 || frame.commands == null || frame.commands.Length > 65536 || frame.stateHash == null)
            throw new ArgumentException("Invalid timeline frame.", nameof(frame));
        long sequence = -1;
        foreach (RecInputSample input in frame.inputs)
        {
            if (input == null || input.sequence <= sequence || string.IsNullOrWhiteSpace(input.type)
                || string.IsNullOrWhiteSpace(input.deviceSlot) || input.payloadJson == null)
                throw new ArgumentException("Invalid or unordered input sample.", nameof(frame));
            sequence = input.sequence;
        }
        foreach (RecCommandObservation command in frame.commands)
            if (command == null || string.IsNullOrWhiteSpace(command.id) || string.IsNullOrWhiteSpace(command.type)
                || (command.status != "accepted" && command.status != "rejected" && command.status != "cancelled" && command.status != "completed")
                || command.payloadJson == null || command.causeInputSequence < -1 || command.causeArchiveSequence < -1)
                throw new ArgumentException("Invalid command observation.", nameof(frame));
    }
    internal static bool Same(RecCommandObservation a, RecCommandObservation b) => a.id == b.id && a.type == b.type
        && a.status == b.status && a.payloadJson == b.payloadJson && a.causeInputSequence == b.causeInputSequence
        && a.causeArchiveSequence == b.causeArchiveSequence;
    internal static RecInputSample Copy(RecInputSample sample) => new RecInputSample
        { sequence = sample.sequence, deviceSlot = sample.deviceSlot, type = sample.type, payloadJson = sample.payloadJson };
    internal static RecCommandObservation Copy(RecCommandObservation command) => new RecCommandObservation
        { id = command.id, type = command.type, status = command.status, payloadJson = command.payloadJson,
            causeInputSequence = command.causeInputSequence, causeArchiveSequence = command.causeArchiveSequence };
    internal static RecTimelineFrame Copy(RecTimelineFrame source)
    {
        var inputs = new RecInputSample[source.inputs.Length];
        var commands = new RecCommandObservation[source.commands.Length];
        for (int i = 0; i < inputs.Length; i++) inputs[i] = Copy(source.inputs[i]);
        for (int i = 0; i < commands.Length; i++) commands[i] = Copy(source.commands[i]);
        return new RecTimelineFrame { archiveSequence = source.archiveSequence, simulationTick = source.simulationTick,
            presentationFrame = source.presentationFrame, phase = source.phase, deltaSeconds = source.deltaSeconds,
            unscaledDeltaSeconds = source.unscaledDeltaSeconds, inputs = inputs, commands = commands, stateHash = source.stateHash };
    }
    internal static RecTimeline Copy(RecTimeline source)
    {
        var frames = new RecTimelineFrame[source.frames.Length];
        for (int i = 0; i < frames.Length; i++) frames[i] = Copy(source.frames[i]);
        return new RecTimeline { version = source.version, id = source.id, initialStateJson = source.initialStateJson,
            requires = (string[])source.requires.Clone(), complete = source.complete, frames = frames };
    }
    internal static RecCheckpoint Copy(RecCheckpoint source) => new RecCheckpoint
        { version = source.version, timelineId = source.timelineId, nextArchiveSequence = source.nextArchiveSequence,
            snapshotJson = source.snapshotJson, stateHash = source.stateHash, presentationRestorable = source.presentationRestorable };
}
