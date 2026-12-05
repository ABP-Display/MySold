// Local smoke test; all chart samples are added to responses in memory only.
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const {mkdir} = require('node:fs/promises');
const path = require('node:path');
const base = 'http://localhost:28086';
const headers = {Origin: base, 'X-MySold-Request': '1'};

(async () => {
  const browser = await chromium.launch();
  const output = path.resolve(__dirname, '../../../test-results/month-tooltips');
  await mkdir(output, {recursive: true});
  try {
    for (const width of [390, 1440]) {
      const context = await browser.newContext({
        viewport: {width, height: 900}, hasTouch: width === 390,
        isMobile: width === 390, serviceWorkers: 'block',
      });
      const page = await context.newPage();
      page.setDefaultTimeout(15000);
      try {
        const login = await context.request.post(base + '/api/auth/login', {
          headers, data: {email: 'demo@mysold.local', password: 'MySold-local-2026!'},
        });
        assert.ok((await login.json()).user);
        const now = new Date();
        const date = new Date(now.getFullYear(), now.getMonth(), 1, 12);
        await page.route('**/api/documents/query', async route => {
          const response = await route.fetch();
          const json = await response.json();
          const {path: parent, filters} = route.request().postDataJSON();
          if (Array.isArray(json.documents) && parent.endsWith('/transactions') &&
              filters?.length === 2 &&
              date >= new Date(filters[0].value.value) &&
              date < new Date(filters[1].value.value)) {
            const samples = [
              ['expense', 790, {categoryId: 'local-home'}],
              ['income', 3200, {categoryId: 'local-salary'}],
              ['investment', 220, {investmentId: 'local-etf', toAccountId: 'local-titles'}],
              ['transfer', 350, {toAccountId: 'local-savings'}],
            ];
            for (const [type, amount, fields] of samples) {
              json.documents.push({
                path: parent + '/tooltip-test-' + type,
                data: {type, amount, fromAccountId: 'local-current', ...fields,
                  date: {_type: 'timestamp', value: date.toISOString()}},
              });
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

        const annotation = page.locator('[flt-semantics-identifier="chart-info-tooltip"]');
        for (const [type, tab] of [['expense', 'Dépenses'], ['income', 'Revenus'], ['investment', 'Investissements'], ['transfer', 'Transferts']]) {
          await page.getByRole('tab', {name: new RegExp('^' + tab)})
            .or(page.getByRole('button', {name: tab, exact: true})).first().click();
          const plot = page.locator('[flt-semantics-identifier="month-chart-' + type + '"]');
          await plot.waitFor();
          if (type === 'income') {
            const donut = await page.locator('[flt-semantics-identifier="month-pie-plot"]').boundingBox();
            await page.mouse.move(donut.x + donut.width / 2 + Math.min(190, donut.width - 10, donut.height) * .37,
              donut.y + donut.height / 2);
          } else if (type === 'investment' || type === 'transfer') {
            const id = type === 'investment' ? 'investment-section-0' : 'sankey-flow-0';
            const box = await page.locator('[flt-semantics-identifier="' + id + '"]').boundingBox();
            await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
          } else {
            const box = await plot.boundingBox();
            await page.mouse.move(box.x + box.width * .65, box.y + box.height * .45);
          }
          if (type !== 'investment') {
            await annotation.waitFor();
            assert.match(await annotation.ariaSnapshot(), /€/);
          } else {
            await page.waitForTimeout(850);
          }
          await page.screenshot({path: path.join(output, type + '-' + width + '.png')});
          await page.mouse.move(2, 2);
          await annotation.waitFor({state: 'detached'});
        }
        await page.getByRole('button', {name: 'Profil', exact: true}).click();
        await page.getByRole('button', {name: /^Cat[eé]gories/}).click();
        await page.getByRole('textbox', {name: 'Rechercher une catégorie'}).waitFor();
        assert.equal(await page.getByRole('button', {name: 'Filtrer par montant'}).count(), 0);
        await page.screenshot({path: path.join(output, 'categories-' + width + '.png')});
        await page.getByRole('button', {name: 'Retour', exact: true}).click();
        await page.getByRole('button', {name: /^Investissements/}).click();
        await page.getByRole('textbox', {name: 'Rechercher un actif'}).waitFor();
        const sort = await page.getByRole('button', {name: 'Trier par'}).boundingBox();
        const categories = await page.getByRole('button', {name: 'Catégories', exact: true}).boundingBox();
        assert.ok(categories.x > sort.x && Math.abs(categories.y + categories.height / 2 - sort.y - sort.height / 2) <= 2);
        await page.screenshot({path: path.join(output, 'investments-' + width + '.png')});
        console.log(width + 'px: four charts and management toolbars verified');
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
