import {productCategoryTree,type ProductCategory} from '@bthwani/api-client';

export function categoryOptions(categories:ProductCategory[]|null){
 return productCategoryTree(categories??[]).filter(({category})=>category.active)
  .map(({category,path})=>({id:category.id,path,terms:[category.nameAr,category.nameEn,...category.aliases]}));
}
export type CategoryOption=ReturnType<typeof categoryOptions>[number];
export function normalizeCategoryText(value:string){
 return value.toLowerCase().replace(/[أإآٱ]/g,'ا').replace(/[ـً-ْٰ]/g,'')
  .replace(/[\s\p{P}،؛؟]+/gu,' ').trim();
}
// Suggestions are advisory. A unique longest whole-word match can be applied
// explicitly by the operator. Ties remain for manual review.
export function suggestCategories(title:string,options:CategoryOption[]){
 const words=' '+normalizeCategoryText(title)+' ';
 return options.map(option=>({option,score:Math.max(0,...option.terms.map(term=>{
  const normalized=normalizeCategoryText(term);
  return normalized.length>=3&&words.includes(' '+normalized+' ')?normalized.length:0;
 }))})).filter(x=>x.score>0).sort((a,b)=>b.score-a.score||a.option.id-b.option.id).slice(0,3);
}
export function uniqueSuggestedCategory(title:string,options:CategoryOption[]){
 const matches=suggestCategories(title,options);
 const first=matches[0];
 return first&&(!matches[1]||first.score>matches[1].score)?first.option.id:null;
}
