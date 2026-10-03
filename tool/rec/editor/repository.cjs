'use strict';
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { isDeepStrictEqual } = require('node:util');

const CORE_OPS = ['wait.duration', 'wait.condition', 'assert.condition', 'assert.state', 'marker'];
const fail = (message, status = 400, code = 'invalid-rec-resource') => Object.assign(new Error(message), { status, code });
const hash = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
function normalizeScenario(input) {
  const data = structuredClone(input);
  if (!data || typeof data !== 'object' || Array.isArray(data)) throw fail('剧本必须是 JSON 对象。');
  data.version ??= 1; data.title ??= data.id || ''; data.initialStateJson ??= '{}'; data.requires ??= [];
  data.initialStateTimeoutSeconds ??= 30; data.maxDurationSeconds ??= 300; data.stallTimeoutSeconds ??= 30;
  if (Array.isArray(data.steps)) data.steps = data.steps.map(step => ({ target: '', to: '', value: '', durationSeconds: 0, timeoutSeconds: 30, parameters: [], ...step }));
  return data;
}
function validateScenario(input, catalog = {}) {
  const issues = []; let data;
  try { data = normalizeScenario(input); } catch (error) { return [{ path: '$', message: error.message }]; }
  const issue = (field, message) => issues.push({ path: field, message });
  if (data.version !== 1) issue('version', '仅支持剧本版本 1。');
  if (!/^[A-Za-z0-9][A-Za-z0-9_.-]{0,119}$/.test(data.id || '')) issue('id', 'ID 必须以字母或数字开头，只能含字母、数字、下划线、点或横线。');
  if (typeof data.title !== 'string' || !data.title.trim()) issue('title', '请输入剧本名称。');
  try { const initial = JSON.parse(data.initialStateJson); if (!initial || typeof initial !== 'object' || Array.isArray(initial)) throw Error(); } catch { issue('initialStateJson', '初态必须是有效 JSON 对象字符串。'); }
  for (const field of ['initialStateTimeoutSeconds', 'maxDurationSeconds', 'stallTimeoutSeconds']) if (!Number.isFinite(data[field]) || data[field] <= 0) issue(field, '超时必须是有限的正数。');
  if (!Array.isArray(data.requires) || data.requires.some(x => typeof x !== 'string' || !x.trim())) issue('requires', '能力要求必须是非空字符串数组。');
  else if (data.requires.length > 256 || new Set(data.requires).size !== data.requires.length) issue('requires', '能力要求不可重复，最多 256 项。');
  if (!Array.isArray(data.steps) || (!data.steps.length && data.status !== 'blocked')) issue('steps', '至少添加一个操作。');
  if (data.steps?.length > 10000) issue('steps', '剧本最多 10,000 个操作。');
  const ids = new Set(); const allowed = new Set([...CORE_OPS, ...(catalog.operations || []).map(row => row.op)]);
  for (const [index, step] of (Array.isArray(data.steps) ? data.steps : []).entries()) {
    const prefix = `steps[${index}]`;
    if (!step || typeof step !== 'object' || Array.isArray(step)) { issue(prefix, '操作必须是对象。'); continue; }
    if (typeof step.id !== 'string' || !step.id.trim() || ids.has(step.id)) issue(`${prefix}.id`, '操作 ID 不可为空或重复。');
    ids.add(step.id);
    if (!allowed.has(step.op)) issue(`${prefix}.op`, `不支持操作 ${step.op || '（空）'}。`);
    if (!Number.isFinite(step.durationSeconds) || step.durationSeconds < 0) issue(`${prefix}.durationSeconds`, '时长必须是有限的非负数。');
    if (!Number.isFinite(step.timeoutSeconds) || step.timeoutSeconds <= 0) issue(`${prefix}.timeoutSeconds`, '等待上限必须是有限的正数。');
    if (Number.isFinite(step.durationSeconds) && Number.isFinite(step.timeoutSeconds) && step.durationSeconds > step.timeoutSeconds) issue(`${prefix}.durationSeconds`, '操作时长不能超过等待上限。');
    for (const field of ['target', 'to', 'value']) if (typeof step[field] !== 'string') issue(`${prefix}.${field}`, '请输入文本。');
    if (!Array.isArray(step.parameters) || step.parameters.some(p => !p || typeof p.key !== 'string' || !p.key.trim() || typeof p.value !== 'string')) issue(`${prefix}.parameters`, '参数必须是 key/value 字符串列表，key 不可为空。');
    else if (step.parameters.length > 256 || new Set(step.parameters.map(p => p.key)).size !== step.parameters.length) issue(`${prefix}.parameters`, '参数 key 不可重复，最多 256 项。');
    if (['wait.condition', 'assert.condition', 'assert.state', 'marker'].includes(step.op) && !step.value?.trim()) issue(`${prefix}.value`, '此操作需要条件、摘要或标记名。');
    const definition = (catalog.operations || []).find(row => row.op === step.op);
    if (definition?.targetRequired && !step.target?.trim()) issue(`${prefix}.target`, '请选择操作对象。');
    if (definition?.toRequired && !step.to?.trim()) issue(`${prefix}.to`, '请选择释放目标。');
  }
  return issues;
}
function createRepository(options) {
  const workspace = path.resolve(options.workspace);
  const configured = field => path.resolve(workspace, options[field]);
  const scenarios = configured('scenarios'); const presets = configured('presets'); const bridge = configured('bridge'); const output = configured('output');
  const validationResults = options.validationResults ? configured('validationResults') : null;
  function safeFile(root, name) {
    if (!/^[A-Za-z0-9][A-Za-z0-9_.-]*\.json$/.test(name || '')) throw fail('无效资源文件名。');
    const file = path.join(root, name); ensureSafe(file); return file;
  }
  function ensureSafe(file) {
    const absolute = path.resolve(file); const rel = path.relative(workspace, absolute);
    if (rel.startsWith('..') || path.isAbsolute(rel)) throw fail('资源必须位于工程内。', 403);
    let current = workspace;
    for (const part of rel.split(path.sep)) { current = path.join(current, part); if (fs.existsSync(current) && fs.lstatSync(current).isSymbolicLink()) throw fail('资源路径不能穿过链接。', 403); }
  }
  function readFile(file) { ensureSafe(file); if (!fs.existsSync(file)) throw fail('资源不存在。', 404, 'ENOENT'); const bytes = fs.readFileSync(file); return { data: JSON.parse(bytes.toString('utf8').replace(/^\uFEFF/, '')), revision: hash(bytes) }; }
  function files(root) { ensureSafe(root); return fs.existsSync(root) ? fs.readdirSync(root).filter(name => /^[A-Za-z0-9][A-Za-z0-9_.-]*\.json$/.test(name)).sort() : []; }
  function runtimeValidation(root, name, resource) {
    if (!validationResults || root !== scenarios) return resource.data.audit?.runtimeValidation || 'not_run';
    try {
      const evidence = readFile(safeFile(validationResults,name)).data;
      const presetId = JSON.parse(resource.data.initialStateJson).presetId;
      const preset = readFile(safeFile(presets,`${presetId}.json`));
      return evidence.scenarioHash === resource.revision && evidence.presetHash === preset.revision
        ? evidence.runtimeValidation || 'not_run' : 'not_run';
    } catch { return 'not_run'; }
  }
  function list(root) { return files(root).map(name => { try { const resource = readFile(safeFile(root, name)); return { name, id: resource.data.id || path.basename(name, '.json'), title: resource.data.title || resource.data.name || resource.data.id || name, status: resource.data.status || 'draft', reason: resource.data.reason || '', runtimeValidation: runtimeValidation(root,name,resource), revision: resource.revision }; } catch(error) { return { name, title: name, status: 'invalid', reason: error.message }; } }); }
  function publish(file, data, createOnly = false) {
    ensureSafe(file); fs.mkdirSync(path.dirname(file), { recursive: true });
    const bytes = Buffer.from(JSON.stringify(data, null, 2) + '\n'); const temp = `${file}.${crypto.randomUUID()}.tmp`;
    fs.writeFileSync(temp, bytes, { flag: 'wx' });
    try { if (createOnly) { try { fs.linkSync(temp, file); } catch(error) { if(error.code === 'EEXIST') throw fail('同名资源已存在。', 409, 'file-exists'); throw error; } } else fs.renameSync(temp, file); }
    finally { if (fs.existsSync(temp)) fs.unlinkSync(temp); }
    return hash(bytes);
  }
  const api = {
    list: () => list(scenarios),
    presets: () => list(presets),
    readPreset(name) { return { name, type: 'json', ...readFile(safeFile(presets, name)) }; },
    savePreset(name, input, precondition = {}) {
      const file = safeFile(presets, name); const exists = fs.existsSync(file);
      if (precondition.createOnly && exists) throw fail('同名初态已存在。', 409, 'file-exists');
      if (!precondition.createOnly && (!precondition.revision || !exists || readFile(file).revision !== precondition.revision)) throw fail('初态已被其他操作修改，请重新打开后合并。', 409, 'revision-conflict');
      const data = structuredClone(input);
      if (!data || typeof data !== 'object' || Array.isArray(data)) throw fail('初态必须是 JSON 对象。', 422);
      const issues = typeof options.validatePreset === 'function' ? options.validatePreset(data) : [];
      if (data.id !== path.basename(name, '.json')) issues.push({ path: 'id', message: '初态 ID 必须与文件名一致。' });
      if (issues.length) throw Object.assign(fail(issues.map(x => `${x.path}: ${x.message}`).join('\n'), 422, 'validation-failed'), { issues });
      const revision = publish(file, data, !!precondition.createOnly); return { ok: true, name, type: 'json', data, revision };
    },
    read(name) { return { name, type: 'json', ...readFile(safeFile(scenarios, name)) }; },
    save(name, input, precondition = {}) {
      const file = safeFile(scenarios, name); const exists = fs.existsSync(file);
      if (precondition.createOnly && exists) throw fail('同名剧本已存在。', 409, 'file-exists');
      if (!precondition.createOnly && (!precondition.revision || !exists || readFile(file).revision !== precondition.revision)) throw fail('剧本已被其他操作修改，请重新打开后合并。', 409, 'revision-conflict');
      const data = normalizeScenario(input); const issues = validateScenario(data, options.catalog);
      if (data.id !== path.basename(name, '.json')) issues.push({ path: 'id', message: 'ID 必须与文件名一致。' });
      if (issues.length) throw Object.assign(fail(issues.map(x => `${x.path}: ${x.message}`).join('\n'), 422, 'validation-failed'), { issues });
      // All authoring clients share the same evidence invalidation boundary.
      // Readiness from Status is additionally bound to the exact resource hashes.
      if (exists) {
        const current = readFile(file);
        if (isDeepStrictEqual(normalizeScenario(current.data), data)) return { ok: true, name, type: 'json', ...current };
        if (data.audit) data.audit.runtimeValidation = 'not_run';
      }
      const revision = publish(file, data, !!precondition.createOnly); return { ok: true, name, type: 'json', data, revision };
    },
    catalog: () => ({ ...options.catalog, presets: api.presets() }),
    status() {
      const heartbeat = path.join(bridge, 'heartbeat.json'); let runtime = null;
      try { runtime = readFile(heartbeat).data; } catch(error) { if (error.status !== 404) runtime = { reason: error.message }; }
      const updated = Date.parse(runtime?.updatedUtc || runtime?.timestampUtc || runtime?.timestamp || '');
      const connected = Number.isFinite(updated) && Date.now() - updated < 10000 && Date.now() >= updated - 2000;
      return { connected, runtime, reason: connected ? '' : (options.catalog?.disconnectedReason || '运行实例未连接或心跳已过期。'), jobs: files(path.join(bridge, 'requests')).map(name => api.job(path.basename(name, '.json'))).sort((a,b) => String(b.createdUtc).localeCompare(String(a.createdUtc))).slice(0, 60) };
    },
    request(input) {
      if (!['validate', 'rehearse', 'capture', 'cancel'].includes(input.operation)) throw fail('不支持此操作。');
      if (input.operation === 'cancel') { if (!/^[a-f0-9-]{36}$/i.test(input.targetRequestId || '')) throw fail('请选择要停止的任务。'); api.job(input.targetRequestId); }
      else {
        const resource = api.read(input.name);
        if (!input.revision || resource.revision !== input.revision) throw fail('请先保存当前剧本，再开始执行。', 409, 'revision-conflict');
        const issues = validateScenario(resource.data, options.catalog); if (issues.length) throw Object.assign(fail('剧本校验失败。', 422), { issues });
        if (resource.data.status === 'blocked') throw fail(resource.data.reason || '剧本仍有待解决项。', 422);
        input = { ...input, scenario: normalizeScenario(resource.data), scenarioHash: resource.revision, scenarioId: resource.data.id, scenarioPath: path.relative(workspace, safeFile(scenarios, input.name)).replace(/\\/g, '/') };
      }
      if (input.capture && (!Number.isInteger(input.capture.frameRate) || input.capture.frameRate < 1 || input.capture.frameRate > 120 || typeof input.capture.audioRequired !== 'boolean')) throw fail('录像设置需要 1–120 的整数帧率和明确的音频要求。');
      if (!api.status().connected) throw fail(`${options.catalog?.runtimeLabel || '运行实例'} 未连接；请求未发送。`, 409, 'runtime-disconnected');
      const requestId = crypto.randomUUID();
      const request = { version: 1, requestId, operation: input.operation, createdUtc: new Date().toISOString(), scenarioId: input.scenarioId || '', scenarioPath: input.scenarioPath || '', scenarioHash: input.scenarioHash || '', scenario: input.scenario, targetRequestId: input.targetRequestId || '', capture: input.capture || { frameRate: 30, audioRequired: false } };
      publish(path.join(bridge, 'requests', `${requestId}.json`), request, true);
      return { ...request, status: 'queued', reason: '等待 Unity 接收。' };
    },
    batch(input) {
      if (!['validate', 'rehearse', 'capture'].includes(input.operation)) throw fail('不支持此批量操作。');
      if (!Array.isArray(input.items) || !input.items.length || input.items.length > 100 || new Set(input.items.map(x=>x.name)).size !== input.items.length) throw fail('批量请求需要 1–100 个不重复的剧本。');
      if (!api.status().connected) throw fail(`${options.catalog?.runtimeLabel || '运行实例'} 未连接；批量请求未发送。`,409,'runtime-disconnected');
      // Preflight every item before publishing any requests. A filesystem failure is reported with accepted IDs.
      for (const item of input.items) {
        const resource = api.read(item.name);
        if (!item.revision || item.revision !== resource.revision) throw fail(`${item.name} 已变化；批量请求未发送。`,409,'revision-conflict');
        if (resource.data.status === 'blocked') throw fail(`${item.name} 待完善，不能执行。`,422);
        const issues = validateScenario(resource.data, options.catalog); if (issues.length) throw Object.assign(fail(`${item.name} 校验失败。`,422),{issues});
      }
      const accepted=[];
      for(const item of input.items) { try { accepted.push(api.request({...item,operation:input.operation,capture:input.capture})); } catch(error) { return { ok:false,accepted,reason:error.message }; } }
      return {ok:true,accepted};
    },
    job(id) {
      if (!/^[a-f0-9-]{36}$/i.test(id || '')) throw fail('无效任务 ID。');
      const request = readFile(safeFile(path.join(bridge, 'requests'), `${id}.json`)).data;
      let response = null; try { response = readFile(safeFile(path.join(bridge, 'responses'), `${id}.json`)).data; } catch(error) { if(error.status !== 404) response = { status: 'failed', reason: error.message }; }
      if (response?.requestId && response.requestId !== id) throw fail('任务回应的 ID 不匹配。');
      return { requestId: id, operation: request.operation, scenarioId: request.scenarioId, createdUtc: request.createdUtc, status: response?.status || 'queued', ...response };
    },
    artifacts() {
      ensureSafe(output); const found = [];
      function walk(dir, depth) { if(depth > 5 || !fs.existsSync(dir) || found.length >= 300) return; for(const entry of fs.readdirSync(dir, { withFileTypes: true })) { const file = path.join(dir, entry.name); if(entry.isSymbolicLink() || file === bridge) continue; if(entry.isDirectory()) walk(file, depth + 1); else if(/\.(mp4|webm|wav|png|json)$/i.test(entry.name)) { const stat = fs.statSync(file); found.push({ name: entry.name, path: path.relative(output,file).replace(/\\/g,'/'), bytes: stat.size, updatedUtc: stat.mtime.toISOString() }); } } }
      walk(output, 0); return found.sort((a,b) => b.updatedUtc.localeCompare(a.updatedUtc));
    },
    artifactPath(relative) { const file = path.resolve(output, relative); if(path.relative(output, file).startsWith('..') || path.isAbsolute(path.relative(output, file))) throw fail('产物路径无效。',403); ensureSafe(file); if (!fs.existsSync(file) || !fs.statSync(file).isFile()) throw fail('产物不存在。',404); return file; }
  };
  for(const dir of [scenarios,presets,bridge,output]) ensureSafe(dir);
  return api;
}
module.exports = { CORE_OPS, normalizeScenario, validateScenario, createRepository };
