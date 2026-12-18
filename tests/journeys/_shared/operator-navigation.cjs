// Operate the same sidebar or compact drawer that an Operator uses.
async function openOperatorSection(page,name){
 const item=page.getByRole('menuitem',{name,exact:true});
 const show=page.getByRole('button',{name:'فتح القائمة',exact:true});
 await item.or(show).first().waitFor();
 if(!(await item.isVisible()))await show.click();
 await item.click();
}
async function operatorLogout(page){
 await page.getByRole('button',{name:'الحساب',exact:true}).click();
 await page.getByRole('menuitem',{name:'تسجيل الخروج',exact:true}).click();
}
module.exports={openOperatorSection,operatorLogout};
