export const navigationGroups=[
 {key:'workspace',label:'مساحة العمل',items:[['overview','مركز العمليات','overview'],['analytics','التحليلات','analytics']]},
 {key:'commerce',label:'المتاجر والمحتوى',items:[
  ['stores','مراجعة المتاجر','stores'],['appearance','محرر المظهر','stores'],
  ['promotions','العروض والكوبونات','catalog'],['content-banners','لافتات الواجهة','stores'],['content-reviews','مراجعات المتاجر','catalog'],['merchants','إدارة التجار','merchants'],
 ]},
 {key:'operations',label:'التشغيل والدعم',items:[
  ['support','دعم الطلبات','support'],['captains','إدارة الكباتن','captains'],['fleet','الأسطول والمركبات','captains'],
  ['logistics','الطرود واللوجستيات','catalog'],['mobility','نقل الركاب','captains'],['geography','المدن ومناطق الخدمة','geography'],['policies','السياسات','security'],
 ]},
 {key:'finance',label:'المالية',items:[
  ['wallets','شحن المحافظ','wallets'],['ledger','دفتر الأستاذ','ledger'],
  ['return-payment-evidence','أدلة دفع المرتجعات','ledger'],
 ]},
 {key:'account',label:'الحساب',items:[['security','أمان الحساب','security']]},
] satisfies {key:string;label:string;items:[string,string,string][]}[];
const links=navigationGroups.flatMap(group=>group.items);
const validSections=new Set<string>(links.map(([key])=>key));
