// Requires the isolated administration fixture; never run against real accounts.
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const {createHmac} = require('node:crypto');
const base = process.env.MYSOLD_ADMIN_TEST_URL;
if (!base) throw new Error('Set MYSOLD_ADMIN_TEST_URL to the isolated fixture.');
const initial = 'Initial-Admin-123!';
const password = 'Changed-Admin-456!';

async function fill(field, value) {
  await field.fill(value);
  assert.equal(await field.inputValue(), value);
}
async function screenshot(page, name) {
  const output = path.resolve(__dirname, '../../../test-results');
  await fs.mkdir(output, {recursive: true});
  await page.screenshot({path: path.join(output, 'admin-' + name + '.png')});
}
async function semantics(page) {
  await page.locator('input[data-mysold-native-input], [data-mysold-native-selection]').first().waitFor();
  const placeholder = page.locator('flt-semantics-placeholder');
  if (await placeholder.count()) await placeholder.evaluate(el => el.click());
}
function totp(secret) {
  let value = 0, bits = 0; const bytes = [];
  for (const c of secret) {value = (value << 5) | 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'.indexOf(c); bits += 5;
    if (bits >= 8) {bytes.push((value >>> (bits - 8)) & 255); bits -= 8;}}
  const counter = Buffer.alloc(8); counter.writeBigUInt64BE(BigInt(Math.floor(Date.now()/30000)));
  const digest = createHmac('sha1', Buffer.from(bytes)).update(counter).digest();
  return String((digest.readUInt32BE(digest[19] & 15) & 0x7fffffff) % 1000000).padStart(6, '0');
}
async function navigate(page, label) {
  const candidates = [page.getByRole('tab', {name: label, exact: false}),
    page.getByRole('button', {name: label, exact: false}), page.getByLabel(label, {exact: false}),
    page.getByText(label, {exact: true})];
  for (let attempt = 0; attempt < 30; attempt++) {
    for (const candidate of candidates) if (await candidate.count() && await candidate.first().isVisible()) {
      await candidate.first().click(); return;
    }
    await page.waitForTimeout(100);
  }
  throw new Error('Navigation missing: ' + label);
}

