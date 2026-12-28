import assert from 'node:assert/strict';
import test from 'node:test';
import {barcodeLabel} from './barcode-label.ts';

test('EAN-13 encodes the approved GTIN with guards and quiet zones',()=>{
 const label=barcodeLabel('04006381333931');
 assert.equal(label.symbology,'EAN-13');
 assert.equal(label.text,'4006381333931');
 assert.equal(label.modules.length,113);
 assert.equal(label.modules.slice(0,11),'00000000000');
 assert.equal(label.modules.slice(11,106),[
  '101','0001101','0100111','0101111','0111101','0001001','0110011',
  '01010','1000010','1000010','1000010','1110100','1000010','1100110','101',
 ].join(''));
 assert.equal(label.modules.slice(106),'0000000');
});

test('rejects missing, malformed and invalid identifiers',()=>{
 for(const value of ['', '123', '04006381333932','00000000000000','0400638133393x'])
  assert.throws(()=>barcodeLabel(value));
});

test('a nonzero GTIN-14 uses interleaved two-of-five and preserves all digits',()=>{
 const label=barcodeLabel('10012345678902');
 assert.equal(label.symbology,'ITF-14');
 assert.equal(label.text,'10012345678902');
 assert.equal(label.modules.length,155);
 assert.equal(label.modules.slice(10,14),'1010');
 assert.equal(label.modules.slice(140,145),'11101');
});
