export const navigationGroups=[
 {key:'workspace',label:'الرئيسية',items:[['overview','مركز العمليات','overview']]},
 {key:'commerce',label:'التجارة',items:[
  ['stores','مراجعة المتاجر','stores'],['merchants','إدارة التجار','merchants'],
  ['catalog','كتالوج المنتجات','catalog'],['content-reviews','مراجعات المتاجر','catalog'],
 ]},
 {key:'marketing',label:'التسويق',items:[['marketing-overview','نظرة عامة على التسويق','marketing'],['marketing-campaigns','حملات المنصة','marketing'],['promotions','العروض والكوبونات','catalog'],['content-banners','لافتات الواجهة','stores'],['marketing-results','نتائج التسويق','analytics']]},
 {key:'operations',label:'التشغيل',items:[
  ['order-monitor','متابعة الطلبات','catalog'],['dispatch-monitor','متابعة التوصيل','geography'],
  ['captains','إدارة الكباتن','captains'],['fleet','الأسطول والمركبات','captains'],
  ['logistics','الطرود واللوجستيات','catalog'],['mobility','نقل الركاب','captains'],
 ]},
 {key:'finance',label:'المالية',items:[
  ['wallets','شحن المحافظ','wallets'],['ledger','دفتر الأستاذ','ledger'],
  ['return-payment-evidence','أدلة دفع المرتجعات','ledger'],
 ]},
 {key:'support',label:'خدمة العملاء',items:[['support','دعم الطلبات','support']]},
 {key:'reports',label:'التقارير',items:[['analytics','التحليلات','analytics']]},
 {key:'platform',label:'إدارة المنصة',items:[
  ['geography','المدن ومناطق الخدمة','geography'],['policies','السياسات','security'],['appearance','محرر المظهر','stores'],
 ]},
 {key:'account',label:'الحساب والأمان',items:[['security','أمان الحساب','security']]},
] satisfies {key:string;label:string;items:[string,string,string][]}[];

export function operatorGroupFor(section:string){
 return navigationGroups.find(group=>group.items.some(([key])=>key===section))?.key;
}
