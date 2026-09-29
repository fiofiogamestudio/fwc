using System;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.EventSystems;

namespace Fw.Rec.Unity
{
    /// <summary>A virtual device shared by gameplay polling and the ordinary UGUI input module.</summary>
    [DefaultExecutionOrder(-10000)]
    public sealed class RecUnityInput : BaseInput
    {
        static RecUnityInput active;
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

        public Action<float> BeforeInput;
        public Action AfterInput;
        public static bool IsVirtual => active != null && active.owner != null;
        public static Vector3 Position => IsVirtual ? (Vector3)active.position : Input.mousePosition;
        public static bool Button(int button) => IsVirtual ? active.Read(active.held, button) : Input.GetMouseButton(button);
        public static bool ButtonDown(int button) => IsVirtual ? active.Read(active.down, button) : Input.GetMouseButtonDown(button);
        public static bool ButtonUp(int button) => IsVirtual ? active.Read(active.up, button) : Input.GetMouseButtonUp(button);
        public static bool Key(KeyCode key) => IsVirtual ? active.keys.Contains(key) : Input.GetKey(key);
        public static bool KeyDown(KeyCode key) => IsVirtual ? active.keyDown.Contains(key) : Input.GetKeyDown(key);
        public static bool KeyUp(KeyCode key) => IsVirtual ? active.keyUp.Contains(key) : Input.GetKeyUp(key);

        public bool Acquire(string requestedOwner)
        {
            if (string.IsNullOrWhiteSpace(requestedOwner) || owner != null || (active != null && active != this && active.owner != null))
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
            if (owner != requestedOwner)
                return;
            Clear();
            owner = null;
            foreach (var pair in previous)
                if (pair.Key != null && pair.Key.inputOverride == this)
                    pair.Key.inputOverride = pair.Value;
            previous.Clear();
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
            if (owner != null) Release(owner);
            BeforeInput = null;
            AfterInput = null;
            if (active == this) active = null;
            base.OnDisable();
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
