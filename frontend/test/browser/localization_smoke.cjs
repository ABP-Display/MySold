// Local demo only. Preference writes are intercepted; no user data is changed.
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const {mkdir} = require('node:fs/promises');
const path = require('node:path');
const base = 'http://localhost:28086';
const headers = {Origin: base, 'X-MySold-Request': '1'};
const languages = [
  ['English', 'Profile', 'Settings', 'Annual stats', 'Average investments', 'Average available balance', 'Update the app'],
  ['Español', 'Perfil', 'Ajustes', 'Estadísticas anuales', 'Inversión media', 'Saldo disponible medio', 'Actualizar la aplicación'],
  ['Deutsch', 'Profil', 'Einstellungen', 'Jahresstatistik', 'Durchschnittliche Investitionen', 'Durchschnittlich verfügbarer Betrag', 'App aktualisieren'],
  ['Italiano', 'Profilo', 'Impostazioni', 'Statistiche annuali', 'Investimenti medi', 'Disponibilità media', 'Aggiorna l’app'],
  ['日本語', 'プロフィール', '設定', '年次統計', '平均投資額', '平均利用可能額', 'アプリを更新'],
  ['Français', 'Profil', 'Param', 'Stats annuelles', 'Moyenne investissements', 'Moyenne reste disponible', 'Mettre à jour l’application'],
];

(async () => {
  const browser = await chromium.launch();
  const output = path.resolve(__dirname, '../../../test-results/localization');
  await mkdir(output, {recursive: true});
  try {
    for (const width of [390, 1440]) {
      const context = await browser.newContext({viewport:{width,height:900},serviceWorkers:'block'});
      const page = await context.newPage();
      page.setDefaultTimeout(15000);
      const errors = [];
      page.on('pageerror', e => errors.push(e.message));
      try {
        const login = await context.request.post(base+'/api/auth/login',{headers,data:{email:'demo@mysold.local',password:'MySold-local-2026!'}});
        assert.ok((await login.json()).user);
        await page.route('**/api/documents/commit', route => route.fulfill({json:{ok:true}}));
        await page.goto(base);
        await page.locator('flt-semantics-placeholder').evaluate(el=>el.click());
        await page.getByRole('button',{name:'',exact:true}).first().click();
        await page.waitForTimeout(200);
        await page.keyboard.type('123456',{delay:80});
        const later = page.getByRole('button',{name:'Plus tard',exact:true});
        await later.waitFor({timeout:2000}).catch(()=>{});
        if(await later.isVisible())await later.click();
        await page.getByRole('heading',{name:'Budget mensuel'}).waitFor();
        await page.getByRole('button',{name:'Profil',exact:true}).click();
        await page.getByRole('button',{name:/^Param/}).first().click();
        const reveal = async (target) => {
          for(let n=0;n<20;n++) {
            const box = await target.count() ? await target.boundingBox() : null;
            if(box && box.y>65 && box.y+box.height<790)return;
            await page.mouse.move(width/2,450);
            await page.mouse.wheel(0,box && box.y<65 ? -320 : 320);
            await page.waitForTimeout(150);
          }
          throw Error('Unable to reveal '+target);
        };
        let current = 'Français';
        for(const [language, profile, settings, annual, average, available, update] of languages) {
          const selector = page.getByRole('button',{name:new RegExp('^(Langue|Language|Idioma|Sprache|Lingua|言語) '+current+'$')});
          await reveal(selector);
          await selector.click();
          await page.getByRole('menuitem',{name:language,exact:true}).click();
          await page.waitForTimeout(300);
          const updateButton = page.getByRole('button',{name:new RegExp('^'+update)});
          await reveal(updateButton);
          await updateButton.waitFor();
          await page.screenshot({path:path.join(output,language+'-settings-'+width+'.png')});
          await page.mouse.move(width/2,450);
          await page.mouse.wheel(0,-1800);
          await page.waitForTimeout(250);
          await page.getByRole('button').first().click();
          await page.getByRole('button',{name:annual,exact:true}).click();
          await page.waitForTimeout(350);
          let snapshot;
          for(let n=0;n<16;n++) {
            snapshot = await page.locator('body').ariaSnapshot();
            if(snapshot.includes(average))break;
            await page.mouse.move(width/2,450);
            await page.mouse.wheel(0,320);
            await page.waitForTimeout(200);
          }
          assert.ok(snapshot.includes(average));
          assert.ok(snapshot.includes(available));
          if(language!=='Français') {
            assert.ok(!snapshot.includes('Moyenne investissements'));
            assert.ok(!snapshot.includes('Moyenne reste disponible'));
          }
          await page.mouse.wheel(0,400);
          await page.waitForTimeout(200);
          await page.screenshot({path:path.join(output,language+'-annual-'+width+'.png')});
          await page.getByRole('button',{name:profile,exact:true}).click();
          await page.getByRole('button',{name:new RegExp('^'+settings)}).first().click();
          current = language;
          console.log(width+'px '+language+': selector, update settings and annual averages OK');
        }
        assert.deepEqual(errors,[]);
      } catch(error) {
        console.error(await page.locator('body').ariaSnapshot());
        await page.screenshot({path:path.join(output,'failure-'+width+'.png')});
        throw error;
      } finally {
        await context.request.post(base+'/api/auth/logout',{headers}).catch(()=>{});
        await context.close();
      }
    }
  } finally {await browser.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
