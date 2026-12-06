// Loopback-only BASE phone/expanded browser flow; all NUI callbacks are synthetic.
import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {readFileSync} from 'node:fs';
import {dirname,join} from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {setTimeout as delay} from 'node:timers/promises';

const root=join(dirname(fileURLToPath(import.meta.url)),'..','web');
const moduleName=process.env.FLECITY_PLAYWRIGHT_MODULE;
const {chromium}=await import(moduleName?pathToFileURL(moduleName).href:'playwright');
const files={'/':'index.html','/index.html':'index.html','/app.css':'app.css','/app.js':'app.js','/screen/index.html':'screen/index.html'};
const server=createServer((req,res)=>{
  const name=files[new URL(req.url,'http://localhost').pathname];
  if(!name){res.writeHead(404).end();return;}
  res.writeHead(200,{'Content-Type':name.endsWith('.html')?'text/html':name.endsWith('.css')?'text/css':'text/javascript'}).end(readFileSync(join(root,name)));
});
await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));

let browser;
try{
  browser=await chromium.launch({headless:true,channel:process.env.FLECITY_BROWSER_CHANNEL||undefined});
  const context=await browser.newContext({viewport:{width:1440,height:900}});
  const errors=[];
  context.on('page',page=>page.on('pageerror',error=>errors.push(error.message)));
  const workspace={id:7,name:'Shared BASE',icon:'📁',workspace_type:'team',role:'owner',is_personal:0};
  const overview={ok:true,metrics:{notes:0,stock:0,lowStock:0,openTasks:0,overdueTasks:0,balance:0},recentNotes:[],recentTasks:[],recentStock:[],recentMoney:[]};
  let openings=0,readies=0,closes=0,holdOverview=false,releaseOverview,overviewStarted;
  async function waitForClose(count){
    for(let i=0;i<100;i++){if(closes>=count)return;await delay(20);}
    assert.fail(`screenClose ${count} was not called`);
  }
  await context.route('https://flecity_base/flecityBase:callback',async route=>{
    const data=JSON.parse(route.request().postData()||'{}');
    let result;
    if(data.action==='bootstrap')result={ok:true,user:{citizenid:'TEST',name:'Test'},access:{},appVersion:'test',workspaces:[workspace],invites:[]};
    else if(data.action==='workspaceGet')result={ok:true,workspace,members:[]};
    else if(data.action==='workspaceOverview'){
      if(holdOverview){overviewStarted?.();await new Promise(resolve=>releaseOverview=resolve);}
      result=overview;
    }
    else if(data.action==='screenOpen'){openings++;result={ok:true,lease:`screen-${openings}`};}
    else if(data.action==='screenReady'){readies++;result={ok:data.surface==='expanded'&&data.lease===`screen-${openings}`};}
    else if(data.action==='screenClose'){closes++;result={ok:data.surface==='expanded'&&data.lease===`screen-${openings}`};}
    else result={ok:false,error:'UNEXPECTED_ACTION'};
    await route.fulfill({status:200,contentType:'application/json',body:JSON.stringify(result)});
  });
  const url=`http://127.0.0.1:${server.address().port}`;
  const host=await context.newPage();
  await host.goto(`${url}/screen/index.html`);
  assert.equal(await host.locator('#screen').isVisible(),false);
  assert.equal(await host.locator('#base').getAttribute('src'),null);
  assert.equal(await host.evaluate(()=>getComputedStyle(document.body).backgroundColor),'rgba(0, 0, 0, 0)');
  const phone=await context.newPage();
  await phone.setViewportSize({width:390,height:844});
  await phone.goto(`${url}/`);
  await phone.locator('.workspace-pill.active').waitFor();

  // An unsaved modal or an in-flight request must not be abandoned.
  await phone.locator('#newWorkspaceBtn').click();
  await phone.evaluate(()=>document.querySelector('#screenOpenBtn').click());
  assert.equal(openings,0);
  await phone.locator('#modal').evaluate(dialog=>dialog.close());
  holdOverview=true;
  const started=new Promise(resolve=>overviewStarted=resolve);
  await phone.locator('#refreshBtn').click();
  await started;
  await phone.evaluate(()=>document.querySelector('#screenOpenBtn').click());
  assert.equal(openings,0);
  holdOverview=false;releaseOverview();
  await delay(100);

  await phone.locator('#screenOpenBtn').click();
  assert.equal(openings,1);
  await phone.waitForFunction(()=>document.querySelector('.app').inert);
  assert.equal(await phone.locator('.app').evaluate(el=>el.inert),true);
  await host.evaluate(()=>window.postMessage({type:'baseScreenOpen',lease:'screen-1',workspaceId:7,tab:'members'},location.origin));
  await host.locator('#screen').waitFor({state:'visible'});
  assert.equal(readies,1);
  const expanded=host.frameLocator('#base');
  await expanded.locator('.workspace-pill.active').waitFor();
  assert.equal(await expanded.locator('#screenOpenBtn').isVisible(),false);
  assert.equal(await expanded.locator('[data-tab="members"]').getAttribute('class'),'active');
  const columns=await expanded.locator('.content').evaluate(el=>getComputedStyle(el).gridTemplateColumns.split(' ').length);
  assert.equal(columns,2);
  if(process.env.FLECITY_SCREENSHOT_DIR)await host.screenshot({path:join(process.env.FLECITY_SCREENSHOT_DIR,'base-expanded-screen.png')});

  // Forged or stale iframe messages cannot reassign a screen lease.
  await host.evaluate(()=>window.dispatchEvent(new MessageEvent('message',{data:{type:'baseScreenLoaded',lease:'stale'},origin:location.origin,source:document.querySelector('#base').contentWindow})));
  assert.equal(readies,1);
  await expanded.locator('#newWorkspaceBtn').click();
  await host.locator('#returnBtn').click();
  await host.getByText('入力を保存またはキャンセルしてから戻ってください。').waitFor();
  assert.equal(closes,0);
  await expanded.locator('#modal').evaluate(dialog=>dialog.close());
  await host.locator('#returnBtn').click();
  await waitForClose(1);
  assert.equal(closes,1);
  await host.evaluate(()=>window.postMessage({type:'baseScreenHide'},location.origin));
  await host.locator('#screen').waitFor({state:'hidden'});
  assert.equal(await host.locator('#base').getAttribute('src'),'about:blank');
  await phone.evaluate(()=>window.postMessage({type:'baseScreenReturn'},location.origin));
  await phone.waitForFunction(()=>!document.querySelector('.app').inert);
  assert.equal(await phone.locator('#screenOpenBtn').isVisible(),true);

  await phone.locator('#screenOpenBtn').click();
  await host.evaluate(()=>window.postMessage({type:'baseScreenOpen',lease:'screen-2',workspaceId:7,tab:'overview'},location.origin));
  await host.locator('#screen').waitFor({state:'visible'});
  await host.frameLocator('#base').locator('body').press('Escape');
  await waitForClose(2);
  assert.equal(closes,2);
  assert.deepEqual(errors,[]);
  await context.close();
  console.log('BASE large-screen virtual browser flow: PASS');
}finally{
  if(browser)await browser.close();
  await new Promise(resolve=>server.close(resolve));
}
