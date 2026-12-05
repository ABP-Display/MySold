// Runs against the local demo. All document writes are intercepted in memory.
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const base = 'http://localhost:28086';
const headers = {Origin: base, 'X-MySold-Request': '1'};

async function enter(page, field, value) {
  await field.click();
  await page.waitForTimeout(200);
  await field.pressSequentially(value, {delay: 35});
}

(async () => {
  const browser = await chromium.launch();
  const output = path.resolve(__dirname, '../../../test-results/transaction-draft');
  await fs.mkdir(output, {recursive: true});
  try {
    for (const width of [390, 1440]) {
      const context = await browser.newContext({
        viewport: {width, height: 900}, hasTouch: width === 390,
        isMobile: width === 390, serviceWorkers: 'block',
      });
      const page = await context.newPage();
      page.setDefaultTimeout(12000);
      const writes = [];
      try {
        const login = await context.request.post(base + '/api/auth/login', {
          headers, data: {email: 'demo@mysold.local', password: 'MySold-local-2026!'},
        });
        assert.equal(login.status(), 200);
        assert.ok((await login.json()).user);
        await page.route('**/api/documents/commit', async route => {
          writes.push(...route.request().postDataJSON().operations);
          await route.fulfill({json: {ok: true}});
        });
        await page.route('**/api/documents/query', async route => {
          const response = await route.fetch();
          const json = await response.json();
          const {path: parent, filters} = route.request().postDataJSON();
          if (Array.isArray(json.documents)) {
            for (const {path, data} of writes)
              if (path.slice(0, path.lastIndexOf('/')) === parent)
                json.documents.push({path, data});
            if (parent.endsWith('/transactions') && filters?.length === 2) {
              const start = new Date(filters[0].value.value);
              const end = new Date(filters[1].value.value);
              const now = new Date();
              for (let offset = 1; offset <= 3; offset++) {
                for (const [type, day, amount] of [['income', 22, 2000], ['expense', 23, 400]]) {
                  const date = new Date(now.getFullYear(), now.getMonth() - offset, day, 12);
                  if (date >= start && date < end)
                    json.documents.push({
                      path: parent + '/forecast-fixture-' + offset + '-' + type,
                      data: {type, amount, description: 'Historique de test', date: {_type: 'timestamp', value: date.toISOString()}},
                    });
                }
              }
            }
          }
          await route.fulfill({response, json});
        });
        await page.goto(base);
        await page.locator('flt-semantics-placeholder').evaluate(el => el.click());
        await page.getByRole('button', {name: '', exact: true}).first().click();
        await page.waitForTimeout(200);
        await page.keyboard.type('123456', {delay: 80});
        const later = page.getByRole('button', {name: 'Plus tard', exact: true});
        await later.waitFor({timeout: 2500}).catch(() => {});
        if (await later.isVisible()) await later.click();
        await page.getByRole('heading', {name: 'Budget mensuel'}).waitFor();
        const open = async name => {
          await page.getByRole('button', {name: '', exact: true}).last().click();
          await page.getByRole('button', {name, exact: true}).click();
        };
        await open('Transaction');
        const amount = page.getByRole('textbox', {name: /Montant/});
        await enter(page, amount, '25');
        await enter(page, page.getByRole('textbox', {name: 'Description'}), 'BROUILLON');
        await page.getByRole('button', {name: 'Enregistrer', exact: true}).click();
        assert.equal(writes.length, 0);
        await page.getByRole('checkbox', {name: 'Revenu', exact: true}).click();
        const category = page.getByRole('button', {name: /^(Catégorie|Categorie)/});
        await category.click();
        await page.getByRole('button', {name: 'Ajouter une catégorie'}).click();
        await enter(page, page.getByRole('textbox', {name: /Nom de la cat/}), 'TEST REVENU');
        await page.getByRole('button', {name: 'Ajouter', exact: true}).click();
        await page.getByText('Nouvelle transaction', {exact: true}).waitFor();
        assert.equal(writes[0].data.type, 'income');
        await page.waitForTimeout(350);
        await page.screenshot({path: path.join(output, 'category-return-' + width + '.png')});
        await amount.click();
        await page.waitForTimeout(200);
        assert.equal(await amount.inputValue(), '25');
        await page.getByRole('button', {name: /^(Catégorie|Categorie).*TEST REVENU/}).waitFor();
        const account = page.getByRole('button', {name: /^Compte/});
        await account.click();
        await page.getByRole('button', {name: 'Ajouter un compte'}).click();
        await enter(page, page.getByRole('textbox', {name: 'Nom du compte'}), 'COMPTE TEST');
        const opening = page.getByRole('textbox', {name: /Solde initial/});
        await opening.click();
        await opening.press('ControlOrMeta+A');
        await opening.press('Backspace');
        await enter(page, opening, '0');
        await page.getByRole('button', {name: 'Ajouter', exact: true}).click();
        await page.getByText('Nouvelle transaction', {exact: true}).waitFor();
        const description = page.getByRole('textbox', {name: 'Description'});
        await description.click();
        await page.waitForTimeout(200);
        assert.equal(await description.inputValue(), 'BROUILLON');
        assert.equal(writes.length, 2);
        await page.getByRole('button', {name: /^Compte.*COMPTE TEST/}).waitFor();
        await page.screenshot({path: path.join(output, 'draft-' + width + '.png')});
        await page.getByRole('button', {name: 'Annuler', exact: true}).click();
        await open('Transfert');
        await page.getByRole('button', {name: /^Compte source/}).waitFor();
        const transfer = await page.getByRole('dialog').ariaSnapshot();
        assert.match(transfer, /Compte source.*S[eé]lectionner un compte/);
        assert.match(transfer, /Compte destination.*S[eé]lectionner un compte/);
        await page.getByRole('button', {name: 'Annuler', exact: true}).click();
        await open('Investissement');
        const investment = await page.getByRole('dialog').ariaSnapshot();
        assert.match(investment, /Compte source.*Sélectionner/);
        assert.match(investment, /Destination.*Sélectionner/);
        await page.getByRole('button', {name: 'Annuler', exact: true}).click();
        await page.getByRole('button', {name: 'Profil', exact: true}).click();
        await page.getByRole('button', {name: /^Comptes/}).click();
        await enter(page, page.getByRole('textbox', {name: 'Rechercher un compte'}), 'zzzzzzz');
        await page.getByText('Aucun résultat', {exact: true}).waitFor();
        await page.getByRole('button', {name: 'Trier par'}).click();
        await page.getByRole('menuitemcheckbox', {name: 'Nom : A → Z'}).click();
        assert.equal(await page.getByRole('button', {name: 'Filtrer par montant'}).count(), 0);
        await page.getByRole('button', {name: 'Retour', exact: true}).click();
        await page.getByRole('button', {name: /^Investissements/}).click();
        await enter(page, page.getByRole('textbox', {name: 'Rechercher un actif'}), 'zzzzzzz');
        await page.getByText('Aucun résultat', {exact: true}).waitFor();
        await page.screenshot({path: path.join(output, 'filter-' + width + '.png')});
        console.log(width + 'px: draft, explicit choice, category creation and management search OK');
        if (width === 1440) {
          await page.getByRole('button', {name: 'Retour', exact: true}).click();
          await page.getByRole('button', {name: 'Stats annuelles', exact: true}).click();
          const wealth = page.getByText(/Évolution du patrimoine annuel/).first();
          await wealth.waitFor();
          await page.mouse.move(900, 590);
          await page.mouse.wheel(0, 330);
          await page.waitForTimeout(500);
          const title = await wealth.boundingBox();
          assert.ok(title);
          await page.mouse.move(900, title.y + 130);
          await page.screenshot({path: path.join(output, 'wealth-hover.png')});
          await page.getByRole('button', {name: 'Stats mensuelles', exact: true}).click();
          await page.getByRole('progressbar', {name: /Estimation basée sur 3 mois précédents/}).waitFor();
          await page.screenshot({path: path.join(output, 'forecast-history.png')});
          console.log('Historical months drive the forecast in the local UI');
        }
      } catch (error) {
        console.error(await page.locator('body').ariaSnapshot());
        throw error;
      } finally {
        await context.request.post(base + '/api/auth/logout', {headers}).catch(() => {});
        await context.close();
      }
    }
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
