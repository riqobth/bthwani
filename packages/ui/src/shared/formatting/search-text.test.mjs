import assert from 'node:assert/strict';
import test from 'node:test';
import {matchesSearch, searchText} from './search-text.ts';

test('display search normalizes Arabic marks and both Arabic digit sets',()=>{
 assert.equal(searchText('  إِمـان ١۲  '),'امان 12');
 assert.equal(searchText('ABC'),'abc');
 assert.equal(searchText('ة ه'),'ة ه');
});

test('all search terms must match across the supplied fields',()=>{
 assert.equal(matchesSearch('احمد ۱۲',['أحمد',12]),true);
 assert.equal(matchesSearch('احمد 13',['أحمد',12]),false);
 assert.equal(matchesSearch('  ',['أحمد']),false);
});
