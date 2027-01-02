export const navigationGroups=[
 {key:'workspace',label:'الرئيسية',items:[['overview','الرئيسية','overview']]},
 {key:'stores',label:'إدارة المتاجر',items:[
  ['stores','اعتماد المتاجر','stores'],['merchants','حسابات التجار','merchants'],
  ['content-reviews','تقييمات المتاجر','stores'],
 ]},
 {key:'products',label:'الكتالوج والمنتجات',items:[['catalog','كتالوج المنتجات','catalog']]},
 {key:'orders',label:'إدارة الطلبات',items:[['order-monitor','متابعة الطلبات','catalog']]},
 {key:'marketing',label:'التسويق',items:[['marketing-overview','نظرة عامة على التسويق','marketing'],['delivery-subscriptions','اشتراكات التوصيل','marketing'],['marketing-campaigns','حملات المنصة','marketing'],['promotions','العروض والكوبونات','catalog'],['content-banners','لافتات الواجهة','stores'],['content-reels','ريلز الاكتشاف','stores'],['marketing-results','نتائج التسويق','analytics']]},
 {key:'operations',label:'التشغيل',items:[
  ['dispatch-monitor','متابعة التوصيل','geography'],
  ['captains','إدارة الكباتن','captains'],['fleet','الأسطول والمركبات','captains'],
  ['logistics','وصل لي','catalog'],['mobility','نقل الركاب','captains'],
  ['global-shopping','الشراء من المواقع العالمية','catalog'],
  ['classifieds','السوق المفتوح','stores'],
 ]},
 {key:'finance',label:'المالية',items:[
  ['wallets','مطابقة شحن المحافظ','wallets'],['payouts','سحب المستحقات','wallets'],['wallet-changes','مراجعة تغيير المحافظ','wallets'],['merchant-wallet-changes','مراجعة تغيير محافظ التجار','wallets'],['captain-wallet-changes','مراجعة تغيير محافظ الكباتن','wallets'],['ledger','دفتر الأستاذ','ledger'],
  ['captain-pay','أجور الكباتن','ledger'],
  ['captain-payouts','سحب أرباح الكباتن','wallets'],
  ['return-payment-evidence','أدلة دفع المرتجعات','ledger'],
 ]},
 {key:'support',label:'خدمة العملاء',items:[['support','دعم الطلبات','support']]},
 {key:'reports',label:'التقارير',items:[['analytics','التحليلات','analytics']]},
 {key:'company',label:'إدارة الشركة',items:[
  ['company-employees','الموظفون','captains'],
  ['company-accounting','المالية الداخلية','ledger'],
 ]},
 {key:'platform',label:'إدارة المنصة',items:[
  ['discovery-categories','تصنيفات الصفحة الرئيسية','overview'],['geography','المدن ومناطق الخدمة','geography'],['policies','مركز السياسات','security'],['appearance','محرر المظهر','stores'],['developer','إدارة المطورين','security'],
  ['system-observability','مراقبة النظام','analytics'],['feature-feasibility','دراسات الجدوى','analytics'],
 ]},
] satisfies {key:string;label:string;items:[string,string,string][]}[];

export function operatorGroupFor(section:string){
 return navigationGroups.find(group=>group.items.some(([key])=>key===section))?.key;
}

// Personal account controls are available from the header.
export const personalSections=[['security','أمان الحساب','security']] satisfies [string,string,string][];
