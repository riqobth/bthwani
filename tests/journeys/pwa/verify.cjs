// Verify the exported Customer PWA on an isolated loopback origin.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const os = require('node:os');
const {chromium} = require('playwright');
const role = process.argv[2] || 'customer';
assert.ok(['customer','merchant','operator','captain'].includes(role));
const root = path.resolve(__dirname, `../../../apps/${role}/dist`);
const types = {'.html':'text/html','.js':'text/javascript','.json':'application/json',
  '.webmanifest':'application/manifest+json','.png':'image/png','.ttf':'font/ttf','.css':'text/css'};
const server = http.createServer((req,res)=>{
  const pathname = new URL(req.url,'http://localhost').pathname;
  let file = path.resolve(root, '.' + decodeURIComponent(pathname));
  if (file !== root && !file.startsWith(root + path.sep)) {res.writeHead(403).end();return;}
  if (pathname === '/' || (!path.extname(pathname) && !fs.existsSync(file))) file = path.join(root,'index.html');
  if (!fs.existsSync(file) || !fs.statSync(file).isFile()) {res.writeHead(404).end();return;}
  res.setHeader('Content-Type',types[path.extname(file)] || 'application/octet-stream');
  fs.createReadStream(file).pipe(res);
});
(async()=>{
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  let context;
  const profile = fs.mkdtempSync(path.join(os.tmpdir(),'bthwani-pwa-'));
  try {
    const origin = 'http://127.0.0.1:' + server.address().port;
    context = await chromium.launchPersistentContext(profile,{channel:'chrome',headless:true,chromiumSandbox:true});
    const page = await context.newPage();
    await page.goto(origin);
    await page.evaluate(async()=>{await navigator.serviceWorker.ready;});
    await page.waitForFunction(()=>!!navigator.serviceWorker.controller);
    const manifest = await (await context.request.get(origin + '/pwa/manifest.webmanifest')).json();
    assert.equal(manifest.start_url,'/');
    assert.equal(manifest.display,'standalone');
    for (const icon of manifest.icons) {
      const response = await context.request.get(origin + icon.src);
      assert.equal(response.status(),200);
      const data = await response.body();
      const size = Number(icon.sizes.split('x')[0]);
      assert.equal(data.readUInt32BE(16),size);
      assert.equal(data.readUInt32BE(20),size);
    }
    const prevented = await page.evaluate(()=>{
      const event = new Event('beforeinstallprompt',{cancelable:true});
      Object.assign(event,{prompt:async()=>{},userChoice:Promise.resolve({outcome:'dismissed'})});
      window.dispatchEvent(event);
      return event.defaultPrevented;
    });
    assert.equal(prevented,true);
    if(role!=='operator') {
      const install = page.getByRole('button',{name:role==='merchant'?'تثبيت بثواني للتجار':role==='captain'?'تثبيت بثواني للكابتن':'تثبيت بثواني'});
      await install.waitFor();
      await install.click();
      await install.waitFor({state:'hidden'});
    }
    const cdp = await context.newCDPSession(page);
    const result = await cdp.send('Page.getInstallabilityErrors');
    assert.deepEqual(result.installabilityErrors,[]);
    const cached = await page.evaluate(async()=>{
      const names = await caches.keys();
      return (await Promise.all(names.map(async name=>(await (await caches.open(name)).keys()).map(r=>r.url)))).flat();
    });
    assert.deepEqual(cached,[origin + '/pwa/offline.html']);
    await context.setOffline(true);
    await page.goto(origin + '/store/example');
    await page.getByRole('heading',{name:'لا يوجد اتصال بالإنترنت'}).waitFor();
    await context.setOffline(false);
    await page.reload();
    assert.equal(await page.locator('html').getAttribute('lang'),'ar');
    console.log(`${role} PWA installability, cache isolation, offline deep link and recovery passed.`);
  } finally {
    if(context) await context.close();
    fs.rmSync(profile,{recursive:true,force:true});
    server.close();
  }
})().catch(error=>{console.error(error);process.exitCode=1;});
