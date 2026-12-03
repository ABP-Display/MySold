// Real release UI and real API/DB dedicated to this test. Never uses the local app DB.
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs/promises');
const path = require('node:path');
const {execFileSync} = require('node:child_process');
const base = 'http://localhost:28086';
const apiBase = 'http://127.0.0.1:28088';
const headers = {Origin: base, 'X-MySold-Request': '1'};
const password = 'CSV-isolated-test-2026!';
const stamp = {_type: 'timestamp', value: '2026-01-01T00:15:00.000Z'};
const custom = 'c'.repeat(32), targetCustom = 'd'.repeat(32);
const cat = (id, name, color = 0xff77b8ae) => ({id, name, color, icon: 0xe047});
const output = path.resolve(__dirname, '../../../test-results/csv-roundtrip');
const id = () => crypto.randomBytes(16).toString('hex');
const runId = Date.now().toString(36);
let browser;

async function post(context, route, data) {
  const response = await context.request.post(apiBase+'/api/'+route, {headers, data});
  const value = await response.json();
  assert.equal(response.status(), 200, route+': '+JSON.stringify(value));
  return value;
}
async function getDoc(user, name) {
  return (await post(user.context, 'documents/get', {path: 'users/'+user.uid+(name === 'user' ? '' : '/'+name)})).data;
}
function code(secret) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const bits = [...secret].map(c => alphabet.indexOf(c).toString(2).padStart(5, '0')).join('');
  const bytes = Buffer.from((bits.match(/.{8}/g)||[]).map(b => parseInt(b, 2)));
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(Date.now()/30000)));
  const hash = crypto.createHmac('sha1', bytes).update(counter).digest();
  return String((hash.readUInt32BE(hash[19] & 15) & 0x7fffffff) % 1000000).padStart(6, '0');
}
async function createUser(name, pin, timezoneId) {
  const context = await browser.newContext({viewport:{width:1440,height:1000}, timezoneId, serviceWorkers:'block', acceptDownloads:true});
  const registered = await post(context, 'auth/register', {email:name+'.'+runId+'@csv.example.test', password,
    profile:{firstName:name, phone:'+33 6 12 34 56 78', languageCode:'fr', currencyCode:'EUR', currency:'€',
      pin:crypto.createHash('sha256').update(pin).digest('hex')}});
  const cookie = (await context.cookies(apiBase)).find(c => c.name === 'mysold_session');
  await context.addCookies([{name:cookie.name,value:cookie.value,url:base,httpOnly:true,sameSite:'Strict'}]);
  const page = await context.newPage();
  page.setDefaultTimeout(20000);
  await page.route('**/api/**', async route => {
    const url = new URL(route.request().url());
    try {
      const response = await route.fetch({url:apiBase+url.pathname+url.search});
      await route.fulfill({response});
    } catch (error) {
      if (!page.isClosed()) await route.abort().catch(()=>{});
    }
  });
  return {context,page,uid:registered.user.uid,pin,name};
}
async function enableMfa(user) {
  const setup = await post(user.context, 'auth/mfa/setup', {password});
  const enabled = await post(user.context, 'auth/mfa/enable', {password,code:code(setup.secret)});
  assert.equal(enabled.recovery_codes.length,10);
  return setup.secret;
}
async function commit(user, operations, restore = false) {
  return post(user.context, 'documents/commit', {requestId:id(),restore,
    operations:operations.map(([p,data,action='set']) => ({path:'users/'+user.uid+(p==='user'?'':'/'+p),data,action}))});
}
async function type(page, locator, value) {
  await locator.click();
  await page.waitForTimeout(200);
  await locator.press('ControlOrMeta+A');
  await page.waitForTimeout(100);
  await locator.press('Backspace');
  await page.waitForTimeout(100);
  await locator.pressSequentially(value,{delay:40});
  await page.waitForTimeout(100);
}
async function pinDialog(user) {
  await type(user.page,user.page.getByRole('textbox',{name:'Code PIN',exact:true}),user.pin);
  await user.page.getByRole('button',{name:'Confirmer',exact:true}).click();
}
async function openPrivacy(user) {
  const page = user.page;
  await page.goto(base);
  await page.locator('flt-semantics-placeholder').evaluate(el=>el.click());
  await page.getByRole('button',{name:'',exact:true}).first().click();
  await page.waitForTimeout(200);
  await page.keyboard.type(user.pin,{delay:100});
  await page.getByRole('heading',{name:'Budget mensuel',exact:true}).waitFor();
  await page.getByRole('tab',{name:/^Profil/}).or(page.getByRole('button',{name:'Profil',exact:true})).first().click();
  await page.getByRole('button',{name:/^Param/}).first().click();
  await page.getByRole('button',{name:/^Sécurité et confidentialité/}).click();
  await pinDialog(user);
  await page.getByText(/CSV des données personnelles/).waitFor();
}
async function selectImport(user, file) {
  const page = user.page;
  await page.getByText(/Importer mes donn/).last().click();
  await pinDialog(user);
  const chooser = page.waitForEvent('filechooser');
  await page.getByRole('button',{name:'Choisir le fichier CSV',exact:true}).click();
  await (await chooser).setFiles(file);
}
async function beginImport(user, file, duplicateMode) {
  const page = user.page;
  await selectImport(user,file);
  if (file.endsWith('source.csv')) {
    await page.getByText('Transferts partagés non restaurables',{exact:true}).last().waitFor();
    await page.getByRole('button',{name:'Continuer sans ces transferts',exact:true}).click();
  }
  await page.getByRole('button',{name:'Continuer',exact:true}).click();
  if (duplicateMode) {
    const mode = duplicateMode === 'skip' ? 'Ne pas copier tous les doublons' : 'Tous remplacer les doublons';
    await page.getByRole('button',{name:mode,exact:true}).click();
  }
  await page.getByText(/^Import termin[eé]\.$/).last().waitFor({timeout:60000});
}

