import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {validProductContent,parseProductContent,emptyProductContent}=await import('./product-content.ts');
test('bilingual product text validates Unicode and optional empty values',()=>{
 assert.equal(validProductContent(emptyProductContent),true);
 assert.equal(validProductContent({nameEn:'Coffee',descriptionAr:'قهوة\nمحلية',descriptionEn:'Local coffee'}),true);
 for(const value of [{...emptyProductContent,nameEn:' Coffee'},{...emptyProductContent,nameEn:'a\nb'},
  {...emptyProductContent,descriptionAr:'a\tb'},{...emptyProductContent,nameEn:'😀'.repeat(121)},
  {...emptyProductContent,extra:''}])assert.equal(validProductContent(value),false);
 assert.throws(()=>parseProductContent({nameEn:'Coffee'}));
});
