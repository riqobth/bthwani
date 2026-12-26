async function searchStore(page,value){
 await page.getByRole('button',{name:'البحث في المنتجات',exact:true}).click();
 const dialog=page.getByTestId('store-product-search');
 await dialog.getByLabel('عبارة بحث منتجات المتجر',{exact:true}).fill(value);
 await dialog.getByRole('button',{name:'عرض النتائج في المتجر',exact:true}).click();
 await dialog.waitFor({state:'hidden'});
}

module.exports={searchStore};