(async () => {
  const browser = await chromium.launch({headless: true,
    ...(process.env.CHROME_EXECUTABLE ? {executablePath: process.env.CHROME_EXECUTABLE, args: ['--no-sandbox']} : {}),
  });
  try {
    const context = await browser.newContext({viewport: {width: 1440, height: 1000}});
    const marker = await context.request.get(base + '/__admin_fixture__');
    assert.equal(marker.status(), 200);
    assert.equal((await marker.json()).isolated, true);
    const entry = await context.request.get(base + '/admin', {maxRedirects: 0});
    assert.equal(entry.status(), 302);
    assert.equal(entry.headers().location, '/');
    assert.ok(entry.headers()['x-robots-tag'].includes('noindex'));
    const page = await context.newPage();
    page.setDefaultTimeout(10000);
    const errors = [], calls = [];
    page.on('pageerror', e => errors.push(e.message));
    page.on('request', r => {if (r.url().includes('/api/')) calls.push(r.url().split('/api/')[1]);});
    await page.goto(base + '/admin/');
    await semantics(page);
    assert.equal(new URL(page.url()).pathname, '/');
    await screenshot(page, 'login-desktop');
    await fill(page.getByRole('textbox', {name: 'Adresse e-mail', exact: true}), 'admin@example.test');
    await fill(page.getByRole('textbox', {name: 'Mot de passe', exact: true}), initial);
    await page.getByRole('button', {name: 'Se connecter', exact: true}).click();
    await page.getByRole('heading', {name: 'Sécurisez votre accès administrateur', exact: true}).waitFor();
    assert.equal(calls.includes('admin/overview'), false);
    await fill(page.getByRole('textbox', {name: 'Mot de passe actuel', exact: true}), initial);
    await fill(page.getByRole('textbox', {name: 'Nouveau mot de passe', exact: true}), password);
    await fill(page.getByRole('textbox', {name: 'Confirmer le mot de passe', exact: true}), password);
    await page.getByRole('button', {name: 'Enregistrer et continuer', exact: true}).click();
    await page.getByRole('heading', {name: 'Protégez votre administration', exact: true}).waitFor();
    const key = page.locator('[data-mysold-native-selection]');
    const secret = await key.inputValue();
    assert.equal(calls.includes('admin/overview'), false);
    await page.setViewportSize({width: 390, height: 844});
    await screenshot(page, 'mfa-setup-mobile');
    const cdp = await context.newCDPSession(page);
    await cdp.send('Page.setWebLifecycleState', {state: 'frozen'});
    await cdp.send('Page.setWebLifecycleState', {state: 'active'});
    await page.reload(); await semantics(page);
    assert.equal(await key.inputValue(), secret);
    await fill(page.getByRole('textbox', {name: 'Code à 6 chiffres', exact: true}), totp(secret));
    await page.getByRole('button', {name: 'Activer la 2FA', exact: true}).click();
    await page.getByRole('checkbox', {name: 'J’ai sauvegardé mes codes', exact: true}).waitFor();
    const recoveryCodes = (await key.inputValue()).split('\n');
    assert.equal(recoveryCodes.length, 10);
    await page.reload(); await semantics(page);
    assert.deepEqual((await key.inputValue()).split('\n'), recoveryCodes);
    assert.equal(calls.includes('admin/overview'), false);
    await page.getByRole('checkbox', {name: 'J’ai sauvegardé mes codes', exact: true}).click();
    await page.getByRole('button', {name: 'Ouvrir l’administration', exact: true}).click();
    await page.getByRole('heading', {name: 'Vue d’ensemble', exact: true}).waitFor();
    assert.equal(calls.some(x => x.startsWith('documents/')), false, 'Admin must not load financial documents');
    await screenshot(page, 'dashboard-mobile');
    await page.setViewportSize({width: 1440, height: 1000});
    await screenshot(page, 'dashboard-desktop');
    await navigate(page, 'Comptes utilisateurs');
    await fill(page.getByRole('textbox', {name: 'Rechercher par e-mail', exact: true}), 'alice@');
    await page.getByRole('button', {name: 'Rechercher', exact: true}).click();
    await page.getByText('1–1 sur 1', {exact: true}).waitFor();
    if (await page.getByRole('button', {name: 'Voir le compte', exact: true}).count()) {
      await page.getByRole('button', {name: 'Voir le compte', exact: true}).click();
    }
    await page.getByRole('button', {name: 'Réinitialiser le mot de passe', exact: true}).click();
    await fill(page.getByRole('textbox', {name: 'Mot de passe administrateur', exact: true}), 'Wrong-password');
    await page.getByRole('button', {name: 'Générer le mot de passe', exact: true}).click();
    await page.getByRole('alertdialog').getByText('Mot de passe administrateur incorrect.', {exact: true}).first().waitFor();
    await fill(page.getByRole('textbox', {name: 'Mot de passe administrateur', exact: true}), password);
    await page.getByRole('button', {name: 'Générer le mot de passe', exact: true}).click();
    await page.locator('[data-mysold-native-selection]').waitFor();
    const temporary = await page.locator('[data-mysold-native-selection]').inputValue();
    assert.ok(temporary.startsWith('Ms1!'));
    await page.getByRole('button', {name: 'Fermer', exact: true}).click();
    const headers = {'Origin': base, 'X-MySold-Request': '1'};
    const login = await context.request.post(base + '/api/auth/login', {headers,
      data: {email: 'alice@example.test', password: temporary},
    });
    assert.equal(login.status(), 200);
    assert.equal((await login.json()).password_change_required, true);
    const audit = await context.request.get(base + '/api/admin/overview');
    assert.equal((await audit.json()).activity[0].email, 'alice@example.test');
    assert.equal(JSON.stringify(await audit.json()).includes(temporary), false);
    if (await page.getByRole('button', {name: 'Retour aux utilisateurs', exact: true}).count()) {
      await page.getByRole('button', {name: 'Retour aux utilisateurs', exact: true}).click();
    }
    await page.setViewportSize({width: 390, height: 844});
    await screenshot(page, 'users-mobile');
    await page.getByRole('button', {name: 'Voir le compte', exact: true}).click();
    await page.getByText('Comptes bancaires', {exact: true}).waitFor();
    await screenshot(page, 'user-details-mobile');
    await page.getByRole('heading', {name: 'Activité du compte', exact: true}).waitFor();
    await page.getByRole('button', {name: 'Retour aux utilisateurs', exact: true}).click();
    await navigate(page, 'Journaux');
    await page.getByRole('heading', {name: 'Journaux utilisateurs', exact: true}).waitFor();
    await screenshot(page, 'activity-mobile');
    await navigate(page, 'Sécurité');
    await page.getByRole('heading', {name: 'Sécurité de l’administration', exact: true}).waitFor();
    await screenshot(page, 'security-mobile');
    await page.getByRole('button', {name: 'Déconnexion', exact: true}).click();
    await page.getByRole('textbox', {name: 'Adresse e-mail', exact: true}).waitFor();
    assert.equal(await page.getByRole('textbox', {name: 'Code A2F ou code de secours', exact: true}).count(), 0);
    assert.equal(await page.evaluate(() => sessionStorage.getItem('mysold.auth.login')), null);
    await screenshot(page, 'login-mobile');
    await fill(page.getByRole('textbox', {name: 'Adresse e-mail', exact: true}), 'admin@example.test');
    await fill(page.getByRole('textbox', {name: 'Mot de passe', exact: true}), password);
    await page.getByRole('button', {name: 'Se connecter', exact: true}).click();
    await fill(page.getByRole('textbox', {name: 'Code A2F ou code de secours', exact: true}), recoveryCodes[0]);
    await page.getByRole('button', {name: 'Vérifier le code', exact: true}).click();
    await page.getByRole('heading', {name: 'Vue d’ensemble', exact: true}).waitFor();
    assert.deepEqual(errors, []);
    console.log('PASS: hidden admin entry, unified login, forced password change, required 2FA, background/reload recovery, backup-code login, protected metadata, reset and mobile navigation');
    await context.close();
  } catch (error) {
    const page = browser.contexts()[0]?.pages()[0];
    if (page) {
      console.error(await page.locator('body').ariaSnapshot());
      await screenshot(page, 'failure');
    }
    throw error;
  } finally {await browser.close();}
})().catch(error => {console.error(error); process.exitCode = 1;});
