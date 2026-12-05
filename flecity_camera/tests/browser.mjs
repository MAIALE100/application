// Real Chromium NUI/IndexedDB checks; game callbacks are mocked.
// Node 22+ and a local Chromium executable are required. No npm dependencies.
import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {spawn} from 'node:child_process';
import {mkdtemp,readFile,rm,writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {resolve,dirname,extname} from 'node:path';
import {fileURLToPath} from 'node:url';

const web=resolve(dirname(fileURLToPath(import.meta.url)),'../web');
const profile=await mkdtemp(resolve(tmpdir(),'flecity-camera-test-'));
const server=createServer(async(req,res)=>{
  try {
    const name=new URL(req.url,'http://localhost').pathname;
    const path=resolve(web,'.'+(name==='/'?'/index.html':name));
    if (!path.startsWith(web+'/')) {res.writeHead(403).end();return;}
    const content=await readFile(path);
    res.setHeader('Content-Type',({'.html':'text/html','.js':'text/javascript','.css':'text/css'})[extname(path)]||'application/octet-stream');
    res.end(content);
  } catch {res.writeHead(404).end();}
});
await new Promise((r,j)=>{server.once('error',j);server.listen(0,'127.0.0.1',r);});
const chrome=spawn(process.env.CHROMIUM_BIN||'chromium',[
  '--headless','--no-sandbox','--disable-dev-shm-usage','--no-first-run',
  '--remote-debugging-port=0','--user-data-dir='+profile,'about:blank'
],{stdio:'ignore'});
let chromeError;
chrome.on('error',error=>{chromeError=error;});
let socket;
try {
  let port;
  for(let i=0;i<100;i++){
    if (chromeError) throw chromeError;
    try {port=(await readFile(resolve(profile,'DevToolsActivePort'),'utf8')).split('\n')[0];break;}
    catch {await new Promise(r=>setTimeout(r,100));}
  }
  assert(port,'Chromium did not start');
  const pages=await (await fetch('http://127.0.0.1:'+port+'/json/list')).json();
  socket=new WebSocket(pages[0].webSocketDebuggerUrl);
  await new Promise((r,j)=>{socket.onopen=r;socket.onerror=j;});
  let id=0;const waiting=new Map(),exceptions=[];
  socket.onmessage=event=>{
    const data=JSON.parse(event.data);
    if (data.method==='Runtime.exceptionThrown') exceptions.push(data.params.exceptionDetails.text);
    if (!data.id) return;
    const item=waiting.get(data.id);waiting.delete(data.id);
    if(data.error)item.reject(new Error(data.error.message));else item.resolve(data.result);
  };
  const cdp=(method,params={})=>new Promise((resolve,reject)=>{
    const request=++id;waiting.set(request,{resolve,reject});
    socket.send(JSON.stringify({id:request,method,params}));
  });
  const evaluate=async expression=>{
    const result=await cdp('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});
    if(result.exceptionDetails)throw new Error(JSON.stringify(result.exceptionDetails));
    return result.result.value;
  };
  const until=async(expression)=>{
    for(let i=0;i<100;i++){if(await evaluate(expression))return;await new Promise(r=>setTimeout(r,50));}
    throw new Error('Timed out: '+expression);
  };
  await cdp('Page.enable');await cdp('Runtime.enable');
  await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`
    window.GetParentResourceName=()=> 'flecity_camera';
    window.requests=[];
    window.confirm=()=>true;
    let settings={fov:55,focus:5,focusWidth:2,blur:0,exposure:0,saturation:1,warmth:0,filter:'natural'},editing=false;
    const send=(action,data={})=>window.postMessage({action,data},'*');
    const state=()=>send('state',{settings,editing,capturing:false,screenshot:true});
    window.fetch=async(url,options)=>{
      const name=url.split('/').pop(),data=JSON.parse(options.body);
      requests.push({name,data});
      if(name==='ready'){setTimeout(()=>{send('open');state();},0);}
      if(name==='edit'){editing=!editing;state();}
      if(name==='close')send('close');
      if(name==='update'){Object.assign(settings,data);state();}
      if(name==='capture')send('captureStart',{id:'browser-1'});
      if(name==='overlayHidden'){
        window.overlayWasHidden=getComputedStyle(document.getElementById('camera')).visibility==='hidden';
        const canvas=document.createElement('canvas');canvas.width=32;canvas.height=24;
        canvas.getContext('2d').fillRect(0,0,32,24);
        setTimeout(()=>{send('captureEnd');send('photo',{image:canvas.toDataURL('image/jpeg'),settings});},20);
      }
      return {ok:true,json:async()=>({ok:true,settings:{...settings}})};
    };
  `});
  const origin='http://127.0.0.1:'+server.address().port;
  await cdp('Emulation.setDeviceMetricsOverride',{width:1920,height:1080,deviceScaleFactor:1,mobile:false});
  await cdp('Page.navigate',{url:origin});
  await until("document.getElementById('camera') && !document.getElementById('camera').hidden");
  assert.equal(await evaluate("document.getElementById('panel').hidden"),true);
  await evaluate("document.getElementById('settings').click()");
  await until("!document.getElementById('panel').hidden");
  assert.equal(await evaluate("document.querySelectorAll('input[data-setting]').length"),7);
  for(const [width,height] of [[1920,1080],[1280,720],[960,600]]){
    await cdp('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:false});
    assert(await evaluate(`(()=>{const r=document.getElementById('panel').getBoundingClientRect();return r.left>=0&&r.right<=innerWidth&&r.top>=0&&r.bottom<=innerHeight;})()`));
    assert(await evaluate("document.getElementById('panel').scrollWidth<=document.getElementById('panel').clientWidth"),'panel overflows horizontally');
  }
  await cdp('Emulation.setDeviceMetricsOverride',{width:1920,height:1080,deviceScaleFactor:1,mobile:false});
  await evaluate(`for(const [key,value] of [['fov',40],['exposure',0.75],['blur',0.65]]){const el=document.getElementById(key);el.value=value;el.dispatchEvent(new Event('input'));}`);
  await until("requests.some(r=>r.name==='update' && r.data.fov===40 && r.data.exposure===0.75)");
  assert.equal(await evaluate("document.getElementById('blur-value').textContent"),'65%');
  await evaluate("document.querySelector('[data-filter=mono]').click()");
  await until("document.querySelector('[data-filter=mono]').getAttribute('aria-pressed')==='true'");
  await evaluate("document.getElementById('shutter').click()");
  await until("document.getElementById('photo-count').textContent==='1'");
  assert(await evaluate("window.overlayWasHidden"),'screenshot requested before UI hidden');
  assert.equal(await evaluate("document.body.classList.contains('capturing')"),false);
  await evaluate("document.getElementById('album-toggle').click()");
  await until("document.querySelectorAll('#photos figure').length===1");
  await evaluate("document.querySelector('.photo-open').click()");
  assert(await evaluate("document.getElementById('photo-viewer').open"));
  await evaluate("document.getElementById('viewer-close').click()");
  await evaluate("document.querySelector('figcaption button').click()");
  assert(await evaluate("document.getElementById('delete-confirm').open"));
  await evaluate("document.getElementById('delete-cancel').click()");
  assert.equal(await evaluate("document.querySelectorAll('#photos figure').length"),1);
  await evaluate("document.querySelector('figcaption button').click();document.getElementById('delete-yes').click()");
  await until("document.querySelectorAll('#photos figure').length===0");
  const result=await evaluate(`(async()=>{
    const store=new CameraGallery(),canvas=document.createElement('canvas');
    canvas.width=32;canvas.height=24;
    const jpeg=canvas.toDataURL('image/jpeg');
    let rejected=false;
    try{await store.add('data:text/html,<script>',{});}catch{rejected=true;}
    for(let i=0;i<13;i++)await store.add(jpeg,{fov:20+i});
    const rows=await store.list();
    let unavailable=false;
    try{await new CameraGallery(null).list();}catch{unavailable=true;}
    return {count:rows.length,rejected,unavailable,oldest:rows.at(-1).settings.fov,newest:rows[0].settings.fov};
  })()`);
  assert.deepEqual(result,{count:12,rejected:true,unavailable:true,oldest:21,newest:32});
  await cdp('Page.reload');
  await until("document.getElementById('photo-count').textContent==='12'");
  await evaluate("document.getElementById('settings').click()");
  await until("!document.getElementById('panel').hidden");
  if(process.env.CAMERA_TEST_SCREENSHOT){
    await evaluate("document.body.style.background='linear-gradient(140deg,#6d8582,#31453d 58%,#191f1b)'");
    const shot=await cdp('Page.captureScreenshot',{format:'png'});
    await writeFile(process.env.CAMERA_TEST_SCREENSHOT,Buffer.from(shot.data,'base64'));
  }
  await evaluate("document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))");
  await until("document.getElementById('camera').hidden");
  assert.equal(await evaluate("document.getElementById('photo-viewer').open"),false);
  assert.deepEqual(exceptions,[]);
  console.log('Flecity Camera browser: PASS (3 viewports, settings, capture handshake, IndexedDB persistence/cap/deletion, modal and cleanup)');
} finally {
  socket?.close();chrome.kill();
  await new Promise(r=>{if(!chrome.pid||chrome.exitCode!==null)r();else chrome.once('exit',r);});
  server.close();await rm(profile,{recursive:true,force:true});
}
