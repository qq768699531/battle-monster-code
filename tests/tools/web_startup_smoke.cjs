// node tests\tools\web_startup_smoke.cjs <Web export directory> <Chromium executable> <output directory>
// Rendered-frame intervals include browser scheduling/VSync, not a GPU completion/presentation fence.
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const { spawn } = require('node:child_process');

const [webRoot, browserPath, outputPath] = process.argv.slice(2);
if (!webRoot || !browserPath || !outputPath) {
  throw new Error('Expected Web export directory, Chromium executable, and output directory.');
}
const root = path.resolve(webRoot);
const output = path.resolve(outputPath);
const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'battle-monster-web-smoke-'));
fs.mkdirSync(output, { recursive: true });
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
const pending = new Map();
const logs = [];
const result = { phases: {}, frameBudgetMs: 1000 / 60 };
let socket, browser, sequence = 0, failure;
const server = http.createServer((request, response) => {
  const url = new URL(request.url, 'http://localhost');
  const file = path.resolve(root, '.' + decodeURIComponent(url.pathname === '/' ? '/index.html' : url.pathname));
  if (!file.startsWith(root + path.sep)) {
    response.writeHead(403).end();
    return;
  }
  response.setHeader('Cross-Origin-Opener-Policy', 'same-origin');
  response.setHeader('Cross-Origin-Embedder-Policy', 'require-corp');
  response.setHeader('Content-Type', ({
    '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm',
  })[path.extname(file)] || 'application/octet-stream');
  const stream = fs.createReadStream(file);
  stream.on('error', () => response.writeHead(404).end());
  stream.pipe(response);
});

