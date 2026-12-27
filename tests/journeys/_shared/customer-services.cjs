async function openCustomerService(page,name){
 await page.goto(new URL(page.url()).origin+'/');
 await page.getByRole('button',{name:'كل التصنيفات',exact:true}).click();
 await page.getByRole('button',{name,exact:true}).last().click();
}
module.exports={openCustomerService};
