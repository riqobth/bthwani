import test from 'node:test';
import assert from 'node:assert/strict';
import {walletFunds} from './wallet-funds.ts';

test('payment review uses only the requested currency',()=>{
 const wallets=[{accountId:1,currency:'YER',balanceMinor:120},{accountId:2,currency:'USD',balanceMinor:900}];
 assert.equal(walletFunds(wallets,'YER'),120);
 assert.equal(walletFunds(wallets,'SAR'),0);
 assert.equal(walletFunds([],'YER'),0);
});

test('ambiguous accounts do not produce a spendable balance',()=>{
 assert.equal(walletFunds([{accountId:1,currency:'YER',balanceMinor:120},
  {accountId:2,currency:'YER',balanceMinor:200}],'YER'),null);
});
