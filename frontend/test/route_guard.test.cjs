const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = fs.readFileSync(path.join(__dirname, '../web/route_guard.js'), 'utf8');

function browser(hash) {
  const handlers = {}, replacements = [], drafts = {register: 'unchanged'};
  const location = {hash, replace: target => replacements.push(target)};
  vm.runInNewContext(source, {
    window: {location, addEventListener(type, handler, capture) {
      assert.equal(capture, true);
      handlers[type] = handler;
    }}, sessionStorage: drafts,
  });
  return {location, handlers, replacements, drafts};
}

test('root URLs preserve the application and registration drafts', () => {
  for (const hash of ['', '#/']) {
    const b = browser(hash);
    assert.deepEqual(b.replacements, []);
    assert.equal(b.drafts.register, 'unchanged');
  }
});

test('private and forged fragments always redirect to the fixed root', () => {
  for (const hash of ['#/admin', '#/profile', '#/users/other',
    '#/admin?role=admin', '#//attacker.example', '#/https://attacker.example']) {
    const b = browser(hash);
    assert.deepEqual(b.replacements, ['/']);
    assert.equal(b.drafts.register, 'unchanged');
  }
});

test('hash changes are intercepted before Flutter receives an unknown route', () => {
  const b = browser('');
  b.location.hash = '#/admin';
  let stopped = false;
  b.handlers.hashchange({stopImmediatePropagation() {stopped = true;}});
  assert.equal(stopped, true);
  assert.deepEqual(b.replacements, ['/']);
});
