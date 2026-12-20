// Operate the same sidebar or compact drawer that an Operator uses.
async function openOperatorSection(page,name){
 const item=page.getByRole('menuitem',{name,exact:true}).first();
 const show=page.getByRole('button',{name:'فتح القائمة',exact:true});
 if(!(await item.isVisible())&&await show.isVisible()&&!(await page.locator('.ant-drawer-open').count()))await show.click();
 if(!(await item.isVisible())){
  const groups=page.locator('.ant-menu-submenu-title');
  for(let i=0;i<await groups.count();i++){
   const group=groups.nth(i);
   if(await group.getAttribute('aria-expanded')!=='true')await group.click();
   if(await item.isVisible())break;
  }
 }
 await item.click();
}
async function operatorLogout(page){
 await page.getByRole('button',{name:'الحساب',exact:true}).click();
 await page.getByRole('menuitem',{name:'تسجيل الخروج',exact:true}).click();
}
module.exports={openOperatorSection,operatorLogout};
