using System;
using System.Collections.Generic;
using System.Reflection;
using UnityEngine;
using UnityEngine.EventSystems;

namespace Fw.Rec.Unity
{
    /// <summary>
    /// A session-owned clock for host scripts. Engine animation, physics, DSP and other consumers of
    /// UnityEngine.Time need their own explicit adapters; this does not change Unity's native clock.
    /// </summary>
    public static class RecUnityClock
    {
        static string owner;
        static float scaledDelta, unscaledDelta;
        static double scaledTime, unscaledTime;
        public static bool IsControlled => owner != null;
        public static float DeltaTime => IsControlled ? scaledDelta : UnityEngine.Time.deltaTime;
        public static float UnscaledDeltaTime => IsControlled ? unscaledDelta : UnityEngine.Time.unscaledDeltaTime;
        public static float Time => (float)TimeAsDouble;
        public static float UnscaledTime => (float)UnscaledTimeAsDouble;
        public static double TimeAsDouble => IsControlled ? scaledTime : UnityEngine.Time.timeAsDouble;
        public static double UnscaledTimeAsDouble => IsControlled ? unscaledTime : UnityEngine.Time.unscaledTimeAsDouble;

        public static bool Begin(string requestedOwner, float deltaTime, float unscaledDeltaTime,
            double time = 0, double unscaledTime = 0)
        {
            if (string.IsNullOrWhiteSpace(requestedOwner) || owner != null) return false;
            Validate(deltaTime, nameof(deltaTime)); Validate(unscaledDeltaTime, nameof(unscaledDeltaTime));
            Validate(time, nameof(time)); Validate(unscaledTime, nameof(unscaledTime));
            scaledDelta = deltaTime; unscaledDelta = unscaledDeltaTime;
            scaledTime = time; RecUnityClock.unscaledTime = unscaledTime;
            owner = requestedOwner;
            return true;
        }

        /// <summary>Call once before host consumers for each recorded consumption boundary.</summary>
        public static void Advance(string requestedOwner, float deltaTime, float unscaledDeltaTime)
        {
            if (owner == null || owner != requestedOwner) throw new InvalidOperationException("Clock is owned by another session.");
            Validate(deltaTime, nameof(deltaTime)); Validate(unscaledDeltaTime, nameof(unscaledDeltaTime));
            var nextScaled = scaledTime + deltaTime;
            var nextUnscaled = unscaledTime + unscaledDeltaTime;
            Validate(nextScaled, nameof(deltaTime)); Validate(nextUnscaled, nameof(unscaledDeltaTime));
            scaledDelta = deltaTime; unscaledDelta = unscaledDeltaTime;
            scaledTime = nextScaled; unscaledTime = nextUnscaled;
        }

        public static void Release(string requestedOwner)
        {
            if (owner != null && owner == requestedOwner) Reset();
        }

        static void Validate(double value, string name)
        {
            if (double.IsNaN(value) || double.IsInfinity(value) || value < 0)
                throw new ArgumentOutOfRangeException(name, "Clock values must be finite and nonnegative.");
        }

