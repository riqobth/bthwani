// Resolve only the real source exports used by the standalone catalogue checks.
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
const root=path.resolve(__dirname,'../../..');
const source=file=>JSON.stringify(pathToFileURL(path.join(root,file)).href);
const api=[
 `export {normalizeDecimalDigits,parseIntegerInput,trimTrailingZeros} from ${source('packages/api-client/src/validation/integer-input.ts')};`,
 `export {measuredPriceMinor} from ${source('packages/api-client/src/measurement-price.ts')};`,
 `export {normalizeGTIN} from ${source('packages/api-client/src/operations/gtin.ts')};`,
 `export {validSharedCatalogueOffer} from ${source('packages/api-client/src/operations/shared-catalogue.ts')};`
].join('\n');
const apiUrl='data:text/javascript,'+encodeURIComponent(api);
registerHooks({resolve(specifier,context,next){
 if(specifier==='@bthwani/api-client')return {url:apiUrl,shortCircuit:true};
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
module.exports={root};