(async()=>{
  // Refuse to seed an arbitrary service that happens to listen on the test port.
  const isolated = JSON.parse(execFileSync('docker',['inspect','mysold-csv-check'],{encoding:'utf8'}))[0];
  assert.ok(isolated.Config.Env.includes('POSTGRES_DB=mysold_csv_roundtrip_test'));
  assert.deepEqual(isolated.HostConfig.PortBindings['8000/tcp'],[{HostIp:'127.0.0.1',HostPort:'28088'}]);
  await fs.mkdir(output,{recursive:true});
  browser = await chromium.launch({headless:true});
  const source = await createUser('source','123456','Europe/Paris');
  const target = await createUser('target','654321','America/Los_Angeles');
  const accountName = '  Courant "A", €  ';
  const description = '  Déjeuner, "été"\nDeuxième ligne  ';
  try {
    await commit(source, [
      ['user',{investmentCategories:[cat('other','Autres'),cat(custom,'Métaux source')]},'update'],
      ['accounts/cash',{name:accountName,description:'Compte principal',balance:750}],
      ['accounts/savings',{name:'Épargne',balance:100}],
      ['accounts/holding',{name:'Titres',balance:0,managedByInvestments:true}],
      ['accounts/archived',{name:'Ancien compte',balance:0,archived:true}],
      ['categories/expense',{name:'Courses, "maison"',type:'expense',color:0xff778899}],
      ['categories/income',{name:'Salaire',type:'income'}],
      ['categories/archived',{name:'Ancienne catégorie',type:'expense',archived:true}],
      ['investments/gold',{name:'Or, physique',balance:200,holdingAccountId:'holding',investmentType:custom}],
      ['transactions/expense',{type:'expense',amount:50,date:stamp,description,fromAccountId:'cash',categoryId:'expense',
        details:{at:stamp, reference:{_type:'reference',path:'users/'+source.uid+'/accounts/cash'}, location:{_type:'geoPoint',latitude:48.8,longitude:2.3}}}],
      ['transactions/income',{type:'income',amount:100,date:stamp,description:'Salaire',fromAccountId:'cash',categoryId:'income'}],
      ['transactions/investment',{type:'investment',amount:200,date:stamp,description:'Or',fromAccountId:'cash',toAccountId:'holding',investmentId:'gold'}],
      ['transactions/transfer',{type:'transfer',amount:100,date:stamp,description:'Épargne',fromAccountId:'cash',toAccountId:'savings'}],
      ['annualReferences/'+crypto.createHash('sha256').update('accounts/cash:2026').digest('hex'),{entityPath:'accounts/cash',year:2026,amount:1000}],
      ['balanceEvents/cash',{entityPath:'accounts/cash',kind:'initial',amount:1000,date:stamp}],
    ],true);
    await commit(target, [
      ['user',{investmentCategories:[cat('other','Autres'),cat(targetCustom,'Métaux cible')]},'update'],
      ['accounts/targetholding',{name:'Support cible',balance:0,managedByInvestments:true}],
      ['investments/targetasset',{name:'Actif cible',balance:0,holdingAccountId:'targetholding',investmentType:targetCustom}],
    ]);
    const sourceSecret = await enableMfa(source);
    await enableMfa(target);
    const beforeTarget = await getDoc(target,'user');
    const shared = (await post(source.context,'shared/accounts',{action:'create',name:'Joint',currencyCode:'EUR'})).id;
    await post(source.context,'shared/transfers',{action:'create',accountId:shared,requestId:id(),personalAccountId:'cash',
      direction:'to-shared',amountCents:2500,date:'2026-12-03',utcOffsetMinutes:60});
    await openPrivacy(source);
    await source.page.getByText(/Exporter mes donn/).last().click();
    const download = source.page.waitForEvent('download');
    await pinDialog(source);
    const csvFile = path.join(output,'source.csv');
    await (await download).saveAs(csvFile);
    const csv = await fs.readFile(csvFile,'utf8');
    assert.ok(csv.includes('personal-documents'));
    assert.ok(csv.includes('sharedTransferId'));
    assert.ok(!csv.includes(source.uid));
    assert.ok(!csv.includes(sourceSecret));
    assert.ok(csv.includes('2026-01-01T00:15:00.000Z'));

    await selectImport(source,csvFile);
    await source.page.getByText('Transferts partagés non restaurables',{exact:true}).last().waitFor();
    await source.page.getByRole('button',{name:'Annuler',exact:true}).click();
    await source.page.getByRole('button',{name:'Choisir le fichier CSV',exact:true}).waitFor();
    assert.equal((await getDoc(source,'accounts/cash')).balance,725);
    await source.page.getByRole('button',{name:'Retour',exact:true}).click();
    console.log('Shared transfer warning: cancel leaves data untouched and page usable');

    await openPrivacy(target);
    const invalidFile = path.join(output,'invalid.csv');
    const invalidCsv = csv.replace('"amount","integer","50"','"amount","integer","oops"');
    assert.notEqual(invalidCsv,csv);
    await fs.writeFile(invalidFile,invalidCsv);
    await selectImport(target,invalidFile);
    await target.page.getByText('Import impossible',{exact:true}).last().waitFor();
    assert.equal(await getDoc(target,'transactions/expense'),null);
    assert.equal((await getDoc(target,'user')).firstName,'target');
    await target.page.getByRole('button',{name:'Fermer',exact:true}).click();
    console.log('Malformed numeric CSV: rejected before any document was imported');
    await beginImport(target,csvFile);
    const restored = await getDoc(target,'transactions/expense');
    assert.equal(restored.description,description);
    assert.equal(restored.date.value,stamp.value);
    assert.equal(restored.details.at.value,stamp.value);
    assert.equal(restored.details.reference.path,'users/'+target.uid+'/accounts/cash');
    assert.equal(restored.details.location.latitude,48.8);
    assert.equal((await getDoc(target,'accounts/cash')).name,accountName);
    assert.equal((await getDoc(target,'accounts/cash')).balance,725);
    assert.equal((await getDoc(target,'accounts/holding')).balance,200);
    assert.equal((await getDoc(target,'accounts/archived')).archived,true);
    assert.equal((await getDoc(target,'categories/archived')).archived,true);
    assert.equal((await getDoc(target,'investments/gold')).investmentType,custom);
    const afterTarget = await getDoc(target,'user');
    assert.equal(afterTarget.pin,beforeTarget.pin);
    assert.equal(afterTarget.email,beforeTarget.email);
    assert.deepEqual(new Set(afterTarget.investmentCategories.map(c=>c.id)),new Set(['other',custom,targetCustom]));
    const factor = await target.context.request.get(apiBase+'/api/auth/mfa');
    assert.equal((await factor.json()).enabled,true);
    assert.deepEqual((await post(target.context,'shared/accounts',{action:'list'})).accounts,[]);
    await target.page.screenshot({path:path.join(output,'restored-other-user.png')});
    console.log('CSV real export -> other UID/timezone: data, balances, archives, custom assets, PIN and TOTP OK');

    await commit(source,[['transactions/expense',{description:'LOCAL-KEEP'},'update']]);
    await beginImport(source,csvFile,'skip');
    assert.equal((await getDoc(source,'transactions/expense')).description,'LOCAL-KEEP');
    console.log('CSV same UID, skip all duplicates: OK');
    await openPrivacy(source);
    await beginImport(source,csvFile,'replace');
    assert.equal((await getDoc(source,'transactions/expense')).description,description);
    assert.equal((await post(source.context,'shared/accounts',{action:'detail',accountId:shared})).account.balanceCents,2500);
    console.log('CSV same UID, replace all duplicates: OK; shared ledger untouched');

    const legacyFile = path.join(output,'legacy.csv');
    const legacyRows = [
      ['rowType','documentPath','fieldPath','valueType','value'],
      ['document','users/old-uid/accounts/legacy','','document',''],
      ['field','users/old-uid/accounts/legacy','name','string','Ancien UID'],
      ['field','users/old-uid/accounts/legacy','balance','double','12.34'],
    ];
    await fs.writeFile(legacyFile,legacyRows.map(row=>row.map(cell=>'"'+cell.replaceAll('"','""')+'"').join(',')).join('\r\n'));
    await openPrivacy(target);
    await beginImport(target,legacyFile);
    assert.equal((await getDoc(target,'accounts/legacy')).balance,12.34);
    console.log('Legacy CSV with old absolute UID: restored under the current user');

    const foreign = await target.context.request.post(apiBase+'/api/documents/commit',{headers,data:{
      requestId:id(),restore:true,operations:[{action:'set',path:'users/'+source.uid+'/accounts/intrusion',data:{name:'Forbidden',balance:0}}]}});
    assert.equal(foreign.status(),403);
    const forged = await target.context.request.post(apiBase+'/api/documents/commit',{headers,data:{
      requestId:id(),restore:true,operations:[{action:'set',path:'users/'+target.uid+'/transactions/forged',data:{
        type:'transfer',amount:1,date:stamp,fromAccountId:'cash',toAccountId:'shared:'+shared,sharedTransferId:'forged'}}]}});
    assert.equal(forged.status(),409);
    assert.equal((await getDoc(target,'accounts/cash')).balance,725);
    console.log('API security: foreign UID and forged shared transfer restore rejected, balance unchanged');
  } catch(error) {
    console.error('SOURCE UI:\n'+await source.page.locator('body').ariaSnapshot());
    console.error('TARGET UI:\n'+await target.page.locator('body').ariaSnapshot());
    throw error;
  } finally { await browser.close(); }
})().catch(async error=>{console.error(error);await browser?.close();process.exitCode=1;});
