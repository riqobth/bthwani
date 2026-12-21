// Operate the same sidebar or compact drawer that an Operator uses.
const {navigationGroups}=require('../../../apps/operator/src/ui/navigation-groups.ts');

// Await the authenticated shell, then open only the canonical owning submenu.
async function openOperatorMenu(page){
 await page.getByLabel('البحث في الأقسام والمتاجر والحملات وحالات الدعم',{exact:true}).waitFor();
 const show=page.getByRole('button',{name:'فتح القائمة',exact:true});
 const compact=await show.isVisible();
 const menu=compact?page.locator('.ant-drawer .ant-menu-root:visible').first():page.locator('.ant-menu-root:visible').first();
 if(compact&&!(await page.locator('.ant-drawer-open').count()))await show.click();
 await menu.waitFor();
 return menu;
}
async function revealOperatorGroup(menu,group){
 if(group.key==='workspace'||group.items.length===1)return;
 const title=menu.locator('.ant-menu-submenu-title').filter({hasText:group.label});
 await title.waitFor();
 if(await title.getAttribute('aria-expanded')!=='true')await title.click();
}
async function openOperatorSection(page,name){
 const group=navigationGroups.find(g=>g.items.some(([,label])=>label===name));
 if(!group)throw new Error('Unknown Operator section: '+name);
 const menu=await openOperatorMenu(page);
 const visibleName=group.items.length===1&&group.key!=='workspace'?group.label:name;
 const item=menu.getByRole('menuitem',{name:visibleName,exact:true}).first();
 if(!(await item.isVisible()))await revealOperatorGroup(menu,group);
 const compact=await page.getByRole('button',{name:'فتح القائمة',exact:true}).isVisible();
 await item.click();
 // A compact selection closes the drawer. Wait for its exit animation so
 // a subsequent selection cannot interact with a disappearing menu.
 if(compact)await menu.waitFor({state:'hidden'});
}
async function operatorLogout(page){
 await page.getByRole('button',{name:'ملف المشغل',exact:true}).click();
 await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).click();
}
module.exports={openOperatorMenu,revealOperatorGroup,openOperatorSection,operatorLogout};
