'use strict';
// Optional integration regression. FWE and Chrome are test dependencies only.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { createRepository, normalizeScenario } = require('./repository.cjs');

async function main() {
  const argument = (name, fallback) => { const index = process.argv.indexOf(name); return index < 0 ? fallback : process.argv[index + 1]; };
  const fwe = argument('--fwe');
  if (!fwe) throw new Error('Usage: node browser-test.cjs --fwe <FWE checkout> [--output <directory>]');
  const { startFwe, startChrome, stopProcess, getFreePort, waitForHttp, waitForTarget, connectCdp, evaluate, waitForExpression } = require(path.resolve(fwe, 'test/browser-smoke.js'));
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'fwc-rec-browser-'));
  const output = path.resolve(argument('--output', path.join(root, 'evidence')));
  fs.mkdirSync(output, { recursive: true });
  const workspace = path.join(root, 'workspace');
  fs.mkdirSync(workspace);
  const catalog = { presetDomain: 'presets', targets: [{ id: 'panel.ok', label: 'Confirm button' }], conditions: [{ id: 'ready', label: 'Ready' }] };
  const options = { scenarios: 'scenarios', presets: 'presets', bridge: 'output/bridge', output: 'output', catalog };
  const repository = createRepository({ workspace, ...options });
  repository.savePreset('opening.json', { id: 'opening', title: 'Opening', hostState: { count: 3 } }, { createOnly: true });
  for (const id of ['first', 'second', 'empty']) repository.save(id + '.json', normalizeScenario({
    id, title: id, status: id === 'empty' ? 'blocked' : 'ready', initialStateJson: '{"presetId":"opening"}',
    audit: { runtimeValidation: 'captured' }, steps: id === 'empty' ? [] : [{ id: 'a', op: 'marker', value: 'start' }, { id: 'b', op: 'wait.duration', durationSeconds: 0.1 }]
  }), { createOnly: true });
  const heartbeatFile = path.join(workspace, options.bridge, 'heartbeat.json');
  const heartbeat = () => { fs.mkdirSync(path.dirname(heartbeatFile), { recursive: true }); fs.writeFileSync(heartbeatFile, JSON.stringify({ updatedUtc: new Date().toISOString(), capabilities: [] })); };
  heartbeat();
  const heartbeatTimer = setInterval(heartbeat, 1000);
  const client = fs.readFileSync(path.join(__dirname, 'workbench.js'), 'utf8') + `
    const style=document.createElement('link');style.rel='stylesheet';style.href='/api/rec/assets/workbench.css';document.head.append(style);
    for(const name of ['order','controls','presetLink']) fwe.registerForm('rec-'+name,{render(ctx){
      const root=document.createElement('div');let active=true;
      FwRecEditor.prepare(ctx,()=>active).then(({catalog,changed})=>{
        if(!active)return;if(changed){ctx.render();return;}FwRecEditor[name](root,ctx,catalog);
      }).catch(error=>{if(active){root.textContent=error.message;console.error(error);}});
      return {element:root,dispose(){active=false;}};
    }});
  `;
  fs.writeFileSync(path.join(root, 'client.js'), client);
  const steps = [{ path: 'id', type: 'text' }, { path: 'op', type: 'text' }, { path: 'value', type: 'text', recSuggestions: 'conditions' },
    { path: 'target', type: 'text', recSuggestions: 'targets' }, { path: 'id', label: false, form: 'rec-order' }];
  const domain = { id: 'rec', title: 'Rec', kind: 'document', source: { type: 'fw-rec-scenarios', path: 'scenarios' },
    workbench: { layout: 'catalog', inspector: false, default: { collection: 'steps', list: 'detail', mode: 'edit' }, collections: [{
      id: 'steps', path: 'steps', title: 'id', subtitle: ['op'], search: ['id', 'op'], list: ['detail'], modes: [
        { id: 'edit', label: 'Steps', form: 'steps' }, { id: 'json', label: 'Step JSON', view: 'json' },
        { id: 'meta', label: 'Metadata', target: 'root', form: 'meta' },
        { id: 'capture', label: 'Capture', target: 'root', form: 'capture' }, { id: 'document', label: 'Document JSON', target: 'root', view: 'json' }
      ] }] }, inspector: { forms: {
        steps: { groups: [{ fields: steps }] },
        meta: { groups: [{ fields: [{ path: 'title', type: 'text' }, { path: 'initialStateJson', type: 'text' }, { path: 'initialStateJson', label: false, form: 'rec-presetLink' }] }] },
        capture: { groups: [{ fields: [{ path: 'id', label: false, form: 'rec-controls' }] }] }
      } } };
  const appPath = path.join(root, 'app.fwe.json');
  fs.writeFileSync(appPath, JSON.stringify({ id: 'fwc-rec-browser', title: 'FWC Rec integration', workspace: './workspace',
    extensions: [{ path: path.join(__dirname, 'fwe-extension.cjs'), options }, { client: './client.js' }],
    domains: [domain, { id: 'presets', title: 'Presets', kind: 'document', source: { type: 'fw-rec-presets', path: 'presets' },
      inspector: { fields: [{ path: 'title', type: 'text' }] } }] }));
  const port = await getFreePort(), debugPort = await getFreePort(), url = `http://127.0.0.1:${port}`;
  const server = startFwe(appPath, port);
  let serverOutput = ''; server.stdout.on('data', chunk => { serverOutput += chunk; }); server.stderr.on('data', chunk => { serverOutput += chunk; });
  let chrome, cdp; const cases = [], errors = [];
  const read = expression => evaluate(cdp, expression);
  const wait = expression => waitForExpression(cdp, expression, 12000);
  const click = label => read(`(()=>{const button=[...document.querySelectorAll('button')].find(button=>button.textContent===${JSON.stringify(label)});if(!button)throw Error('Missing button: '+${JSON.stringify(label)});button.click();})()`);
  const mode = id => read(`(()=>{const button=[...document.querySelectorAll('#collectionModeTabs button')].find(button=>button.textContent===${JSON.stringify(id)});if(!button)throw Error('Missing mode');button.click();})()`);
  const navigate = async name => {
    assert.equal(await read(`fwe.navigation.navigate({domainId:'rec',fileName:${JSON.stringify(name)},collectionId:'steps'})`), true);
    await wait('fwe.resources.current().file?.name===' + JSON.stringify(name));
  };
  const requests = () => { const dir = path.join(workspace, options.bridge, 'requests'); return fs.existsSync(dir) ? fs.readdirSync(dir).map(file => JSON.parse(fs.readFileSync(path.join(dir, file)))) : []; };
  try {
    await waitForHttp(url + '/api/app', 12000);
    chrome = startChrome(url, debugPort); const target = await waitForTarget(debugPort, url, 12000); cdp = await connectCdp(target.webSocketDebuggerUrl);
    cdp.on('Runtime.exceptionThrown', event => errors.push(event.exceptionDetails?.exception?.description || event.exceptionDetails?.text));
    await cdp.call('Runtime.enable'); await cdp.call('Page.enable');
    await wait('window.FwRecEditor && fwe.resources.current().file');
    await navigate('first.json'); await mode('Steps'); await wait('document.querySelector(".rec-order button")');
    assert.equal(await read('document.querySelectorAll("#collectionList .collection-item").length'), 2);
    await click('下移'); await wait('fwe.resources.current().dirty');
    assert.equal(await read('fwe.context().data.steps[0].id'), 'b');
    await read('document.querySelector("#undoButton").click()');
    assert.equal(await read('fwe.context().data.steps[0].id'), 'a');
    await wait('document.querySelector(".rec-order button")'); await click('下移');
    assert.equal(await read('fwe.resources.saveCurrent()'), true);
    assert.equal(repository.read('first.json').data.steps[0].id, 'b');
    assert.equal(repository.read('first.json').data.audit.runtimeValidation, 'not_run');
    cases.push('Native collection ordering, Undo and saving preserve step identity and invalidate old evidence');

    await mode('Metadata'); await wait('document.querySelector(".rec-controls")===null && document.querySelector("#collectionEditorBody select")');
    assert.ok(await read('[...document.querySelector("#collectionEditorBody select").options].some(option=>option.textContent==="Opening")'));
    await read(`(()=>{const input=document.querySelector('#collectionEditorBody input');input.value='First take';input.dispatchEvent(new Event('change',{bubbles:true}));})()`);
    assert.equal(await read('fwe.resources.saveCurrent()'), true);
    assert.equal(repository.read('first.json').data.title, 'First take');
    assert.equal(repository.read('first.json').data.steps[0].title, undefined);
    cases.push('Metadata edits update the document root without inserting fields into a step');
    await click('Capture'); await wait('document.querySelector(".rec-batch-select")');
    await wait('document.querySelector(".rec-connection").textContent.includes("已连接")');
    await read(`(()=>{const rate=document.querySelector('[aria-label="录像帧率"]');rate.value='48';rate.dispatchEvent(new Event('input'));const audio=document.querySelector('[aria-label="录制游戏声音"]');audio.checked=false;audio.dispatchEvent(new Event('change'));})()`);
    await click('开始录像'); await wait('document.querySelector("#statusText").textContent.includes("已发送")');
    assert.equal(requests().length, 1); assert.deepEqual(requests()[0].capture, { frameRate: 48, audioRequired: false });
    assert.equal(requests()[0].scenario.steps[0].id, 'b'); assert.equal(repository.status().jobs[0].status, 'queued');
    cases.push('Capture saves the current revision and freezes explicit frame/audio choices without claiming runtime success');

    const changed = repository.read('first.json');
    repository.save('first.json', { ...changed.data, title: 'Concurrent author' }, { revision: changed.revision });
    await click('开始录像'); await wait('document.querySelector("#statusText").classList.contains("is-error")');
    assert.equal(requests().length, 1);
    assert.equal(repository.read('first.json').data.title, 'Concurrent author');
    assert.equal(await read('fwe.resources.reloadCurrent()'), true);
    await mode('Capture');
    await wait('document.querySelector(".rec-batch-select")');
    cases.push('A stale opened revision blocks capture without overwriting a concurrent author or queuing a request');

    await wait('document.querySelector(".rec-batch-select")?.items?.length>0 || document.querySelector(".rec-batch-select")?.shadowRoot?.querySelector("input")');
    await read('document.querySelector(".rec-batch").open=true;document.querySelector(".rec-batch-select").configure({selected:["first.json","second.json"]})');
    await click('选中项排练'); await wait('document.querySelector("#statusText").textContent.includes("已排入 2 个任务")');
    assert.equal(requests().length, 3); assert.equal(new Set(requests().map(item => item.requestId)).size, 3);
    cases.push('Batch selection produces independent revision-bound queue requests');
    const shot = await cdp.call('Page.captureScreenshot', { format: 'png', captureBeyondViewport: false });
    fs.writeFileSync(path.join(output, 'rec-controls.png'), Buffer.from(shot.data, 'base64'));

    clearInterval(heartbeatTimer); fs.rmSync(heartbeatFile);
    await click('开始录像'); await wait('document.querySelector("#statusText").textContent.includes("未连接")');
    assert.equal(requests().length, 3);
    cases.push('Disconnected runtime rejects capture and leaves the queue unchanged');

    await navigate('empty.json'); await mode('Capture'); await wait('document.querySelector(".rec-controls")');
    assert.ok(await read('document.querySelector(".rec-controls").textContent.includes("暂不可执行")'));
    await mode('Document JSON'); await wait('document.querySelector("#collectionEditorBody textarea")');
    assert.equal(await read('JSON.parse(document.querySelector("#collectionEditorBody textarea").value).id'), 'empty');
    await read(`(()=>{const editor=document.querySelector('#collectionEditorBody textarea');const data=JSON.parse(editor.value);data.title='Empty take';editor.value=JSON.stringify(data);editor.dispatchEvent(new Event('input',{bubbles:true}));document.querySelector('#collectionEditorBody .collection-json-editor__toolbar button').click();})()`);
    assert.equal(await read('fwe.resources.saveCurrent()'), true);
    assert.equal(repository.read('empty.json').data.title, 'Empty take');
    assert.deepEqual(repository.read('empty.json').data.steps, []);
    await mode('Metadata'); await wait('document.querySelector("#collectionEditorBody select")');
    const link = await read('[...document.querySelectorAll("#collectionEditorBody a")].find(a=>a.textContent==="编辑当前初态")?.href');
    assert.ok(link && link.includes('opening.json'));
    await read('[...document.querySelectorAll("#collectionEditorBody a")].find(a=>a.textContent==="编辑当前初态").click()');
    await wait('fwe.resources.current().domain?.id==="presets" && fwe.resources.current().file?.name==="opening.json"');
    assert.equal(await read('fwe.resources.current().file.name'), 'opening.json');
    cases.push('Empty scenarios keep metadata/capture root modes and use native preset navigation');
    assert.deepEqual(errors, []);
    fs.writeFileSync(path.join(output, 'report.json'), JSON.stringify({ ok: true, cases, errors, fixture: root }, null, 2));
    console.log(JSON.stringify({ ok: true, cases, output }, null, 2));
  } catch (error) {
    fs.writeFileSync(path.join(output, 'report.json'), JSON.stringify({ ok: false, cases, errors, error: error.stack, serverOutput, fixture: root, page: cdp ? await read('document.body.innerText').catch(() => '') : '' }, null, 2));
    throw error;
  } finally {
    clearInterval(heartbeatTimer); cdp?.close(); if (chrome) await stopProcess(chrome); await stopProcess(server);
  }
}
main().catch(error => { console.error(error.stack || error); process.exitCode = 1; });
