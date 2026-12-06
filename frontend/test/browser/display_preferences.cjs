const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const base = 'http://localhost:28086';
const headers = {Origin: base, 'X-MySold-Request': '1'};

(async () => {
  const browser = await chromium.launch();
  const output = path.resolve(__dirname, '../../../test-results/display-preferences');
  await fs.mkdir(output, {recursive: true});
  try {
    for (const width of [320, 390, 1440]) {
      const context = await browser.newContext({viewport:{width,height:900},serviceWorkers:'block'});
      const page = await context.newPage();
      page.setDefaultTimeout(15000);
      const errors = [];
      page.on('pageerror', e => errors.push(e.message));
      try {
        const login = await context.request.post(base+'/api/auth/login',{headers,data:{email:'demo@mysold.local',password:'MySold-local-2026!'}});
        assert.ok((await login.json()).user);
        const unlock = async () => {
          await page.goto(base);
          await page.locator('flt-semantics-placeholder').evaluate(el=>el.click());
          await page.getByRole('button',{name:'',exact:true}).first().click();
          await page.waitForTimeout(200);
          await page.keyboard.type('123456',{delay:80});
          const later = page.getByRole('button',{name:'Plus tard',exact:true});
          await later.waitFor({timeout:2000}).catch(()=>{});
          if(await later.isVisible())await later.click();
          await page.getByRole('heading',{name:'Budget mensuel'}).waitFor();
        };
        const preferences = async () => {
          await page.getByRole('button',{name:'Profil',exact:true}).click();
          await page.getByRole('button',{name:/^Param/}).first().click();
          await page.getByRole('button',{name:/^Préférences avancées/}).click();
          await page.getByRole('slider').first().waitFor();
        };
        const setLevel = async (index, level) => {
          const slider = page.getByRole('slider').nth(index);
          const bounds = await slider.boundingBox();
          assert.ok(bounds);
          const section = await page.getByRole('banner',{name:/^Affichage/}).boundingBox();
          assert.ok(section);
          await page.mouse.click(section.x + 48 + (section.width - 96) * level / 4, bounds.y + bounds.height / 2);
          await page.waitForTimeout(300);
        };
        await unlock();
        await page.getByRole('button',{name:'',exact:true}).last().click();
        await page.getByRole('button',{name:'Transaction',exact:true}).click();
        await page.getByRole('button',{name:/^Compte/}).click();
        await page.getByRole('button',{name:/Solde actuel/}).first().waitFor();
        await page.screenshot({path:path.join(output,'balances-'+width+'.png')});
        await page.keyboard.press('Escape');
        await page.getByRole('button',{name:'Annuler',exact:true}).click();
        for (const type of ['Investissement','Transfert']) {
          await page.getByRole('button',{name:'',exact:true}).last().click();
          await page.getByRole('button',{name:type,exact:true}).click();
          await page.getByRole('button',{name:/^Compte source/}).click();
          await page.getByRole('button',{name:/Solde actuel/}).first().waitFor();
          await page.keyboard.press('Escape');
          await page.getByRole('button',{name:'Annuler',exact:true}).click();
        }
        await preferences();
        for (const index of [0,1]) await setLevel(index,4);
        await page.waitForTimeout(300);
        await page.screenshot({path:path.join(output,'large-'+width+'.png')});
        assert.match(await page.locator('body').ariaSnapshot(),/Très grand/);
        await unlock();
        await preferences();
        assert.match(await page.locator('body').ariaSnapshot(),/Très grand/);
        for (const index of [0,1]) await setLevel(index,0);
        await page.screenshot({path:path.join(output,'small-'+width+'.png')});
        assert.match(await page.locator('body').ariaSnapshot(),/Très petit/);
        for (const index of [0,1]) await setLevel(index,2);
        await page.waitForTimeout(1000);
        await page.getByRole('button',{name:'Retour',exact:true}).click({force:true});
        await page.getByRole('button',{name:'Retour',exact:true}).click({force:true});
        await page.getByRole('button',{name:'Stats annuelles',exact:true}).click();
        const wealth = page.getByText(/Évolution du patrimoine annuel/).first();
        await wealth.waitFor();
        await page.mouse.move(width/2,600);
        await page.mouse.wheel(0,350);
        await page.waitForTimeout(500);
        const title = await wealth.boundingBox();
        assert.ok(title);
        await page.mouse.move(width*.82,title.y+130);
        await page.waitForTimeout(500);
        await page.screenshot({path:path.join(output,'wealth-hover-'+width+'.png')});
        await page.mouse.move(width-48,title.y+80);
        await page.waitForTimeout(300);
        await page.screenshot({path:path.join(output,'wealth-peak-'+width+'.png')});
        assert.deepEqual(errors,[]);
        console.log(width+'px: account balances, independent five-position controls, persistence and both extremes OK');
      } catch(e) {
        await page.screenshot({path:path.join(output,'failure-'+width+'.png')});
        console.error(await page.locator('body').ariaSnapshot());
        throw e;
      } finally {
        await context.request.post(base+'/api/auth/logout',{headers}).catch(()=>{});
        await context.close();
      }
    }
  } finally {await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
