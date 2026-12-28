import test from 'node:test';
import assert from 'node:assert/strict';
import {themes} from '../tokens/colors.ts';
import {applicationTheme,appearanceAccentPresets,colorContrast,defaultApplicationAccent} from './application-appearance.ts';

test('the default accent resolves to the canonical ocean identity',()=>{
 assert.equal(defaultApplicationAccent,'#F26A3D');
 for(const mode of ['light','dark']){
  assert.deepEqual(applicationTheme(mode,defaultApplicationAccent),themes[mode]);
  assert.equal(themes[mode].brand,'#123B4A');
 }
});
test('published presets preserve readable actions and independent status roles',()=>{
 for(const {hex} of [...appearanceAccentPresets,{hex:'#FFFFFF'},{hex:'#000000'}]){
  for(const mode of ['light','dark']){
   const t=applicationTheme(mode,hex);
   assert.ok(colorContrast(t.onAction,t.action)>=4.5,hex+' '+mode);
   assert.ok(colorContrast(t.onBrand,t.brand)>=4.5,hex+' '+mode);
   assert.equal(t.danger,themes[mode].danger);
   assert.equal(t.success,themes[mode].success);
  }
 }
});
