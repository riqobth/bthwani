import {test} from 'node:test';
import assert from 'node:assert/strict';
import {navigationPreferenceKey, parseNavigationPreferences, togglePinnedSection} from './workspace-navigation-preferences.ts';

test('preferences are isolated by account and reject invalid identity', () => {
 assert.notEqual(navigationPreferenceKey(1), navigationPreferenceKey(2));
 assert.throws(() => navigationPreferenceKey(0));
});

test('malformed and obsolete local preferences are safe', () => {
 assert.deepEqual(parseNavigationPreferences('{', ['orders']), {collapsed:false,pinned:[]});
 assert.deepEqual(parseNavigationPreferences('{"collapsed":true,"pinned":["orders","unknown","orders",1]}', ['orders']),
  {collapsed:true,pinned:['orders']});
 assert.deepEqual(parseNavigationPreferences('null', ['orders']), {collapsed:false,pinned:[]});
});

test('pinning preserves order and can be reversed', () => {
 const initial = {collapsed:true,pinned:['orders']};
 const next = togglePinnedSection(initial, 'catalog');
 assert.deepEqual(next, {collapsed:true,pinned:['orders','catalog']});
 assert.deepEqual(togglePinnedSection(next,'orders'), {collapsed:true,pinned:['catalog']});
 assert.deepEqual(initial.pinned,['orders']);
});
