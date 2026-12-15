#!/usr/bin/env node
'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

// Load and evaluate the inline <script> from webroot/index.html with a lightweight DOM stub.
function loadWebUI(ksuMock) {
  const htmlPath = path.join(__dirname, '..', 'webroot', 'index.html');
  const html = fs.readFileSync(htmlPath, 'utf8');
  const scriptMatch = html.match(/<script>([\s\S]*?)<\/script>/);
  assert(scriptMatch, 'Expected inline <script> block in webroot/index.html');

  const elements = new Map();

  function makeClassList(initialClasses) {
    const set = new Set(initialClasses || []);
    return {
      add: function () {
        for (let i = 0; i < arguments.length; i++) set.add(arguments[i]);
      },
      remove: function () {
        for (let i = 0; i < arguments.length; i++) set.delete(arguments[i]);
      },
      toggle: function (cls, force) {
        if (force === undefined) {
          if (set.has(cls)) { set.delete(cls); return false; }
          set.add(cls); return true;
        }
        if (force) set.add(cls); else set.delete(cls);
        return Boolean(force);
      },
      contains: function (cls) { return set.has(cls); }
    };
  }

  function makeElement(id, initialClasses) {
    const listeners = {};
    const el = {
      id: id || '',
      value: '',
      textContent: '',
      innerHTML: '',
      className: (initialClasses || []).join(' '),
      checked: false,
      disabled: false,
      style: {},
      selectionStart: 0,
      selectionEnd: 0,
      children: [],
      classList: makeClassList(initialClasses),
      addEventListener: function (ev, fn) {
        if (!listeners[ev]) listeners[ev] = [];
        listeners[ev].push(fn);
      },
      removeEventListener: function (ev, fn) {
        if (!listeners[ev]) return;
        listeners[ev] = listeners[ev].filter(function (f) { return f !== fn; });
      },
      dispatchEvent: function (ev) {
        const type = typeof ev === 'string' ? ev : ev.type;
        const eventObj = typeof ev === 'string' ? { type: ev, preventDefault: function () {} } : ev;
        (listeners[type] || []).forEach(function (fn) { fn(eventObj); });
      },
      appendChild: function (child) { this.children.push(child); return child; },
      focus: function () { documentStub.activeElement = el; },
      scrollIntoView: function () {},
      setSelectionRange: function (s, e) { this.selectionStart = s; this.selectionEnd = e; }
    };
    return el;
  }

  // Parse id + class attributes from HTML so hidden classes match reality
  const idRegex = /<[^>]+id="([^"]+)"[^>]*>/g;
  let m;
  while ((m = idRegex.exec(html)) !== null) {
    const tag = m[0];
    const id = m[1];
    const clsMatch = tag.match(/class="([^"]*)"/);
    const classes = clsMatch ? clsMatch[1].split(/\s+/).filter(Boolean) : [];
    elements.set(id, makeElement(id, classes));
  }

  const documentStub = {
    activeElement: null,
    getElementById: function (id) {
      if (!elements.has(id)) elements.set(id, makeElement(id, []));
      return elements.get(id);
    },
    createElement: function (tag) {
      return makeElement('', []);
    },
    addEventListener: function () {},
    removeEventListener: function () {}
  };

  const sandbox = {
    window: null,
    document: documentStub,
    navigator: {},
    console: console,
    setTimeout: function (fn, ms) {
      const t = setTimeout(fn, ms);
      if (t && typeof t.unref === 'function') t.unref();
      return t;
    },
    clearTimeout: clearTimeout,
    TextEncoder: TextEncoder,
    btoa: function (s) { return Buffer.from(s, 'binary').toString('base64'); },
    Date: Date,
    Math: Math,
    JSON: JSON,
    Promise: Promise,
    Error: Error,
    Object: Object,
    Array: Array,
    String: String,
    Boolean: Boolean,
    RegExp: RegExp,
    parseInt: parseInt
  };
  sandbox.window = sandbox;
  if (ksuMock) sandbox.ksu = ksuMock;

  vm.runInNewContext(scriptMatch[1], sandbox, { filename: 'webroot/index.html' });
  return { window: sandbox, document: documentStub, elements: elements, html: html };
}

let passed = 0;
let failed = 0;

