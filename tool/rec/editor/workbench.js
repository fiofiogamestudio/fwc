(function recEditor(global) {
  'use strict';

  // FWE owns document editing. These form extensions only handle Rec operations.
  const sessions = new Map();
  const jobLabels = { queued: '等待接收', running: '执行中', succeeded: '完成', completed: '完成', failed: '失败', canceled: '已停止', cancelled: '已停止' };
  const validationLabels = { not_run: '待实测', passed: '实机通过', succeeded: '实机通过', rehearsed: '排练通过', captured: '已录像', capture_passed: '录像通过', replay_passed: '回放通过', failed: '实测失败' };
  let catalogPromise;
  let presetDomain;
  for (const eventName of ['fwe:resource-saved', 'fwe:resources-listed']) {
    global.addEventListener(eventName, event => {
      if (event.detail?.domain?.id === presetDomain) catalogPromise = null;
    });
  }

  function element(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    return node;
  }

  function button(label, action) {
    const node = element('button', 'small-button', label);
    node.type = 'button';
    node.addEventListener('click', action);
    return node;
  }

  async function api(route, data) {
    const response = await fetch('/api/rec' + route, {
      method: data === undefined ? 'GET' : 'POST',
      headers: global.fwe.session.headers({ 'Content-Type': 'application/json' }),
      ...(data === undefined ? {} : { body: JSON.stringify(data) })
    });
    const body = await response.json();
    if (!response.ok) throw new Error(body.error?.message || body.error || body.message || '请求失败 (' + response.status + ')');
    return body;
  }

  function readPreset(data) {
    try { return JSON.parse(data.initialStateJson || '{}').presetId || ''; }
    catch { return ''; }
  }

  function validationLabel(value) { return validationLabels[value] || value || '待实测'; }

  async function prepare(ctx, isActive = () => true) {
    catalogPromise ||= api('/catalog').catch(error => { catalogPromise = null; throw error; });
    const catalog = await catalogPromise;
    if (!isActive()) return { catalog, changed: false };
    presetDomain = catalog.presetDomain;
    let changed = false;
    const stepFields = ctx.domain.inspector?.forms?.steps?.groups.flatMap(group => group.fields || []) || [];
    for (const field of stepFields.filter(field => field.recSuggestions)) {
      const suggestions = (catalog[field.recSuggestions] || []).map(item => ({ value: item.id, label: item.label }));
      changed ||= JSON.stringify(field.suggestions) !== JSON.stringify(suggestions);
      field.suggestions = suggestions;
    }
    const field = ctx.domain.inspector?.forms?.meta?.groups.flatMap(group => group.fields || []).find(field => field.path === 'initialStateJson');
    if (field) {
      const current = ctx.data.initialStateJson || '{}';
      const options = (catalog.presets || []).map(preset => ({
        value: JSON.stringify({ presetId: preset.id }),
        label: preset.title + (preset.status === 'blocked' ? ' · 待完善' : '')
      }));
      // Preserve custom payloads; the full document JSON remains editable.
      if (!options.some(option => option.value === current)) options.unshift({ value: current, label: readPreset(ctx.data) || '自定义初态（完整 JSON 可编辑）' });
      changed ||= field.type !== 'select' || JSON.stringify(field.options) !== JSON.stringify(options);
      field.type = 'select';
      field.options = options;
      field.refresh = true;
    }
    return { catalog, changed };
  }

  function presetLink(root, ctx, catalog) {
    const id = readPreset(ctx.data);
    root.replaceChildren();
    if (id && catalog.presetDomain) {
      const target = { domainId: catalog.presetDomain, fileName: id + '.json' };
      const link = ctx.createResourceLink({ label: '编辑当前初态', ...target, target: '_self' });
      link.addEventListener('click', event => {
        if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey || event.button !== 0) return;
        event.preventDefault();
        ctx.navigation.navigate(target);
      });
      root.append(link);
    }
  }

  function order(root, ctx) {
    root.className = 'rec-order';
    root.replaceChildren();
    const steps = ctx.data.steps || [];
    const index = steps.indexOf(ctx.target);
    if (index < 0) return;
    for (const [label, offset] of [['上移', -1], ['下移', 1]]) {
      const move = button(label, () => {
        ctx.pushHistory(label + '操作');
        [steps[index], steps[index + offset]] = [steps[index + offset], steps[index]];
        ctx.selectPath('steps[' + (index + offset) + ']');
        ctx.markDirty(label + '操作');
      });
      move.disabled = index + offset < 0 || index + offset >= steps.length;
      root.append(move);
    }
    root.append(element('span', 'field__description', '执行顺序 ' + (index + 1) + ' / ' + steps.length));
  }

  function controls(root, ctx, catalog) {
    const fileName = ctx.file.name;
    const domainId = ctx.domain.id;
    const key = domainId + '/' + fileName;
    const session = sessions.get(key) || { capture: { frameRate: 30, audioRequired: true }, selected: [], busy: false };
    sessions.set(key, session);
    root.className = 'rec-controls';
    root.replaceChildren();

    const isCurrent = () => {
      const current = global.fwe.resources.current();
      return current.domain?.id === domainId && current.file?.name === fileName;
    };
    const message = (text, error = false) => {
      if (isCurrent()) global.fwe.context().setStatus(text, error);
    };
    const connection = element('p', 'rec-connection', '检查运行实例状态…');
    const capability = element('p', 'field__description rec-capability');
    const evidence = element('p', 'rec-evidence', '读取当前剧本的实测状态…');
    root.append(connection, capability, evidence);
    if (ctx.data.status === 'blocked') root.append(element('p', 'form-extension-error', '暂不可执行：' + (ctx.data.reason || '请补全初态和操作。')));

    const capture = element('fieldset', 'rec-capture-options');
    capture.append(element('legend', '', '录像设置'));
    const rateLabel = element('label', 'field');
    rateLabel.append(element('span', 'field__label', '录像帧率'));
    const rate = element('input');
    Object.assign(rate, { type: 'number', min: '1', max: '120', step: '1', value: session.capture.frameRate });
    rate.setAttribute('aria-label', '录像帧率');
    rate.addEventListener('input', () => { session.capture.frameRate = Number(rate.value); });
    rate.addEventListener('change', () => { session.capture.frameRate = Number(rate.value); });
    rateLabel.append(rate);
    const audioLabel = element('label', 'field rec-audio-option');
    const audio = element('input');
    Object.assign(audio, { type: 'checkbox', checked: session.capture.audioRequired });
    audio.setAttribute('aria-label', '录制游戏声音');
    audio.addEventListener('change', () => { session.capture.audioRequired = audio.checked; });
    audioLabel.append(audio, element('span', 'field__label', '录制游戏声音'));
    capture.append(rateLabel, audioLabel);
    root.append(capture);

    function captureOptions() {
      const { frameRate, audioRequired } = session.capture;
      if (!Number.isInteger(frameRate) || frameRate < 1 || frameRate > 120) throw Error('录像帧率必须是 1–120 的整数。');
      return { frameRate, audioRequired: audioRequired === true };
    }

    async function saveCurrent() {
      if (!isCurrent()) throw Error('当前资源已切换，请重新执行。');
      const saved = await global.fwe.resources.saveCurrent();
      if (saved !== true && saved?.ok !== true) throw Error('保存未完成，请检查 FWE 校验或 JSON 草稿。');
      if (!isCurrent() || global.fwe.resources.current().dirty) throw Error('保存期间资源已切换或继续修改，请重新执行。');
      return global.fwe.resources.current().file;
    }

    async function execute(action) {
      if (session.busy) return;
      session.busy = true;
      try { await action(); }
      catch (error) { message(error.message, true); }
      finally { session.busy = false; }
    }

    const actions = element('div', 'rec-actions');
    actions.append(button('校验', () => execute(async () => {
      await saveCurrent();
      const result = await api('/validate', { data: ctx.data });
      message(result.ok ? '剧本结构校验通过。实机结果以执行任务为准。' : result.issues.map(issue => issue.path + '：' + issue.message).join('\n'), !result.ok);
    })));
    for (const [label, operation] of [['实机排练', 'rehearse'], ['开始录像', 'capture']]) {
      actions.append(button(label, () => execute(async () => {
        const capture = captureOptions();
        const file = await saveCurrent();
        const result = await api('/requests', { operation, name: fileName, revision: file.revision, capture });
        message('已发送 ' + result.requestId.slice(0, 8) + '，等待运行实例接收。');
      })));
    }
    const link = element('span');
    presetLink(link, ctx, catalog);
    actions.append(link);
    root.append(actions);

    const batch = element('details', 'rec-batch');
    batch.append(element('summary', '', '批量排练与拍摄'));
    const select = global.fwe.ui.createMultiSelect({ placeholder: '选择剧本', selectAllLabel: '全选', clearLabel: '清空', emptyText: '没有可执行剧本', items: [], selected: [] });
    select.className = 'rec-batch-select';
    select.setAttribute('aria-label', '批量选择剧本');
    select.addEventListener('change', event => { session.selected = event.detail.values; });
    batch.append(select);
    const batchActions = element('div', 'rec-actions');
    let library = [];
    for (const [label, operation] of [['选中项排练', 'rehearse'], ['选中项录像', 'capture']]) {
      batchActions.append(button(label, () => execute(async () => {
        const capture = captureOptions();
        const chosen = select.value;
        if (!chosen.length) throw Error('请至少选择一个剧本。');
        // Keep other resources at the exact revisions shown in this selection.
        const file = await saveCurrent();
        const items = library.filter(item => chosen.includes(item.name)).map(item => ({
          name: item.name, revision: item.name === fileName ? file.revision : item.revision
        }));
        const result = await api('/requests-batch', { operation, items, capture });
        message(result.ok ? '已排入 ' + result.accepted.length + ' 个任务；等待实际执行结果。' : '已接收 ' + result.accepted.length + ' 个任务，随后中断：' + result.reason, !result.ok);
      })));
    }
    batch.append(batchActions);
    root.append(batch);

    api('/library').then(items => {
      if (!root.isConnected) return;
      const current = items.find(item => item.name === fileName);
      const changed = global.fwe.resources.current().dirty;
      evidence.textContent = '实机状态：' + validationLabel(changed ? 'not_run' : current?.runtimeValidation) + (changed ? '（存在未保存修改）' : '');
      library = items.filter(item => ['ready', 'adapted'].includes(item.status));
      select.configure({ items: library.map(item => ({ value: item.name, label: item.title + ' · ' + validationLabel(item.runtimeValidation) })), selected: session.selected });
    }).catch(error => message(error.message, true));

    const jobsDetails = element('details', 'rec-job-details');
    jobsDetails.open = true;
    jobsDetails.append(element('summary', '', '执行任务'));
    const jobs = element('div', 'rec-jobs');
    jobsDetails.append(jobs);
    root.append(jobsDetails);
    let jobsSignature = '';
    function renderJobs(items) {
      const signature = JSON.stringify(items);
      if (signature === jobsSignature) return;
      jobsSignature = signature;
      jobs.replaceChildren();
      if (!items.length) jobs.append(element('p', 'field__description', '还没有执行任务。'));
      for (const job of items) {
        const row = element('article', 'rec-job');
        row.append(element('strong', '', job.scenarioId || job.targetRequestId || '停止请求'));
        row.append(element('span', '', jobLabels[job.status] || job.status));
        row.append(element('small', 'field__description', job.requestId + ' · ' + (job.createdUtc || '')));
        if (job.reason || job.message) row.append(element('p', '', job.reason || job.message));
        if (Number.isInteger(job.stepIndex)) row.append(element('small', '', '当前操作：' + (job.stepIndex + 1)));
        if (['queued', 'running'].includes(job.status) && job.operation !== 'cancel') row.append(button('停止', () => execute(async () => {
          await api('/requests', { operation: 'cancel', targetRequestId: job.requestId });
          message('已请求停止 ' + job.requestId.slice(0, 8) + '。');
          await poll();
        })));
        jobs.append(row);
      }
    }

    const artifactsDetails = element('details', 'rec-artifacts');
    artifactsDetails.append(element('summary', '', '录像产物'));
    const artifacts = element('div', 'rec-artifact-list');
    async function refreshArtifacts() {
      try {
        const items = await api('/artifacts');
        if (!root.isConnected) return;
        artifacts.replaceChildren();
        if (!items.length) artifacts.append(element('p', 'field__description', '还没有录像产物。'));
        for (const item of items) {
          const link = element('a', 'rec-artifact', item.path + ' · ' + (item.bytes / 1048576).toFixed(1) + ' MB');
          link.href = '/api/rec/artifact?path=' + encodeURIComponent(item.path);
          link.target = '_blank';
          link.rel = 'noopener';
          artifacts.append(link);
        }
      } catch (error) { message(error.message, true); }
    }
    artifactsDetails.addEventListener('toggle', () => { if (artifactsDetails.open) refreshArtifacts(); });
    artifactsDetails.append(button('刷新产物', refreshArtifacts), artifacts);
    root.append(artifactsDetails);

    async function poll() {
      try {
        const status = await api('/status');
        if (!root.isConnected) return;
        connection.textContent = status.connected ? '运行实例 已连接' : '运行实例 未连接';
        capability.textContent = status.connected ? '运行时能力：' + ((status.runtime?.capabilities || []).join(' · ') || '未报告') : status.reason;
        renderJobs(status.jobs || []);
      } catch (error) {
        if (root.isConnected) { connection.textContent = '连接检查失败'; capability.textContent = error.message; }
      }
    }
    poll();
    const timer = setInterval(() => {
      if (!root.isConnected) { clearInterval(timer); return; }
      poll();
    }, 2500);
  }

  global.FwRecEditor = { prepare, controls, order, presetLink };
}(window));
