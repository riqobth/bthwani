import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){
 if(specifier==='./business-contact-url')return next('./business-contact-url.ts',context);
 return next(specifier,context);
}});
const {businessContactUrl}=await import('./business-contact-url');

test('published business numbers produce only telephone and WhatsApp links',()=>{
 assert.equal(businessContactUrl('phone','+967771234567'),'tel:+967771234567');
 assert.equal(businessContactUrl('whatsapp','+967771234567'),'https://wa.me/967771234567');
 for(const number of [null,'','0771234567','+012345678','+1234567','+1234567890123456',
  '+967771234567?text=x','+967771234567/evil','javascript:alert(1)',' +967771234567']){
  assert.equal(businessContactUrl('phone',number),undefined);
  assert.equal(businessContactUrl('whatsapp',number),undefined);
 }
});
