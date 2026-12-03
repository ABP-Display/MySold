// Real release UI with isolated mock authentication responses and fictional data.
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const base = 'http://localhost:28086';
async function type(field, value) {
  await field.click();
  await field.page().waitForTimeout(200);
  await field.press('ControlOrMeta+A');
  await field.page().waitForTimeout(100);
  await field.press('Backspace');
  await field.page().waitForTimeout(100);
  await field.pressSequentially(value, {delay: 60});
  await field.page().waitForTimeout(100);
  assert.equal(await field.inputValue(), value);
}

(async () => {
  const browser = await chromium.launch({headless: true});
  let currentPage;
  try {
    for (const width of [390, 1440]) {
      const context = await browser.newContext({viewport: {width, height: 900}});
      const page = await context.newPage();
      page.setDefaultTimeout(10000);
      currentPage = page;
      const errors = [];
      page.on('pageerror', e => errors.push(e.message));
      const steps = [];
      await page.route('**/api/auth/recovery/*', route => {
        const step = route.request().url().split('/').pop();
        const data = route.request().postDataJSON();
        steps.push(step);
        if (step === 'complete') assert.equal(data.password, data.confirmation);
        return route.fulfill({json: step === 'complete' ? {ok: true} : {
          challenge: step + '-test-ticket', ...(step === 'start' ? {phoneHint: '06******78'} : {}),
        }});
      });
      await page.goto(base);
      await page.locator('flt-semantics-placeholder').evaluate(el => el.click());
      const reset = page.getByRole('button', {name: /Mot de passe oubli/});
      assert.equal(await page.getByText('En continuant, vous acceptez les', {exact: true}).count(), 0);
      await reset.click();
      await type(page.getByRole('textbox').first(), 'fiction@example.test');
      await page.getByRole('button', {name: 'Continuer', exact: true}).click();
      await page.getByText('Saisissez le numéro associé au compte : 06******78', {exact: true}).waitFor();
      await type(page.getByRole('textbox', {name: 'Téléphone', exact: true}), '0612345678');
      await page.getByRole('button', {name: 'Continuer', exact: true}).click();
      await type(page.getByRole('textbox', {name: 'Code PIN', exact: true}), '123456');
      await page.getByRole('button', {name: 'Continuer', exact: true}).click();
      await type(page.getByRole('textbox', {name: 'Code à 6 chiffres', exact: true}), '654321');
      await page.getByRole('button', {name: 'Continuer', exact: true}).click();
      await page.getByRole('button', {name: 'Enregistrer', exact: true}).waitFor();
      const fields = page.getByRole('textbox');
      await type(fields.nth(0), 'New-example-password-123!');
      await type(fields.nth(1), 'Different-password');
      await page.getByRole('button', {name: 'Enregistrer', exact: true}).click();
      await page.getByText('Les mots de passe ne correspondent pas.', {exact: true}).last().waitFor();
      assert.deepEqual(steps, ['start', 'phone', 'pin', 'totp']);
      const output = path.resolve(__dirname, '../../../test-results');
      await fs.mkdir(output, {recursive: true});
      await page.screenshot({path: path.join(output, 'password-recovery-' + width + '.png')});
      await type(fields.nth(1), 'New-example-password-123!');
      await page.getByRole('button', {name: 'Enregistrer', exact: true}).click();
      await reset.waitFor();
      assert.deepEqual(steps, ['start', 'phone', 'pin', 'totp', 'complete']);
      await page.route('**/api/auth/login', route => route.fulfill({
        json: {password_change_required: true, challenge: 'temporary-password-ticket'},
      }));
      await type(page.getByRole('textbox').nth(0), 'fiction@example.test');
      await type(page.getByRole('textbox').nth(1), 'Temporary-example-123!');
      await page.getByRole('button', {name: 'Se connecter', exact: true}).click();
      await page.getByRole('button', {name: 'Enregistrer', exact: true}).waitFor();
      assert.equal(await page.getByRole('textbox').count(), 2);
      assert.deepEqual(errors, []);
      console.log('Recovery release UI: ' + width + 'px OK');
      await context.close();
    }
  } catch (error) {
    if (currentPage) console.error(await currentPage.locator('body').ariaSnapshot());
    throw error;
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