function call(method, params = {}) {
  return new Promise((resolve, reject) => {
    const id = ++sequence;
    pending.set(id, { resolve, reject });
    socket.send(JSON.stringify({ id, method, params }));
  });
}
async function evaluate(expression) {
  if (failure) throw failure;
  const reply = await call('Runtime.evaluate', { expression, returnByValue: true });
  if (reply.exceptionDetails) throw new Error(JSON.stringify(reply.exceptionDetails));
  return reply.result.value;
}
async function until(expression, timeoutMs) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await evaluate(expression)) return;
    await sleep(100);
  }
  throw new Error('Timed out waiting for: ' + expression);
}
async function enter() {
  await call('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13 });
  await sleep(100);
  await call('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13 });
  await sleep(1600);
}
function statistics(values) {
  if (!values.length) return { samples: 0 };
  const sorted = [...values].sort((a, b) => a - b);
  return {
    samples: values.length,
    avg: values.reduce((sum, value) => sum + value, 0) / values.length,
    p95: sorted[Math.ceil(sorted.length * 0.95) - 1],
    p99: sorted[Math.ceil(sorted.length * 0.99) - 1],
    max: sorted.at(-1),
    overBudget: values.filter(value => value > result.frameBudgetMs).length,
    over33ms: values.filter(value => value > 1000 / 30).length,
  };
}
async function collectPhase(name) {
  await evaluate(`window.startupSmoke.phase = ${JSON.stringify(name)}; window.startupSmoke.frames = [];`);
  await until('window.startupSmoke.frames.length >= 300', 40000);
  result.phases[name] = statistics(await evaluate('window.startupSmoke.frames.slice(0, 300)'));
}

async function run() {
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  browser = spawn(browserPath, [
    '--headless=new', '--remote-debugging-port=0', '--no-first-run', '--no-default-browser-check',
    '--window-size=1000,700', '--user-data-dir=' + profile, 'about:blank',
  ], { stdio: 'ignore' });
  browser.on('error', error => { failure = error; });
  const portFile = path.join(profile, 'DevToolsActivePort');
  for (let attempt = 0; attempt < 100 && !fs.existsSync(portFile); attempt++) {
    if (failure) throw failure;
    await sleep(100);
  }
  const port = fs.readFileSync(portFile, 'utf8').split('\n')[0];
  const tabs = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
  socket = new WebSocket(tabs.find(tab => tab.type === 'page').webSocketDebuggerUrl);
  socket.onmessage = event => {
    const message = JSON.parse(event.data);
    if (message.id) {
      const request = pending.get(message.id);
      pending.delete(message.id);
      if (!request) return;
      if (message.error) request.reject(new Error(JSON.stringify(message.error)));
      else request.resolve(message.result);
      return;
    }
    if (!['Runtime.consoleAPICalled', 'Runtime.exceptionThrown', 'Log.entryAdded', 'Inspector.targetCrashed'].includes(message.method)) return;
    logs.push(message);
    const text = JSON.stringify(message.params);
    if (!failure && (message.method === 'Runtime.exceptionThrown' || message.method === 'Inspector.targetCrashed' ||
        /STARTUP_CONTEXT_LOST|STARTUP_SHADER_FAILED|STARTUP_PROGRAM_FAILED|ERROR:/.test(text))) {
      failure = new Error(message.params.args?.map(argument => argument.value || argument.description || '').join(' ') || text);
      for (const request of pending.values()) request.reject(failure);
      pending.clear();
    }
  };
  await new Promise(resolve => { socket.onopen = resolve; });
  await call('Runtime.enable');
  await call('Log.enable');
  await call('Page.enable');
  await call('Page.addScriptToEvaluateOnNewDocument', { source: `
    const probe = window.startupSmoke = {phase:'load', frames:[], draws:0, samplingShaders:0, losses:0};
    document.addEventListener('webglcontextlost', () => { probe.losses++; console.error('STARTUP_CONTEXT_LOST'); }, true);
    const context = WebGL2RenderingContext.prototype;
    const shaderSource = context.shaderSource;
    context.shaderSource = function(shader, source) {
      if (source.includes('m_actor_basis')) probe.samplingShaders++;
      return shaderSource.call(this, shader, source);
    };
    for (const name of ['drawArrays','drawElements','drawArraysInstanced','drawElementsInstanced']) {
      const draw = context[name];
      context[name] = function(...args) { probe.draws++; return draw.apply(this, args); };
    }
    const compile = context.compileShader;
    context.compileShader = function(shader) {
      compile.call(this, shader);
      if (!this.getShaderParameter(shader, this.COMPILE_STATUS)) console.error('STARTUP_SHADER_FAILED', this.getShaderInfoLog(shader));
    };
    const link = context.linkProgram;
    context.linkProgram = function(program) {
      link.call(this, program);
      if (!this.getProgramParameter(program, this.LINK_STATUS)) console.error('STARTUP_PROGRAM_FAILED', this.getProgramInfoLog(program));
    };
    const raf = window.requestAnimationFrame.bind(window);
    let previous, previousPhase;
    window.requestAnimationFrame = callback => raf(timestamp => {
      const before = probe.draws;
      const start = performance.now();
      callback(timestamp);
      if (probe.draws === before) return;
      if (probe.firstDrawMs === undefined) probe.firstDrawMs = performance.now();
      if (previous !== undefined && previousPhase === probe.phase) probe.frames.push(start - previous);
      previous = start;
      previousPhase = probe.phase;
    });
  ` });
  const url = `http://127.0.0.1:${server.address().port}/`;
  await call('Page.navigate', { url });
  await until('window.startupSmoke?.draws > 0', 40000);
  result.firstDrawMs = await evaluate('window.startupSmoke.firstDrawMs');
  await sleep(4000);
  for (let press = 0; press < 7; press++) await enter();
  if (await evaluate('window.startupSmoke.samplingShaders !== 0')) throw new Error('Unexpected field entry before title measurement.');
  await collectPhase('title');
  const title = await call('Page.captureScreenshot');
  fs.writeFileSync(path.join(output, 'title.png'), Buffer.from(title.data, 'base64'));
  const start = Date.now();
  await evaluate("window.startupSmoke.phase = 'startup'; window.startupSmoke.frames = []");
  for (let press = 0; press < 12; press++) {
    await enter();
    if (await evaluate('window.startupSmoke.samplingShaders > 0')) break;
  }
  await until('window.startupSmoke.samplingShaders > 0', 5000);
  result.enterFieldMs = Date.now() - start;
  result.phases.startup = statistics(await evaluate('window.startupSmoke.frames'));
  await sleep(3000);
  await collectPhase('field');
  result.contextLosses = await evaluate('window.startupSmoke.losses');
  result.samplingShaders = await evaluate('window.startupSmoke.samplingShaders');
  const screen = await call('Page.captureScreenshot');
  fs.writeFileSync(path.join(output, 'field.png'), Buffer.from(screen.data, 'base64'));
  if (result.contextLosses) throw new Error('WebGL context lost during startup.');
}

let deadline;
const timeout = new Promise((_, reject) => {
  deadline = setTimeout(() => reject(new Error('Web startup exceeded the 150-second wall-clock limit.')), 150000);
});
Promise.race([run(), timeout]).catch(error => { failure = error; }).finally(async () => {
  if (failure && socket?.readyState === WebSocket.OPEN) {
    const page = await Promise.race([
      call('Runtime.evaluate', { expression: 'JSON.stringify({url:location.href,body:document.body.innerText,phase:window.startupSmoke?.phase,losses:window.startupSmoke?.losses,samplingShaders:window.startupSmoke?.samplingShaders})', returnByValue: true }),
      sleep(1000),
    ]);
    result.failureState = page?.result?.value;
  }
  result.passed = !failure;
  if (failure) result.error = failure.message;
  result.browserWarnings = logs.filter(entry => entry.method === 'Log.entryAdded').length;
  fs.writeFileSync(path.join(output, 'result.json'), JSON.stringify(result, null, 2));
  fs.writeFileSync(path.join(output, 'console.json'), JSON.stringify(logs, null, 2));
  console.log(JSON.stringify(result, null, 2));
  if (socket?.readyState === WebSocket.OPEN) {
    await Promise.race([call('Browser.close').catch(() => {}), sleep(2000)]);
    socket.close();
  }
  browser?.kill();
  server.closeAllConnections();
  server.close();
  clearTimeout(deadline);
  await sleep(1000);
  fs.rmSync(profile, { recursive: true, force: true });
  process.exitCode = Number(Boolean(failure));
});
