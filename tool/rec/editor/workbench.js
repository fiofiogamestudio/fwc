(function recWorkbench(global) {
  'use strict';
  const memory = new Map();
  const labels = { queued: '等待接收', running: '执行中', succeeded: '完成', completed: '完成', failed: '失败', canceled: '已停止', cancelled: '已停止' };
  function validationLabel(value) { return ({not_run:'待实测',passed:'实机通过',succeeded:'实机通过',rehearsed:'排练通过',captured:'已录像',capture_passed:'录像通过',replay_passed:'回放通过',failed:'实测失败'})[value] || value || '待实测'; }
  const el = (tag, className, text) => { const node = document.createElement(tag); if (className) node.className = className; if (text !== undefined) node.textContent = text; return node; };
  async function api(route, data) {
    const response = await fetch(`/api/rec${route}`, { method: data === undefined ? 'GET' : 'POST', headers: global.fwe.session.headers({ 'Content-Type': 'application/json' }), ...(data === undefined ? {} : { body: JSON.stringify(data) }) });
    const body = await response.json(); if (!response.ok) throw new Error(body.error?.message || body.error || body.message || `请求失败 (${response.status})`); return body;
  }
  function button(text, action, className = '') { const b = el('button', className, text); b.type = 'button'; b.addEventListener('click', action); return b; }
  function field(label, value, changed, options = {}) {
    const wrapper = el('label', 'rec-field'); wrapper.append(el('span', '', label));
    const input = el(options.multiline ? 'textarea' : 'input'); input.setAttribute('aria-label', label); input.value = value ?? '';
    if (!options.multiline) input.type = options.number ? 'number' : 'text';
    if (options.number) { input.step = '0.1'; input.min = options.positive ? '0.01' : '0'; }
    if (options.readonly) input.readOnly = true;
    if (options.placeholder) input.placeholder = options.placeholder;
    if (options.list) input.setAttribute('list', options.list);
    input.addEventListener('change', () => changed(options.number ? Number(input.value) : input.value)); wrapper.append(input); return wrapper;
  }
  function selectField(label, value, items, changed) {
    const wrapper = el('label', 'rec-field'); wrapper.append(el('span', '', label)); const input = el('select'); input.setAttribute('aria-label',label);
    if (value && !items.some(row => row.id === value)) items = [{ id:value,label:value },...items];
    items.forEach(row => { const option = el('option','',row.label); option.value=row.id; option.selected=row.id === value; input.append(option); });
    input.addEventListener('change',()=>changed(input.value)); wrapper.append(input); return wrapper;
  }
  function mount(root, ctx) {
    const fileName = ctx.file?.name || ''; const state = memory.get(fileName) || { selected: 0, tab: 'script', message: '', tone: '', json: null };
    memory.set(fileName,state); const data = ctx.data; let catalog = null; let status = null; let stopped = false;
    state.capture ||= {frameRate:30,audioRequired:true};
    root.replaceChildren();
    const header = el('div','rec-header'); const identity = el('div'); identity.append(el('div','rec-eyebrow','GAMEPLAY STUDIO'),el('h1','', '录制与拍摄'),el('p','rec-muted','准备镜头 · 编排操作 · 实机排练 · 导出录像'));
    const connection=el('div','rec-connection','检查 运行实例 状态…'); header.append(identity,connection); root.append(header);
    const capability=el('p','rec-muted rec-capability');root.append(capability);
    const tabs=el('div','rec-tabs'); for(const [id,title] of [['script','拍摄剧本'],['jobs','执行任务'],['artifacts','录像产物']]) tabs.append(button(title,()=>{ state.tab=id; renderMain(); }, id === state.tab ? 'active':'')); root.append(tabs);
    const notice=el('div','rec-notice'); notice.setAttribute('role','status'); root.append(notice); const main=el('div','rec-main'); root.append(main);
    function message(text,tone='') { state.message=text;state.tone=tone; const target=root.isConnected?notice:global.fwe.resources.current().file?.name===fileName?document.querySelector('.rec-workbench .rec-notice'):null;if(target){target.textContent=text;target.className=`rec-notice ${tone}`;target.hidden=!text;} }
    message(state.message,state.tone);
    function edit(title,fn) { ctx.pushHistory(title);fn(); data.audit ||= {}; data.audit.runtimeValidation='not_run'; state.validationInvalidated=true; state.json=null;ctx.markDirty(title); }
    function captureOptions() { const value=state.capture; if(!Number.isInteger(value.frameRate)||value.frameRate<1||value.frameRate>120)throw Error('录像帧率必须是 1–120 的整数。');return {frameRate:value.frameRate,audioRequired:value.audioRequired===true}; }
    function captureSettings(parent) {
      const box=el('fieldset','rec-capture-options');box.append(el('legend','','录像设置'));
      const rate=field('录像帧率',state.capture.frameRate,value=>state.capture.frameRate=value,{number:true});const number=rate.querySelector('input');number.min='1';number.max='120';number.step='1';box.append(rate);
      const label=el('label','rec-audio-option');const audio=el('input');audio.type='checkbox';audio.checked=state.capture.audioRequired;audio.setAttribute('aria-label','录制游戏声音');audio.addEventListener('change',()=>state.capture.audioRequired=audio.checked);label.append(audio,el('span','','录制游戏声音'));box.append(label);parent.append(box);
    }
    async function save() { if(state.json!==null)throw new Error('请先应用高级 JSON 草稿，再保存或执行。');const result=await global.fwe.resources.saveCurrent(); if(result!==true&&result?.ok!==true) throw new Error('保存未完成，请检查页面下方校验信息。'); state.validationInvalidated=false; return result; }
    async function run(operation) {
      try { const capture=captureOptions(); await save(); const snapshot=global.fwe.resources.current(); const result=await api('/requests',{ operation,name:fileName,revision:snapshot.file?.revision,capture }); state.tab='jobs';state.message=`已发送 ${result.requestId.slice(0,8)}，等待 运行实例 接收。`;state.tone=''; refreshCurrent(); }
      catch(error) { message(error.message,'error'); }
    }
    function refreshCurrent() { if(root.isConnected) renderMain(); else { const active=global.fwe.resources.current(); if(active.file?.name === fileName) global.fwe.resources.reloadCurrent(); } }
    function datalist(id,rows) { const list=el('datalist');list.id=id;for(const row of rows){const option=el('option');option.value=row.id;option.label=row.label;list.append(option);}return list; }
    function renderMain() {
      if(stopped || !root.isConnected) return;
      root.querySelectorAll('datalist').forEach(list=>list.remove());
      for(const b of tabs.children) b.classList.toggle('active', ['script','jobs','artifacts'][Array.from(tabs.children).indexOf(b)] === state.tab);
      main.replaceChildren(); if(!catalog) { main.append(el('p','rec-muted','正在读取剧本目录…'));return; }
      if(state.tab==='jobs') { renderJobs();return; } if(state.tab==='artifacts') { renderArtifacts();return; }
      const layout=el('div','rec-layout'); const library=el('aside','rec-library');const center=el('section','rec-script');const inspector=el('aside','rec-inspector');layout.append(library,center,inspector);main.append(layout);
      library.append(el('h2','','剧本库')); const search=el('input','rec-search');search.placeholder='查找镜头或剧本';search.setAttribute('aria-label','查找剧本');library.append(search);const rows=el('div','rec-library-rows');library.append(rows);
      api('/library').then(items=>{ if(!root.isConnected)return; function list(){rows.replaceChildren();for(const item of items.filter(row=>`${row.title} ${row.id}`.toLowerCase().includes(search.value.toLowerCase()))){const b=button('',()=>global.fwe.navigation.navigate({domainId:ctx.domain.id,fileName:item.name}),`rec-library-item ${item.name===fileName?'selected':''}`);b.append(el('span','',item.title),el('small','rec-muted',item.id),el('span',`rec-tag ${item.status==='blocked'?'blocked':''}`,({ready:`可排练 · ${validationLabel(item.name===fileName&&state.validationInvalidated?'not_run':item.runtimeValidation)}`,adapted:`已编排 · ${validationLabel(item.name===fileName&&state.validationInvalidated?'not_run':item.runtimeValidation)}`,blocked:'待完善',draft:'草稿',invalid:'配置错误'})[item.status]||item.status));rows.append(b);} if(!rows.children.length)rows.append(el('p','rec-muted','没有匹配的剧本。'));} search.addEventListener('input',list);list();}).catch(error=>message(error.message,'error'));
      const facts=el('div','rec-summary');const duration=(data.steps||[]).reduce((sum,s)=>sum+(Number(s.durationSeconds)||0),0); facts.append(el('span','',`${data.steps?.length||0} 个操作`),el('span','',`${duration.toFixed(1)} 秒编排时长`),el('span','',`最多 ${data.maxDurationSeconds??300} 秒`));center.append(facts);
      const title=el('div','rec-title-row');title.append(el('h2','',data.title||data.id));const actions=el('div','rec-actions');actions.append(button('校验',async()=>{try{const result=await api('/validate',{data});message(result.ok?'剧本结构校验通过。可连接 运行实例 进行实机校验。':result.issues.map(i=>`${i.path}：${i.message}`).join('\n'),result.ok?'success':'error');}catch(error){message(error.message,'error');}}),button('保存',()=>save().then(()=>{state.message='剧本已保存。';state.tone='success';}).catch(error=>message(error.message,'error')),'primary'),button('实机排练',()=>run('rehearse')),button('开始录像',()=>run('capture'),'rec-capture'));title.append(actions);center.append(title);captureSettings(center);
      if(data.status==='blocked')center.append(el('div','rec-blocked',`暂不可执行：${data.reason||'请补全此镜头的初态和操作。'}`));
      else {const evidence=el('p','rec-help');center.append(evidence);api('/library').then(items=>{if(!evidence.isConnected)return;const current=items.find(item=>item.name===fileName);evidence.textContent=`实机状态：${validationLabel(state.validationInvalidated?'not_run':current?.runtimeValidation||data.audit?.runtimeValidation)}。实际产物与回应见执行任务。`;}).catch(()=>{});}
      const metadata=el('div','rec-metadata');metadata.append(field('剧本名称',data.title,value=>edit('修改剧本名称',()=>data.title=value)),selectField('起始预设',readPreset(data),[{id:'',label:'选择一个实机初态'},...(catalog.presets||[]).map(p=>({id:p.id,label:`${p.title}${p.status==='blocked'?' · 待完善':''}`}))],value=>edit('修改起始预设',()=>{data.presetId=value;data.initialStateJson=JSON.stringify({presetId:value});})));center.append(metadata);
      const description=field('镜头说明',data.description||'',value=>edit('修改镜头说明',()=>data.description=value),{multiline:true,placeholder:'这一镜头要让观众看见什么？'});center.append(description);
      if(catalog.presetDomain){const openPreset=button('编辑当前初态',()=>{const id=readPreset(data);if(!id){message('请先选择起始预设。','error');return;}global.fwe.navigation.navigate({domainId:catalog.presetDomain,fileName:`${id}.json`});});openPreset.classList.add('rec-open-preset');metadata.append(openPreset);}
      const stepHeader=el('div','rec-section-header');stepHeader.append(el('h3','','操作顺序'),button('+ 添加操作',()=>edit('添加操作',()=>{data.steps||=[];let id=`step_${data.steps.length+1}`;while(data.steps.some(s=>s.id===id))id+='a';data.steps.push({id,op:'wait.duration',target:'',to:'',value:'',durationSeconds:1,timeoutSeconds:30,parameters:[]});state.selected=data.steps.length-1;})));center.append(stepHeader);
      const list=el('ol','rec-steps');(data.steps||[]).forEach((step,index)=>{const item=el('li');const b=button('',()=>{state.selected=index;renderMain();},`rec-step ${state.selected===index?'selected':''}`);const number=el('span','rec-step-number',String(index+1).padStart(2,'0'));const text=el('span','rec-step-text');text.append(el('strong','',(catalog.operations||[]).find(x=>x.op===step.op)?.label||step.op),el('small','',summary(step,catalog)));b.append(number,text,el('span','rec-step-time',`${step.durationSeconds||0}s`));item.append(b);list.append(item);});center.append(list);
      const advanced=el('details','rec-advanced');advanced.open=state.json!==null;advanced.append(el('summary','','高级 JSON'));const json=el('textarea','rec-json');json.setAttribute('aria-label','剧本高级 JSON');json.value=state.json??JSON.stringify(data,null,2);json.addEventListener('input',()=>state.json=json.value);advanced.append(json,button('应用 JSON',()=>{try{const parsed=JSON.parse(json.value);if(!parsed||Array.isArray(parsed)||typeof parsed!=='object')throw Error('需要一个 JSON 对象。');edit('应用剧本 JSON',()=>{for(const key of Object.keys(data))delete data[key];Object.assign(data,parsed);});}catch(error){message(`JSON 未应用：${error.message}`,'error');}}));center.append(advanced);
      const step=data.steps?.[Math.min(state.selected,(data.steps?.length||1)-1)];
      inspector.append(el('div','rec-eyebrow','STEP INSPECTOR'),el('h2','',step?`操作 ${Math.min(state.selected,data.steps.length-1)+1}`:'选择一个操作'));
      if(step){const change=(key,value)=>edit('修改操作',()=>step[key]=value);inspector.append(field('操作 ID',step.id,value=>change('id',value)),selectField('操作类型',step.op,catalog.operations.map(row=>({id:row.op,label:row.label})),value=>change('op',value)));
        if(step.op.startsWith('pointer.')){inspector.append(field(step.op==='pointer.drag'?'拖动起点':'操作对象',step.target,value=>change('target',value),{list:'rec-targets'}));if(step.op==='pointer.drag')inspector.append(field('释放目标',step.to,value=>change('to',value),{list:'rec-targets'}));}
        if(step.op==='key.press')inspector.append(field('按键',step.target,value=>change('target',value),{placeholder:'Space / Return / Escape'}));
        else if(!step.op.startsWith('pointer.')&&step.op!=='wait.duration')inspector.append(field(step.op==='marker'?'标记名':step.op==='assert.state'?'预期状态摘要':'条件',step.value,value=>change('value',value),{list:'rec-conditions'}));
        inspector.append(field('持续时间（秒）',step.durationSeconds??0,value=>change('durationSeconds',value),{number:true}),field('等待上限（秒）',step.timeoutSeconds??30,value=>change('timeoutSeconds',value),{number:true,positive:true}));
        const tools=el('div','rec-step-tools');const index=data.steps.indexOf(step);tools.append(button('上移',()=>{if(index>0)edit('上移操作',()=>{[data.steps[index-1],data.steps[index]]=[step,data.steps[index-1]];state.selected=index-1;});}),button('下移',()=>{if(index<data.steps.length-1)edit('下移操作',()=>{[data.steps[index+1],data.steps[index]]=[step,data.steps[index+1]];state.selected=index+1;});}),button('复制',()=>edit('复制操作',()=>{const copy=JSON.parse(JSON.stringify(step));copy.id=`${step.id}_copy`;while(data.steps.some(s=>s.id===copy.id))copy.id+='_copy';data.steps.splice(index+1,0,copy);state.selected=index+1;})),button('删除',()=>edit('删除操作',()=>{data.steps.splice(index,1);state.selected=Math.max(0,index-1);}),'danger'));inspector.append(tools);
      }
      const settings=el('details','rec-settings');settings.append(el('summary','','执行设置'));settings.append(selectField('准备状态',data.status||'draft',[{id:'draft',label:'草稿'},{id:'ready',label:'可排练'},{id:'blocked',label:'待完善'}],value=>edit('修改准备状态',()=>data.status=value)),field('待解决说明',data.reason||'',value=>edit('修改待解决说明',()=>data.reason=value),{multiline:true}),field('剧本最长时间（秒）',data.maxDurationSeconds??300,value=>edit('修改运行上限',()=>data.maxDurationSeconds=value),{number:true,positive:true}),field('初态加载上限（秒）',data.initialStateTimeoutSeconds??30,value=>edit('修改初态上限',()=>data.initialStateTimeoutSeconds=value),{number:true,positive:true}),field('无进展上限（秒）',data.stallTimeoutSeconds??30,value=>edit('修改无进展上限',()=>data.stallTimeoutSeconds=value),{number:true,positive:true}));inspector.append(settings,el('p','rec-help','时长控制操作节奏；等待上限防止目标缺失时一直卡住。实机结果以 运行实例 回应为准。'));
      root.append(datalist('rec-targets',[...(catalog.targets||[]),...(status?.runtime?.targets||[])]),datalist('rec-conditions',catalog.conditions||[]));
    }
    function renderJobs() {
      const section=el('section','rec-list-page');section.append(el('h2','','执行任务'),el('p','rec-muted','每次请求拥有独立编号。离开页面不会覆盖前一次执行结果。'));main.append(section);
      const batch=el('details','rec-batch');batch.append(el('summary','','批量排练与拍摄'));const batchList=el('div','rec-batch-list');captureSettings(batch);batch.append(batchList);section.append(batch);
      api('/library').then(items=>{if(!batch.isConnected)return;const eligible=items.filter(item=>['ready','adapted'].includes(item.status));const selected=new Map();for(const item of eligible){const label=el('label','rec-batch-item');const checkbox=el('input');checkbox.type='checkbox';checkbox.setAttribute('aria-label',`选择 ${item.title}`);checkbox.addEventListener('change',()=>{if(checkbox.checked)selected.set(item.name,{name:item.name,revision:item.revision});else selected.delete(item.name);});label.append(checkbox,el('span','',item.title),el('small','rec-muted',validationLabel(item.runtimeValidation)));batchList.append(label);}const controls=el('div','rec-actions');const send=async operation=>{try{if(!selected.size)throw Error('请至少选择一个剧本。');const result=await api('/requests-batch',{operation,items:[...selected.values()],capture:captureOptions()});message(result.ok?`已排入 ${result.accepted.length} 个任务；等待实际执行结果。`:`已接收 ${result.accepted.length} 个任务，随后中断：${result.reason}`,result.ok?'':'error');await poll();}catch(error){message(error.message,'error');}};controls.append(button('选中项排练',()=>send('rehearse')),button('选中项录像',()=>send('capture'),'rec-capture'));batch.append(controls);if(!eligible.length)batchList.append(el('p','rec-muted','没有已编排或可排练的剧本。待完善剧本需先解决缺项。'));}).catch(error=>message(error.message,'error'));
      const jobs=status?.jobs||[];if(!jobs.length)section.append(el('div','rec-empty','还没有执行任务。连接 运行实例 后，从剧本页开始排练或录像。'));
      for(const job of jobs){const row=el('article','rec-job');const identity=el('div');identity.append(el('strong','',job.scenarioId||job.targetRequestId||'停止请求'),el('small','rec-muted',`${job.requestId} · ${job.createdUtc||''}`));row.append(identity,el('span',`rec-tag ${job.status==='failed'?'blocked':''}`,labels[job.status]||job.status));if(['queued','running'].includes(job.status)&&job.operation!=='cancel')row.append(button('停止',async()=>{try{await api('/requests',{operation:'cancel',targetRequestId:job.requestId});await poll();renderMain();}catch(error){message(error.message,'error');}}));row.append(el('p','',job.reason||job.message||''));if(Number.isInteger(job.stepIndex))row.append(el('small','rec-muted',`当前操作：${job.stepIndex+1}`));section.append(row);}
    }
    function renderArtifacts() {
      const section=el('section','rec-list-page');section.append(el('h2','','录像产物'),el('p','rec-muted','真实生成的视频与执行报告。没有产物时不会显示为完成。'));main.append(section);
      api('/artifacts').then(items=>{if(!section.isConnected)return;if(!items.length)section.append(el('div','rec-empty','还没有录像产物。'));for(const item of items){const row=el('a','rec-artifact');row.href=`/api/rec/artifact?path=${encodeURIComponent(item.path)}`;row.target='_blank';row.rel='noopener';row.append(el('span','rec-artifact-icon',/\.(mp4|webm)$/i.test(item.name)?'▶':'↗'),el('span','',item.path),el('small','rec-muted',`${(item.bytes/1048576).toFixed(1)} MB`));section.append(row);}}).catch(error=>message(error.message,'error'));
    }
    async function poll(){try{const prior=JSON.stringify(status?.jobs);status=await api('/status');if(!root.isConnected)return;connection.replaceChildren(el('span',`rec-dot ${status.connected?'online':''}`),el('span','',status.connected?'运行实例 已连接':'运行实例 未连接'));connection.title=status.connected?(status.runtime?.capabilities||[]).join('\n'):status.reason;capability.textContent=status.connected?`运行时能力：${(status.runtime?.capabilities||[]).join(' · ')||'未报告'}`:status.reason;if(state.tab==='jobs'&&prior!==JSON.stringify(status.jobs))renderMain();}catch(error){connection.textContent='连接检查失败';connection.title=error.message;}}
    Promise.all([api('/catalog'),poll()]).then(([value])=>{catalog=value;renderMain();}).catch(error=>message(error.message,'error'));
    const timer=setInterval(()=>{if(!root.isConnected){stopped=true;clearInterval(timer);return;}poll();},2500);
  }
  function readPreset(data){try{return JSON.parse(data.initialStateJson||'{}').presetId||data.presetId||'';}catch{return data.presetId||'';}}
  function summary(step,catalog){const label=id=>(catalog.targets||[]).find(t=>t.id===id)?.label||id;return step.op==='pointer.drag'?`${label(step.target)||'选择骰子'} → ${label(step.to)||'选择目标'}`:step.target?label(step.target):step.value||'画面与动画继续播放';}
  global.FwRecEditor={mount};
}(window));