        [RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.SubsystemRegistration)]
        static void Reset()
        {
            owner = null; scaledDelta = 0; unscaledDelta = 0; scaledTime = 0; unscaledTime = 0;
        }
    }

    /// <summary>A virtual device shared by gameplay polling and the ordinary UGUI input module.</summary>
    [DefaultExecutionOrder(-10000)]
    public sealed class RecUnityInput : BaseInput
    {
        static RecUnityInput active;
        static readonly FieldInfo pointerDataField = typeof(PointerInputModule).GetField("m_PointerData", BindingFlags.Instance | BindingFlags.NonPublic);
        readonly bool[] held = new bool[3];
        readonly bool[] down = new bool[3];
        readonly bool[] up = new bool[3];
        readonly HashSet<KeyCode> keys = new HashSet<KeyCode>();
        readonly HashSet<KeyCode> keyDown = new HashSet<KeyCode>();
        readonly HashSet<KeyCode> keyUp = new HashSet<KeyCode>();
        readonly Dictionary<BaseInputModule, BaseInput> previous = new Dictionary<BaseInputModule, BaseInput>();
        string owner;
        Vector2 position;
        Vector2 scroll;
        bool releasing;

        public Action<float> BeforeInput;
        public Action AfterInput;
        public static bool IsVirtual => active != null && active.owner != null;
        public static Vector3 Position => IsVirtual ? (Vector3)active.position : Input.mousePosition;
        public static Vector2 Scroll => IsVirtual ? active.scroll : Input.mouseScrollDelta;
        public static bool Button(int button) => IsVirtual ? active.Read(active.held, button) : Input.GetMouseButton(button);
        public static bool ButtonDown(int button) => IsVirtual ? active.Read(active.down, button) : Input.GetMouseButtonDown(button);
        public static bool ButtonUp(int button) => IsVirtual ? active.Read(active.up, button) : Input.GetMouseButtonUp(button);
        public static bool Key(KeyCode key) => IsVirtual ? active.keys.Contains(key) : Input.GetKey(key);
        public static bool KeyDown(KeyCode key) => IsVirtual ? active.keyDown.Contains(key) : Input.GetKeyDown(key);
        public static bool KeyUp(KeyCode key) => IsVirtual ? active.keyUp.Contains(key) : Input.GetKeyUp(key);

        public bool Acquire(string requestedOwner)
        {
            if (pointerDataField == null || string.IsNullOrWhiteSpace(requestedOwner) || owner != null || (active != null && active != this && active.owner != null))
                return false;
            active = this;
            owner = requestedOwner;
            position = Input.mousePosition;
            Clear();
            BindModules();
            return true;
        }

        public void Release(string requestedOwner)
        {
            if (owner != requestedOwner || releasing)
                return;
            releasing = true;
            Exception failure = null;
            try
            {
                Clear();
                foreach (var pair in new List<KeyValuePair<BaseInputModule, BaseInput>>(previous))
                {
                    if (pair.Key == null || pair.Key.inputOverride != this) continue;
                    try { CancelCapture(pair.Key); }
                    catch (Exception exception) { if (failure == null) failure = exception; }
                    finally { if (pair.Key != null && pair.Key.inputOverride == this) pair.Key.inputOverride = pair.Value; }
                }
            }
            finally { previous.Clear(); owner = null; releasing = false; }
            if (failure != null) throw new InvalidOperationException("UGUI input capture cleanup failed.", failure);
        }

        public void Move(Vector2 value) { position = value; }
        public void SetButton(int button, bool pressed)
        {
            if (button < 0 || button >= held.Length)
                throw new ArgumentOutOfRangeException(nameof(button));
            if (held[button] == pressed) return;
            held[button] = pressed;
            if (pressed) down[button] = true; else up[button] = true;
        }
        public void SetKey(KeyCode key, bool pressed)
        {
            if (pressed) { if (keys.Add(key)) keyDown.Add(key); }
            else if (keys.Remove(key)) keyUp.Add(key);
        }
        public void SetButtonState(int button, bool pressed, bool wentDown, bool wentUp)
        {
            if (button < 0 || button >= held.Length) throw new ArgumentOutOfRangeException(nameof(button));
            held[button] = pressed; down[button] = wentDown; up[button] = wentUp;
        }
        public void SetKeyState(KeyCode key, bool pressed, bool wentDown, bool wentUp)
        {
            if (pressed) keys.Add(key); else keys.Remove(key);
            if (wentDown) keyDown.Add(key); else keyDown.Remove(key);
            if (wentUp) keyUp.Add(key); else keyUp.Remove(key);
        }
        public void SetScroll(Vector2 value) { scroll = value; }
        public void ReleaseButtons()
        {
            for (var i = 0; i < held.Length; i++) SetButton(i, false);
            foreach (var key in new List<KeyCode>(keys)) SetKey(key, false);
        }

        void Update()
        {
            Array.Clear(down, 0, down.Length);
            Array.Clear(up, 0, up.Length);
            keyDown.Clear();
            keyUp.Clear();
            scroll = Vector2.zero;
            if (owner != null) BindModules();
            BeforeInput?.Invoke(Time.unscaledDeltaTime);
        }

        void LateUpdate()
        {
            AfterInput?.Invoke();
        }

        void BindModules()
        {
            var system = EventSystem.current;
            if (system == null) return;
            foreach (var module in system.GetComponents<BaseInputModule>())
            {
                if (previous.ContainsKey(module)) continue;
                previous.Add(module, module.inputOverride);
                module.inputOverride = this;
            }
        }

        bool Read(bool[] source, int button) => button >= 0 && button < source.Length && source[button];
        static void CancelCapture(BaseInputModule module)
        {
            // Legacy UGUI ClearSelection drops pointer records without sending pointer-up/end-drag.
            // Cancel explicitly, without the click/drop handlers used by a normal mouse release.
            Exception failure = null;
            if (module is PointerInputModule && pointerDataField.GetValue(module) is Dictionary<int, PointerEventData> pointers)
                foreach (var pointer in new List<PointerEventData>(pointers.Values))
                {
                    pointer.eligibleForClick = false;
                    try { ExecuteEvents.Execute(pointer.pointerPress, pointer, ExecuteEvents.pointerUpHandler); }
                    catch (Exception exception) { if (failure == null) failure = exception; }
                    try
                    {
                        if (pointer.dragging) ExecuteEvents.Execute(pointer.pointerDrag, pointer, ExecuteEvents.endDragHandler);
                    }
                    catch (Exception exception) { if (failure == null) failure = exception; }
                    pointer.pointerPress = null; pointer.rawPointerPress = null;
                    pointer.pointerDrag = null; pointer.dragging = false;
                }
            try { module.DeactivateModule(); }
            catch (Exception exception) { if (failure == null) failure = exception; }
            if (failure != null) throw failure;
        }
        void Clear()
        {
            Array.Clear(held, 0, held.Length);
            Array.Clear(down, 0, down.Length);
            Array.Clear(up, 0, up.Length);
            keys.Clear(); keyDown.Clear(); keyUp.Clear();
            scroll = Vector2.zero;
        }
        protected override void OnDisable()
        {
            try { if (owner != null) Release(owner); }
            finally
            {
                BeforeInput = null;
                AfterInput = null;
                if (active == this) active = null;
                base.OnDisable();
            }
        }
        public override Vector2 mousePosition => owner != null ? position : base.mousePosition;
        public override Vector2 mouseScrollDelta => owner != null ? scroll : base.mouseScrollDelta;
        public override bool mousePresent => owner != null || base.mousePresent;
        public override bool touchSupported => owner == null && base.touchSupported;
        public override int touchCount => owner != null ? 0 : base.touchCount;
        public override bool GetMouseButton(int button) => owner != null ? Read(held, button) : base.GetMouseButton(button);
        public override bool GetMouseButtonDown(int button) => owner != null ? Read(down, button) : base.GetMouseButtonDown(button);
        public override bool GetMouseButtonUp(int button) => owner != null ? Read(up, button) : base.GetMouseButtonUp(button);
        public override float GetAxisRaw(string axisName) => owner != null ? 0 : base.GetAxisRaw(axisName);
        public override bool GetButtonDown(string buttonName) => owner != null
            ? buttonName == "Submit" ? keyDown.Contains(KeyCode.Return) : buttonName == "Cancel" && keyDown.Contains(KeyCode.Escape)
            : base.GetButtonDown(buttonName);
    }
}
