// Isolated browser session using the local fictional demo; creates no transaction.
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const base = 'http://localhost:28086';
const headers = {Origin: base, 'X-MySold-Request': '1'};

(async () => {
  const browser = await chromium.launch({headless: true});
  try {
    for (const width of [390, 1440]) {
      const context = await browser.newContext({viewport: {width, height: 900}});
      const page = await context.newPage();
      page.setDefaultTimeout(15000);
      let id;
      const shared = async data => {
        const r = await context.request.post(base+'/api/shared/accounts', {headers, data});
        assert.equal(r.status(), 200);
        return r.json();
      };
      try {
        const login = await context.request.post(base+'/api/auth/login', {
          headers, data: {email: 'demo@mysold.local', password: 'MySold-local-2026!'},
        });
        assert.equal(login.status(), 200);
        const auth = await login.json();
        assert.ok(auth.user, 'This local demo must not have TOTP enabled for the test');
        const name = 'Test transfert UI ' + width;
        id = (await shared({action: 'create', name, currencyCode: 'EUR'})).id;
        await page.route('**/api/auth/session', async route => {
          const r = await route.fetch();
          await route.fulfill({response: r, json: {...await r.json(), mfaRecommended: auth.mfaRecommended}});
        });
        await page.goto(base);
        await page.locator('flt-semantics-placeholder').evaluate(el => el.click());
        await page.getByRole('button', {name: '', exact: true}).first().click();
        await page.keyboard.type('123456', {delay: 80});
        await page.getByRole('button', {name: 'Plus tard', exact: true}).click();
        await page.locator('[flt-semantics-identifier="month-chart-expense"]').waitFor();
        await page.getByRole('button', {name: '', exact: true}).last().click();
        await page.getByRole('button', {name: 'Transfert', exact: true}).click();
        await page.getByRole('button', {name: /^Compte destination/}).click();
        await page.getByText(name, {exact: true}).last().click();
        const amount = page.getByRole('textbox', {name: /Montant/});
        await amount.click();
        await page.waitForTimeout(250); // Wait for Flutter to attach the active editor.
        await amount.pressSequentially('25', {delay: 80});
        const output = path.resolve(__dirname, '../../../test-results');
        await fs.mkdir(output, {recursive: true});
        await page.screenshot({path: path.join(output, 'shared-transfer-options-'+width+'.png')});
        await page.route('**/api/shared/transfers', route => route.fulfill({json: {ok: true}}));
        const sent = page.waitForRequest(r => r.url().endsWith('/api/shared/transfers'));
        await page.getByRole('button', {name: 'Enregistrer', exact: true}).click();
        const data = (await sent).postDataJSON();
        assert.equal(data.accountId, id);
        assert.equal(data.direction, 'to-shared');
        assert.equal(data.amountCents, 2500);
        assert.equal(data.action, 'create');
        assert.ok(data.personalAccountId && !data.personalAccountId.startsWith('shared:'));
        await page.getByRole('button', {name: /^Compte destination/}).waitFor({state: 'hidden'});
        console.log('Transfer options and TOTP reminder: ' + width + 'px OK');
      } catch (error) {
        console.error(await page.locator('body').ariaSnapshot());
        throw error;
      } finally {
        if (id) await shared({action: 'delete', accountId: id});
        await context.close();
      }
    }
  } finally { await browser.close(); }
})().catch(error => {console.error(error); process.exitCode = 1;});
