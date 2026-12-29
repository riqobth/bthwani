import test from 'node:test';
import assert from 'node:assert/strict';
import {pickupIntentUnavailable} from './pickup-intent.ts';

test('an explicit pickup request remains blocked until pickup returns or the user chooses another method',()=>{
 assert.equal(pickupIntentUnavailable(true,true),false);
 assert.equal(pickupIntentUnavailable(true,false),true);
 assert.equal(pickupIntentUnavailable(false,false),false);
 assert.equal(pickupIntentUnavailable(false,true),false);
});
