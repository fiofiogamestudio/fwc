# Rec authoring surface

Optional FWE integration for `Fw.Rt.Rec` scenarios. This package owns the generic JSON repository, revision checks, capture controls, artifact inventory and file-bridge requests. FWE owns the resource selector, collection list/search, forms, JSON, add/duplicate/delete, history and save lifecycle. The package does not import FWE or an engine at module load and does not own game targets, initial states or action execution.

Register `fwe-extension.cjs` from a host extension with project-relative `scenarios`, `presets`, `bridge`, `output` paths and an operation/target/condition `catalog`. Declare a native FWE `catalog` workbench over `steps`, with item form/JSON modes and `target: "root"` modes for metadata, full-document JSON and capture. Root modes also work with empty step lists. Use native `array`/`repeater` fields for capabilities and parameters.

Load `workbench.js` and `workbench.css` from a thin host client extension. Register form extensions delegating to `window.FwRecEditor.order`, `presetLink` and `controls`; call `prepare(context)` first, which returns `{catalog, changed}` and supplies native initial-state select options and text-field `suggestions` for fields marked `recSuggestions: "targets"` or `"conditions"`. Only refresh unchanged editors when hydration changes the schema. Preset lifecycle events invalidate catalog options. Batch selection uses `fwe.ui.createMultiSelect`, preset references use `createResourceLink`/`navigation.navigate`, and feedback uses `fwe.context().setStatus`.

The authoring schema is the runtime `RecScenario`/`RecStep` schema. Optional host metadata is retained. Numeric defaults are filled before persistence so Unity JsonUtility receives explicit timing values. Existing resources require their opened SHA-256 revision; new resources require create-only publication. Unchanged saves preserve original bytes and evidence; changed saves invalidate legacy audit state centrally, regardless of which client edited them. Original playback semantics remain the engine adapter's responsibility.

Single and batch requests share visible capture controls: integer frame rate 1–120 (default 30) and game audio (default enabled, explicitly optional). Authoring edits reset `audit.runtimeValidation` to `not_run`. The library displays the supplied validation state instead of treating every adapted scenario as untested. Hosts may configure a project-relative `validationResults` directory containing `<scenario-file>.json` with `runtimeValidation`, `scenarioHash` and `presetHash`; evidence is displayed only when both hashes match current saved bytes, so recording results need not rewrite the captured authored files. Missing or stale evidence displays `not_run`.

Hosts can expose a normal FWE form/JSON domain with source `fw-rec-presets`. Its data stays opaque to the generic editor; provide `validatePreset(data)` for host rules. Set `catalog.presetDomain` to that domain ID to show an edit-initial-state navigation action. Preset saves use the same original-byte revision and conflict checks as scenarios, without interpreting game fields.

## File bridge

- Runtime: `<bridge>/heartbeat.json` with `updatedUtc`, `capabilities`, and optional `targets`. A heartbeat is live for 10 seconds. The editor reports disconnected when absent/stale and does not enqueue requests.
- Request: `<bridge>/requests/<requestId>.json`, immutable, contains `version`, `requestId`, `operation`, `createdUtc`, a frozen `scenario`, source path/hash/id, `capture`, and `targetRequestId` for cancellation.
- Response: `<bridge>/responses/<requestId>.json`, owned by the runtime, contains matching `requestId`, `status` (`queued`, `running`, `succeeded`, `failed`, `canceled`), `stepIndex`, and `reason`. Each request retains its own result.
- Operations: `validate`, `rehearse`, `capture`, `cancel`. `/api/rec/validate` performs local structure validation without requiring Unity; runtime operations remain distinct.

The service supports ordinary-exception atomic single-file publication, not a cross-process file transaction. The browser cannot issue arbitrary commands. Artifact access is confined to the configured project output directory; bridge traffic is excluded from the artifact browser.

## Validation

```powershell
node --test tool/rec/editor/repository.test.cjs
node --check tool/rec/editor/workbench.js
node tool/rec/editor/browser-test.cjs --fwe <FWE-checkout> --output .local/reports/rec-browser
```

The optional browser regression requires Node.js 22+, Chrome/Chromium and a FWE checkout with native collection root modes. It creates an isolated host and exercises native ordering/Undo/save, root metadata, revision conflicts, single/batch capture requests, disconnection, empty scenarios and preset navigation. Its fake heartbeat proves the file-bridge/editor contract only; no engine or video capture is simulated as successful.

Each host should also exercise its actual FWE HTTP source/API, stale revisions, disconnected requests, and browser save/navigation interactions. A rendered form is not evidence that an engine accepted or completed a recording.