async function test(name, fn) {
  try {
    await fn();
    passed += 1;
    console.log('PASS:', name);
  } catch (err) {
    failed += 1;
    console.error('FAIL:', name);
    console.error('  ', err.message || err);
  }
}

(async function main() {
  const ui = loadWebUI();
  const strip = ui.window.__RSR__.stripAdbShellPrefix;

  // --- Plan & prompt test cases ---

  await test('1a. Issue #2 loop verbatim (plan version)', () => {
    const input = 'for perm in BATTERY_STATS DUMP PACKAGE_USAGE_STATS INTERACT_ACROSS_USERS; do shell pm grant com.asksven.bbsreloaded android.permission.$perm; done';
    const expected = 'for perm in BATTERY_STATS DUMP PACKAGE_USAGE_STATS INTERACT_ACROSS_USERS; do pm grant com.asksven.bbsreloaded android.permission.$perm; done';
    const res = strip(input);
    assert.strictEqual(res.text, expected);
    assert.strictEqual(res.changed, true);
  });

  await test('1b. Issue #2 loop verbatim (prompt version)', () => {
    const input = 'for perm in BATTERY_STATS DUMP; do shell pm grant com.example android.permission.$perm; done';
    const expected = 'for perm in BATTERY_STATS DUMP; do pm grant com.example android.permission.$perm; done';
    const res = strip(input);
    assert.strictEqual(res.text, expected);
    assert.strictEqual(res.changed, true);
  });

  await test('2. adb shell at start and after semicolon', () => {
    const input = 'adb shell pm list packages; adb shell settings get global x';
    const expected = 'pm list packages; settings get global x';
    const res = strip(input);
    assert.strictEqual(res.text, expected);
    assert.strictEqual(res.changed, true);
  });

  await test('2b. adb shell pm list at start', () => {
    const res = strip('adb shell pm list');
    assert.strictEqual(res.text, 'pm list');
    assert.strictEqual(res.changed, true);
  });

  await test('2c. echo hi; adb shell id', () => {
    const res = strip('echo hi; adb shell id');
    assert.strictEqual(res.text, 'echo hi; id');
    assert.strictEqual(res.changed, true);
  });

  await test('3. Quoted occurrences untouched (double and single quotes)', () => {
    const cases = [
      'echo "shell pm"',
      "echo 'adb shell pm'",
      'echo "a; shell pm"',
      "echo 'for x in a; do shell id; done'",
      'echo "escaped \\" quote; shell pm"',
      "echo '$(shell id)'",
      'echo "\\$(shell id)"'
    ];
    for (const c of cases) {
      const res = strip(c);
      assert.strictEqual(res.text, c, 'Should not modify: ' + c);
      assert.strictEqual(res.changed, false, 'changed should be false for: ' + c);
    }
  });

  await test('4. Argument position untouched', () => {
    const cases = [
      'echo shell',
      'grep shell /data/x',
      'cmd package shell',
      'echo adb shell id',
      'echo do shell pm',
      'echo then shell pm',
      'echo hi 2>&1 shell pm',
      'echo foo\\; shell id',
      'shellcheck /tmp/a.sh',
      'SHELL=/bin/sh id'
    ];
    for (const c of cases) {
      const res = strip(c);
      assert.strictEqual(res.text, c, 'Should not modify: ' + c);
      assert.strictEqual(res.changed, false, 'changed should be false for: ' + c);
    }
  });

  await test('5. adb -s <serial> / -d / -e shell and && operator', () => {
    const res1 = strip('adb -s emulator-5554 shell id && shell id');
    assert.strictEqual(res1.text, 'id && id');
    assert.strictEqual(res1.changed, true);

    const res2 = strip('adb -d shell getprop ro.build.version.release || adb -e shell id');
    assert.strictEqual(res2.text, 'getprop ro.build.version.release || id');
    assert.strictEqual(res2.changed, true);
  });

  await test('6. Command substitution $(...) and backticks', () => {
    const res1 = strip('x=$(shell id)');
    assert.strictEqual(res1.text, 'x=$(id)');
    assert.strictEqual(res1.changed, true);

    const res2 = strip('x=`shell id`');
    assert.strictEqual(res2.text, 'x=`id`');
    assert.strictEqual(res2.changed, true);

    const res3 = strip('echo "$(adb shell id)" shell');
    assert.strictEqual(res3.text, 'echo "$(id)" shell');
    assert.strictEqual(res3.changed, true);

    const res4 = strip('echo $(shell id) shell');
    assert.strictEqual(res4.text, 'echo $(id) shell');
    assert.strictEqual(res4.changed, true);
  });

  await test('7. Plain command with no prefix returns changed: false', () => {
    const input = 'pm list packages -3 | grep com.example';
    const res = strip(input);
    assert.strictEqual(res.text, input);
    assert.strictEqual(res.changed, false);
  });

  // --- Additional operator, keyword, and edge-case tests ---

  await test('8. Pipe cases', () => {
    const res1 = strip('adb shell pm list packages | shell grep com.example');
    assert.strictEqual(res1.text, 'pm list packages | grep com.example');
    assert.strictEqual(res1.changed, true);

    const res2 = strip('echo hi | shell tr a-z A-Z');
    assert.strictEqual(res2.text, 'echo hi | tr a-z A-Z');
    assert.strictEqual(res2.changed, true);
  });

  await test('9. Control keywords (if/then/elif/else/while/!/time) and grouping ({} / ())', () => {
    const res1 = strip('if shell test -f /x; then shell echo yes; elif adb shell test -f /y; then shell echo maybe; else shell echo no; fi');
    assert.strictEqual(res1.text, 'if test -f /x; then echo yes; elif test -f /y; then echo maybe; else echo no; fi');
    assert.strictEqual(res1.changed, true);

    const res2 = strip('! shell false && time shell id');
    assert.strictEqual(res2.text, '! false && time id');
    assert.strictEqual(res2.changed, true);

    const res3 = strip('(shell id) & { adb shell pm list; }');
    assert.strictEqual(res3.text, '(id) & { pm list; }');
    assert.strictEqual(res3.changed, true);
  });

  await test('10. Chained prefixes (adb shell shell ...)', () => {
    const res = strip('adb shell shell pm list');
    assert.strictEqual(res.text, 'pm list');
    assert.strictEqual(res.changed, true);
  });

  await test('11. Multiline scripts preserve indentation, line breaks, and comments', () => {
    const input = [
      '# adb shell pm list',
      'for p in A B; do',
      '  shell pm grant com.example $p',
      'done'
    ].join('\n');
    const expected = [
      '# adb shell pm list',
      'for p in A B; do',
      '  pm grant com.example $p',
      'done'
    ].join('\n');
    const res = strip(input);
    assert.strictEqual(res.text, expected);
    assert.strictEqual(res.changed, true);
  });

  await test('12. Incomplete prefix while typing or before separator is not stripped', () => {
    for (const c of ['adb shell ', 'shell ', 'for x in a; do shell ', 'shell ; echo hi', 'x=$(shell )']) {
      const res = strip(c);
      assert.strictEqual(res.text, c, 'Should not strip incomplete prefix: ' + JSON.stringify(c));
      assert.strictEqual(res.changed, false);
    }
  });

  await test('13. Parameter & arithmetic expansions do not false-trigger', () => {
    const res1 = strip('echo ${shell:-shell pm} $((shell + 1))');
    assert.strictEqual(res1.text, 'echo ${shell:-shell pm} $((shell + 1))');
    assert.strictEqual(res1.changed, false);

    const res2 = strip('echo ${foo:-$(shell id)}');
    assert.strictEqual(res2.text, 'echo ${foo:-$(id)}');
    assert.strictEqual(res2.changed, true);
  });

  // --- UI behavior tests ---

  await test('14. UI auto-strip shows stripped tag on mid-command prefix and displays normalized command in output', async () => {
    let executedCmd = null;
    const mockKsu = {
      exec: function (cmd, opts, cbName) {
        if (cmd.indexOf('snippets.json') !== -1) {
          setTimeout(() => uiWithBridge.window[cbName](0, '[]', ''), 0);
          return;
        }
        executedCmd = cmd;
        setTimeout(() => uiWithBridge.window[cbName](0, 'granted\n', ''), 0);
      }
    };
    const uiWithBridge = loadWebUI(mockKsu);
    const cmdInput = uiWithBridge.document.getElementById('cmdInput');
    const cmdStrippedTag = uiWithBridge.document.getElementById('cmdStrippedTag');
    const runBtn = uiWithBridge.document.getElementById('runBtn');
    const executedCmdSection = uiWithBridge.document.getElementById('executedCmdSection');
    const executedCmdPre = uiWithBridge.document.getElementById('executedCmdPre');
    const executedCmdNormalized = uiWithBridge.document.getElementById('executedCmdNormalized');

    const rawLoop = 'for perm in BATTERY_STATS DUMP; do shell pm grant com.example android.permission.$perm; done';
    const expectedLoop = 'for perm in BATTERY_STATS DUMP; do pm grant com.example android.permission.$perm; done';

    cmdInput.value = rawLoop;
    cmdInput.dispatchEvent('input');

    assert.strictEqual(cmdInput.value, expectedLoop);
    assert.strictEqual(cmdStrippedTag.classList.contains('hidden'), false, 'Stripped hint tag should be visible');

    runBtn.dispatchEvent('click');
    await new Promise((r) => setTimeout(r, 25));

    assert.strictEqual(executedCmd, expectedLoop);
    assert.strictEqual(executedCmdSection.classList.contains('hidden'), false, 'Executed command section should be visible');
    assert.strictEqual(executedCmdPre.textContent, expectedLoop);
    assert.strictEqual(executedCmdNormalized.classList.contains('hidden'), false, 'Normalized badge should be visible');
  });

  await test('15. Compact operators without spaces (; and | and &&)', () => {
    assert.strictEqual(strip('echo hi;adb shell id').text, 'echo hi;id');
    assert.strictEqual(strip('echo hi|shell cat').text, 'echo hi|cat');
    assert.strictEqual(strip('true&&shell id').text, 'true&&id');
    assert.strictEqual(strip('for x in a b;do shell id;done').text, 'for x in a b;do id;done');
  });

  await test('16. Plain command execution shows command in output without normalized badge', async () => {
    let executedCmd = null;
    const mockKsu = {
      exec: function (cmd, opts, cbName) {
        if (cmd.indexOf('snippets.json') !== -1) {
          setTimeout(() => uiWithBridge.window[cbName](0, '[]', ''), 0);
          return;
        }
        executedCmd = cmd;
        setTimeout(() => uiWithBridge.window[cbName](0, 'uid=0(root)\n', ''), 0);
      }
    };
    const uiWithBridge = loadWebUI(mockKsu);
    const cmdInput = uiWithBridge.document.getElementById('cmdInput');
    const runBtn = uiWithBridge.document.getElementById('runBtn');
    const executedCmdSection = uiWithBridge.document.getElementById('executedCmdSection');
    const executedCmdPre = uiWithBridge.document.getElementById('executedCmdPre');
    const executedCmdNormalized = uiWithBridge.document.getElementById('executedCmdNormalized');

    cmdInput.value = 'id';
    cmdInput.dispatchEvent('input');
    runBtn.dispatchEvent('click');
    await new Promise((r) => setTimeout(r, 25));

    assert.strictEqual(executedCmd, 'id');
    assert.strictEqual(executedCmdSection.classList.contains('hidden'), false);
    assert.strictEqual(executedCmdPre.textContent, 'id');
    assert.strictEqual(executedCmdNormalized.classList.contains('hidden'), true, 'Normalized badge should stay hidden for plain commands');
  });

  await test('17. Snippet form auto-strips mid-command shell prefix and shows snippet stripped tag', () => {
    const uiFresh = loadWebUI();
    const snippetCmd = uiFresh.document.getElementById('snippetCmd');
    const snippetStrippedTag = uiFresh.document.getElementById('snippetStrippedTag');

    snippetCmd.value = 'for perm in BATTERY_STATS DUMP; do shell pm grant com.example android.permission.$perm; done';
    snippetCmd.dispatchEvent('input');

    assert.strictEqual(
      snippetCmd.value,
      'for perm in BATTERY_STATS DUMP; do pm grant com.example android.permission.$perm; done'
    );
    assert.strictEqual(snippetStrippedTag.classList.contains('hidden'), false);
  });

  await test('18. Hint strings no longer claim only leading adb shell is stripped', () => {
    assert(!/Stripped leading "adb shell "/.test(ui.html), 'Old "Stripped leading" hint should be updated');
    assert(!/Leading <code>adb shell <\/code>/.test(ui.html), 'Old subtitle should be updated');
  });

  console.log(`\n${passed} passed, ${failed} failed`);
  if (failed > 0) process.exit(1);
})();
