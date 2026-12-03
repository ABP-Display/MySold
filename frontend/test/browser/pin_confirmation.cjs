// Checks the local fictional demo without changing its PIN or financial data.
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const base = 'http://localhost:28086';
const headers = {Origin:base,'X-MySold-Request':'1'};

async function type(page, field, value) {
  await field.click();
  await page.waitForTimeout(200);
  await field.press('ControlOrMeta+A');
  await page.waitForTimeout(100);
  await field.press('Backspace');
  await page.waitForTimeout(100);
  await field.pressSequentially(value,{delay:50});
  await page.waitForTimeout(100);
}

(async()=>{
  const browser = await chromium.launch({headless:true});
  const output = path.resolve(__dirname,'../../../test-results/pin-confirmation');
  await fs.mkdir(output,{recursive:true});
  try {
    for (const width of [390,1440]) {
      const context = await browser.newContext({viewport:{width,height:900},isMobile:width===390,hasTouch:width===390,serviceWorkers:'block'});
      const page = await context.newPage();
      const errors = [];
      page.on('pageerror',error=>errors.push(error.message));
      page.setDefaultTimeout(15000);
      try {
        const login = await context.request.post(base+'/api/auth/login',{headers,data:{email:'demo@mysold.local',password:'MySold-local-2026!'}});
        assert.equal(login.status(),200);
        assert.ok((await login.json()).user,'The fictional local demo must not have TOTP enabled for this test');
        await page.goto(base);
        await page.locator('flt-semantics-placeholder').evaluate(el=>el.click());
        await page.getByRole('button',{name:'',exact:true}).first().click();
        await page.waitForTimeout(200);
        await page.keyboard.type('123456',{delay:80});
        const later = page.getByRole('button',{name:'Plus tard',exact:true});
        await later.waitFor({timeout:4000}).catch(()=>{});
        if (await later.isVisible()) await later.click();
        await page.getByRole('heading',{name:'Budget mensuel',exact:true}).waitFor();
        await page.getByRole('button',{name:'Profil',exact:true}).click();
        await page.getByRole('button',{name:/^Param/}).first().click();
        await page.getByRole('button',{name:/^Sécurité et confidentialité/}).click();
        const pin = page.getByRole('textbox',{name:'Code PIN',exact:true});
        const confirm = page.getByRole('button',{name:'Confirmer',exact:true});
        await pin.waitFor();
        assert.ok(await confirm.isDisabled());
        await type(page,pin,'123');
        assert.ok(await confirm.isDisabled());
        await page.screenshot({path:path.join(output,'pin-'+width+'.png')});
        await type(page,pin,'000000');
        assert.ok(await confirm.isEnabled());
        await pin.press('Enter');
        await page.getByText('PIN incorrect',{exact:true}).first().waitFor();
        await page.screenshot({path:path.join(output,'pin-error-'+width+'.png')});
        await context.grantPermissions(['clipboard-read','clipboard-write']);
        await page.evaluate(()=>navigator.clipboard.writeText('123456'));
        await pin.click();
        await page.waitForTimeout(200);
        await pin.press('ControlOrMeta+A');
        await pin.press('ControlOrMeta+V');
        await page.waitForTimeout(200);
        assert.equal(await pin.inputValue(),'123456');
        await confirm.click();
        await page.getByText(/CSV des données personnelles/).waitFor();
        await page.getByText(/Exporter mes donn/).last().click();
        await page.getByRole('textbox',{name:'Code PIN',exact:true}).waitFor();
        await page.getByRole('button',{name:'Annuler',exact:true}).click();
        await page.getByText(/CSV des données personnelles/).waitFor();
        assert.deepEqual(errors,[],'No browser exception while opening, validating or closing a PIN request');
        console.log('PIN '+width+'px: partial code disabled, wrong code refused, paste and correct code accepted, cancellation OK');
      } catch(error) {
        console.error(await page.locator('body').ariaSnapshot());
        throw error;
      } finally {
        await context.request.post(base+'/api/auth/logout',{headers}).catch(()=>{});
        await context.close();
      }
    }
  } finally { await browser.close(); }
})().catch(error=>{console.error(error);process.exitCode=1;});
