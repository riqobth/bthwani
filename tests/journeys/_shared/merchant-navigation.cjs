// Public workspace navigation shared by Merchant browser journeys.
const button=(page,name)=>page.getByRole('button',{name,exact:true});

async function openMerchantSection(page,section,storeName){
 const overview=button(page,'نظرة عامة');
 if(storeName){
  const choose=button(page,storeName);
  const switcher=button(page,'تغيير المتجر');
  const selected=switcher.filter({has:page.getByText(storeName,{exact:true})});
  await choose.or(switcher).first().waitFor();
  if(!(await selected.isVisible())){
   if(await switcher.isVisible())await switcher.click();
   await choose.click();
  }
  await selected.waitFor();
 }
 await overview.waitFor();
 const target=button(page,section);
 if(!(await target.isVisible()))await button(page,'المزيد').click();
 await target.click();
}

async function openMerchantSettings(page,tab,storeName){
 await openMerchantSection(page,'إعدادات المتجر',storeName);
 await button(page,tab).click();
}

module.exports={openMerchantSection,openMerchantSettings};
