const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const base=path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/operator/src/features/catalog');
const {categoryOptions,suggestCategories,uniqueSuggestedCategory}=require(path.join(base,'catalogue-category-suggestions.js'));
const {resolveImportCategory}=require(path.join(base,'catalogue-import-categories.js'));
const categories=[
 {id:1,parentId:null,sortOrder:1,nameAr:'الأغذية',nameEn:'Food',aliases:[],active:true},
 {id:2,parentId:1,sortOrder:1,nameAr:'الألبان',nameEn:'Dairy',aliases:['حليب'],active:true},
 {id:3,parentId:1,sortOrder:2,nameAr:'المشروبات',nameEn:'Drinks',aliases:['عصير'],active:true},
 {id:4,parentId:1,sortOrder:3,nameAr:'قديم',nameEn:'Old',aliases:[],active:false},
];
const options=categoryOptions(categories);
test('suggests active whole-word matches with normalized Arabic and leaves ties for review',()=>{
 assert.equal(uniqueSuggestedCategory('حَلِيب طازج',options),2);
 assert.equal(uniqueSuggestedCategory('حليب وعصير',options),2);
 assert.equal(uniqueSuggestedCategory('حليب عصير',options),null);
 assert.equal(uniqueSuggestedCategory('حليبات',options),null);
 assert.equal(suggestCategories('قديم',options).length,0);
});
test('resolves full paths and never falls back for unknown or ambiguous paths',()=>{
 assert.equal(resolveImportCategory({category:'الاغذية / الالبان'},options,3),2);
 assert.equal(resolveImportCategory({category:'الأغذية / قديم'},options,3),null);
 assert.equal(resolveImportCategory({},options,3),3);
 assert.equal(resolveImportCategory({},options,4),null);
 assert.equal(resolveImportCategory({category:'الأغذية / الألبان'},[...options,{...options[1],id:9}],3),null);
});
