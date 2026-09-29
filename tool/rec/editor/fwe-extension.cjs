'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { createRepository, normalizeScenario, validateScenario } = require('./repository.cjs');

module.exports = function registerRecEditor(fwe, options) {
  const repositories = new Map();
  const repository = app => {
    const key = app.workspaceDir;
    if (!repositories.has(key)) repositories.set(key, createRepository({ ...options, workspace: key }));
    return repositories.get(key);
  };
  fwe.registerSource('fw-rec-scenarios', {
    list: ctx => repository(ctx.app).list().map(row => ({ ...row, label: row.title, exists: true })),
    read: (ctx, name) => repository(ctx.app).read(name),
    write: (ctx, name, payload) => repository(ctx.app).save(name, payload.data, payload),
    create: (ctx, payload) => repository(ctx.app).save(payload.name, { ...normalizeScenario(payload.data || ctx.domain.defaults.data), id: path.basename(payload.name, '.json') }, { createOnly: true })
  });
  fwe.registerSource('fw-rec-presets', {
    list: ctx => repository(ctx.app).presets().map(row => ({ ...row, label: row.title, exists: true })),
    read: (ctx, name) => repository(ctx.app).readPreset(name),
    write: (ctx, name, payload) => repository(ctx.app).savePreset(name, payload.data, payload),
    create: (ctx, payload) => repository(ctx.app).savePreset(payload.name, { ...(payload.data || ctx.domain.defaults.data), id: path.basename(payload.name, '.json') }, { createOnly: true })
  });
  fwe.registerApi('/api/rec', async ({ app, req, res, url, sendJson, sendText, readBody, parseJson }) => {
    const repo = repository(app); const route = url.pathname.slice('/api/rec'.length);
    if (req.method === 'GET' && route.startsWith('/assets/')) {
      const name = route.slice('/assets/'.length);
      if (!['workbench.js', 'workbench.css'].includes(name)) return sendJson(404, { error: '资源不存在。' });
      return sendText(200, fs.readFileSync(path.join(__dirname, name), 'utf8'), name.endsWith('.css') ? 'text/css; charset=utf-8' : 'application/javascript; charset=utf-8');
    }
    if (req.method === 'GET' && route === '/catalog') return sendJson(200, repo.catalog());
    if (req.method === 'GET' && route === '/library') return sendJson(200, repo.list());
    if (req.method === 'GET' && route === '/status') return sendJson(200, repo.status());
    if (req.method === 'GET' && route === '/artifacts') return sendJson(200, repo.artifacts());
    if (req.method === 'GET' && route === '/artifact') {
      const file = repo.artifactPath(url.searchParams.get('path') || '');
      const types = { '.mp4': 'video/mp4', '.webm': 'video/webm', '.wav': 'audio/wav', '.png': 'image/png', '.json': 'application/json' };
      res.writeHead(200, { 'Content-Type': types[path.extname(file).toLowerCase()] || 'application/octet-stream', 'Content-Length': fs.statSync(file).size, 'Content-Disposition': `inline; filename="${path.basename(file).replace(/[^A-Za-z0-9_.-]/g, '_')}"` });
      fs.createReadStream(file).pipe(res); return true;
    }
    if (req.method === 'POST' && route === '/validate') {
      const body = parseJson(await readBody()); const issues = validateScenario(body.data, options.catalog);
      return sendJson(200, { ok: issues.length === 0, issues });
    }
    if (req.method === 'POST' && route === '/requests') return sendJson(201, repo.request(parseJson(await readBody())));
    if (req.method === 'POST' && route === '/requests-batch') return sendJson(201, repo.batch(parseJson(await readBody())));
    return false;
  });
};
