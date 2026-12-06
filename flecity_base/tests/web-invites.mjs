// Optional browser regression: FLECITY_PLAYWRIGHT_MODULE points to Playwright.
import assert from "node:assert/strict";
import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "web");
const moduleName = process.env.FLECITY_PLAYWRIGHT_MODULE;
const { chromium } = await import(moduleName ? pathToFileURL(moduleName).href : "playwright");
const files = {"/":"index.html", "/index.html":"index.html", "/app.css":"app.css", "/app.js":"app.js", "/icon.webp":"icon.webp"};
const types = {html:"text/html", css:"text/css", js:"text/javascript", webp:"image/webp"};
const server = createServer((req, res) => {
  const name = files[new URL(req.url, "http://localhost").pathname];
  if (!name) { res.writeHead(404).end(); return; }
  const body = readFileSync(join(root, name));
  res.writeHead(200, {"Content-Type":types[name.split(".").at(-1)]}).end(body);
});
await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));

let browser;
try {
  browser = await chromium.launch({headless:true, channel:process.env.FLECITY_BROWSER_CHANNEL || undefined});
  const page = await browser.newPage({viewport:{width:390,height:844}});
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  let mode = "invitee", joined = false, declined = false, sent = "", bootstrapCalls = 0;
  const personal = {id:1,name:"MY SPACE",icon:"👤",workspace_type:"personal",role:"owner",is_personal:1};
  const shared = {id:7,name:"Shared BASE",icon:"📁",workspace_type:"team",role:"member",is_personal:0};
  const owner = {...shared,role:"owner"};
  const overview = {ok:true,metrics:{notes:0,stock:0,lowStock:0,openTasks:0,overdueTasks:0,balance:0},recentNotes:[],recentTasks:[],recentStock:[],recentMoney:[]};
  await page.route("https://flecity_base/flecityBase:callback", async route => {
    const {action,payload} = JSON.parse(route.request().postData() || "{}");
    let data;
    if (action === "bootstrap") { bootstrapCalls++; data = {ok:true,user:{citizenid:"INVITEE",name:"Invitee"},access:{},appVersion:"0.11.0-dev",workspaces:mode==="owner"?[owner]:joined?[personal,shared]:[personal],invites:mode==="invitee"&&!joined&&!declined?[{id:41,workspace_id:7,workspace_name:"Shared BASE",workspace_icon:"📁"}]:[]}; }
    else if (action === "workspaceGet") data = {ok:true,workspace:mode==="owner"?owner:Number(payload.workspaceId)===7?shared:personal,members:[]};
    else if (action === "workspaceOverview") data = overview;
    else if (action === "inviteAccept") { joined = true; data = {ok:true,workspaces:[personal,shared],invites:[]}; }
    else if (action === "inviteDecline") { declined = true; data = {ok:true,invites:[]}; }
    else if (action === "workspaceInvite") { sent = payload.citizenid; data = {ok:true,inviteId:42}; }
    else data = {ok:false,error:"UNEXPECTED_ACTION"};
    await route.fulfill({status:200,contentType:"application/json",body:JSON.stringify(data)});
  });
  const url = `http://127.0.0.1:${server.address().port}/`;
  await page.goto(url);
  await page.getByText("届いている招待").waitFor();
  assert.match(await page.locator('[data-tab="members"]').textContent(), /\(1\)/);
  if (process.env.FLECITY_SCREENSHOT_DIR) {
    await page.setViewportSize({width:1440,height:900});
    await page.screenshot({path:join(process.env.FLECITY_SCREENSHOT_DIR,'base-invite-large.png'),fullPage:true});
    await page.setViewportSize({width:390,height:844});
  }
  await page.locator('[data-action="accept-invite"]').first().click();
  await page.locator('.workspace-pill.active').getByText('Shared BASE').waitFor();
  assert.equal(bootstrapCalls, 1, 'acceptance should reuse the server response');
  assert.equal(await page.locator('[data-tab="overview"]').getAttribute('class'), 'active');
  assert(!/\(1\)/.test(await page.locator('[data-tab="members"]').textContent()));
  assert.equal(await page.locator('[data-action="accept-invite"]').count(), 0);

  await page.setViewportSize({width:1440,height:900});
  const desktop = await page.evaluate(() => ({columns:getComputedStyle(document.querySelector('.content')).gridTemplateColumns.split(' ').length,width:document.querySelector('.app').getBoundingClientRect().width,overflow:document.documentElement.scrollWidth>document.documentElement.clientWidth}));
  assert.equal(desktop.columns, 2);
  assert(desktop.width <= 1280 && !desktop.overflow);
  if (process.env.FLECITY_SCREENSHOT_DIR) await page.screenshot({path:join(process.env.FLECITY_SCREENSHOT_DIR,'base-large.png'),fullPage:true});

  await page.setViewportSize({width:390,height:844});
  const mobile = await page.evaluate(() => ({columns:getComputedStyle(document.querySelector('.content')).gridTemplateColumns.split(' ').length,overflow:document.documentElement.scrollWidth>document.documentElement.clientWidth}));
  assert.equal(mobile.columns, 1);
  assert(!mobile.overflow);
  if (process.env.FLECITY_SCREENSHOT_DIR) await page.screenshot({path:join(process.env.FLECITY_SCREENSHOT_DIR,'base-phone.png'),fullPage:true});

  mode = "owner";
  await page.goto(url);
  await page.locator('[data-tab="members"]').click();
  await page.locator('[data-action="invite"]').click();
  await page.locator('#modal .modal-actions button[value="cancel"]').click();
  assert.equal(await page.locator('#modal').evaluate(dialog => dialog.open), false,
    'Cancel must close an invite with an empty required CSN');
  await page.locator('[data-action="invite"]').click();
  await page.locator('#modal .modal-head button[value="cancel"]').click();
  assert.equal(await page.locator('#modal').evaluate(dialog => dialog.open), false,
    '× must close an invite with an empty required CSN');
  assert.equal(sent, '', 'closing the invite must not send it');
  await page.locator('[data-action="invite"]').click();
  await page.locator('input[name="citizenid"]').fill('INVITEE');
  await page.locator('#modalSave').click();
  assert.equal(sent, 'INVITEE');

  mode = "invitee"; joined = false; declined = false;
  await page.goto(url);
  await page.getByText("届いている招待").waitFor();
  const beforeDecline = bootstrapCalls;
  await page.locator('[data-action="decline-invite"]').first().click();
  await page.locator('[data-action="accept-invite"]').waitFor({state:'detached'});
  assert.equal(bootstrapCalls, beforeDecline, 'decline should reuse the server response');
  assert.equal(await page.locator('[data-action="accept-invite"]').count(), 0);
  assert.deepEqual(errors, []);
  console.log("BASE virtual web invite and large-screen regression: PASS");
} finally {
  if (browser) await browser.close();
  await new Promise(resolve => server.close(resolve));
}
