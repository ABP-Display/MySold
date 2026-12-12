// Real release UI with isolated mock authentication responses and fictional data.
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const base = process.env.MYSOLD_TEST_URL || 'http://localhost:28086';
async function snapshot(page, width, step) {
  const output = path.resolve(__dirname, '../../../test-results');
  await fs.mkdir(output, {recursive: true});
  await page.screenshot({path: path.join(output, 'recovery-' + step + '-' + width + '.png')});
}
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
  const browser = await chromium.launch({headless: true, ...(process.env.CHROME_EXECUTABLE ? {executablePath: process.env.CHROME_EXECUTABLE, args: ['--no-sandbox']} : {})});
  let currentPage;
  try {
    for (const width of [320, 390, 1440]) {
      const secondFactor = width === 390 ? '654321' : 'ABCDE-12345-FABCD-67890';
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
        if (step !== 'start') assert.equal(data.challenge, ({phone: 'start', pin: 'phone', totp: 'pin', complete: 'totp'})[step] + '-test-ticket');
        if (step === 'pin') assert.equal(data.pin, '123456');
        if (step === 'totp') assert.equal(data.code, secondFactor);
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
      await page.getByText('Retrouvez votre compte', {exact: true}).waitFor();
      await page.getByText('Étape 1 sur 5', {exact: true}).waitFor();
      await snapshot(page, width, 'email');
      await type(page.getByRole('textbox').first(), 'fiction@example.test');
      await page.getByRole('button', {name: 'Continuer', exact: true}).click();
      await page.getByText('06******78', {exact: true}).waitFor();
      await page.getByText('Confirmez le numéro enregistré sur votre compte. Aucun SMS ne sera envoyé.', {exact: true}).waitFor();
      await page.getByText('Étape 2 sur 5', {exact: true}).waitFor();
      await snapshot(page, width, 'phone');
      await type(page.getByRole('textbox', {name: 'Téléphone', exact: true}), '0612345678');
      await page.getByRole('button', {name: 'Vérifier le téléphone', exact: true}).click();
      await page.getByText('Votre code PIN MySold', {exact: true}).waitFor();
      await page.getByText('Votre PIN personnel, pas le code de l’authentificateur.', {exact: true}).waitFor();
      await page.getByText('Étape 3 sur 5', {exact: true}).waitFor();
      assert.equal(await page.locator('input[type=password]:enabled').count(), 0);
      await snapshot(page, width, 'pin');
      await type(page.getByRole('textbox', {name: 'Code PIN', exact: true}), '123');
      await page.getByRole('button', {name: 'Vérifier le PIN', exact: true}).click();
      await page.getByText('Saisissez un code à 6 chiffres.', {exact: true}).waitFor();
      assert.deepEqual(steps, ['start', 'phone']);
      await type(page.getByRole('textbox', {name: 'Code PIN', exact: true}), '123456');
      await page.getByRole('button', {name: 'Vérifier le PIN', exact: true}).click();
      await page.getByText('Vérifiez votre A2F', {exact: true}).waitFor();
      await page.getByText('Étape 4 sur 5', {exact: true}).waitFor();
      await snapshot(page, width, 'totp');
      await type(page.getByRole('textbox', {name: 'Code A2F ou code de secours', exact: true}), secondFactor);
      await page.getByRole('button', {name: 'Vérifier l’A2F', exact: true}).click();
      await page.getByRole('button', {name: 'Enregistrer le mot de passe', exact: true}).waitFor();
      await page.getByText('Étape 5 sur 5', {exact: true}).waitFor();
      await snapshot(page, width, 'password');
      const fields = page.getByRole('textbox');
      await type(fields.nth(0), 'New-example-password-123!');
      await type(fields.nth(1), 'Different-password');
      await page.getByRole('button', {name: 'Enregistrer le mot de passe', exact: true}).click();
      await page.getByText('Les mots de passe ne correspondent pas.', {exact: true}).last().waitFor();
      assert.deepEqual(steps, ['start', 'phone', 'pin', 'totp']);
      const output = path.resolve(__dirname, '../../../test-results');
      await fs.mkdir(output, {recursive: true});
      await page.screenshot({path: path.join(output, 'password-recovery-' + width + '.png')});
      await type(fields.nth(1), 'New-example-password-123!');
      await page.getByRole('button', {name: 'Enregistrer le mot de passe', exact: true}).click();
      await reset.waitFor();
      assert.deepEqual(steps, ['start', 'phone', 'pin', 'totp', 'complete']);
      await page.route('**/api/auth/login', route => route.fulfill({
        json: {password_change_required: true, challenge: 'temporary-password-ticket'},
      }));
      await type(page.getByRole('textbox').nth(0), 'fiction@example.test');
      await type(page.getByRole('textbox').nth(1), 'Temporary-example-123!');
      await page.getByRole('button', {name: 'Se connecter', exact: true}).click();
      await page.getByRole('button', {name: 'Enregistrer le mot de passe', exact: true}).waitFor();
      assert.equal(await page.getByRole('textbox').count(), 2);
      assert.equal(await page.getByText(/Étape [1-5] sur 5/).count(), 0);
      await page.getByRole('button', {name: 'Retour à la connexion', exact: true}).click();
      await reset.waitFor();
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
