import {discoveryCategoryIcons,discoveryVerticalIcons,productCategoryIcons,type DiscoveryDestination,type BuiltinDiscoveryCategoryIcon,type BuiltinProductCategoryIcon} from '@bthwani/api-client';

export const categoryIconLabels:Record<BuiltinProductCategoryIcon,string>={
 grid:'شبكة', 'shopping-bag':'حقيبة تسوق', 'shopping-cart':'عربة تسوق',
 coffee:'قهوة',heart:'قلب',smartphone:'هاتف',home:'منزل',droplet:'قطرة',
 book:'كتاب',package:'غرض',briefcase:'حقيبة عمل',gift:'هدية',truck:'شاحنة',
 map:'خريطة','plus-circle':'علامة إضافة',sun:'شمس',monitor:'شاشة',
 shirt:'ملابس',star:'نجمة',tool:'أدوات',layers:'طبقات',music:'موسيقى',
 camera:'كاميرا',tag:'وسم',
};
export const categoryIconOptions=productCategoryIcons.map(value=>({value,label:categoryIconLabels[value]}));
const verticalLabels:Record<Exclude<BuiltinDiscoveryCategoryIcon,BuiltinProductCategoryIcon>,string>={
 restaurant:'مطاعم',produce:'خضروات وفواكه',meat:'لحوم',pharmacy:'صيدلية',
 bakery:'مخبوزات وحلويات',perfume:'عطور',clothing:'ملابس',electronics:'إلكترونيات',
 groceries:'بقالة',stationery:'قرطاسية',household:'المنزل',parcel:'وصل لي',
 ride:'نقل الركاب',cleaning:'منظفات',accessories:'إكسسوارات',honey:'عسل',
};
export const discoveryIconLabels:Record<BuiltinDiscoveryCategoryIcon,string>={...categoryIconLabels,...verticalLabels};
export const discoveryIconOptions=[...discoveryVerticalIcons,...discoveryCategoryIcons.filter(
 (icon):icon is BuiltinProductCategoryIcon=>productCategoryIcons.some(i=>i===icon)
)].map(value=>({value,label:discoveryIconLabels[value]}));

const suggestions:[RegExp,BuiltinDiscoveryCategoryIcon][]=[
 [/مطعم|مطاعم|طعام/, 'restaurant'],[/خضار|فاكه|فواكه/, 'produce'],[/لحم|لحوم|أسماك/, 'meat'],
 [/صيدل|دواء|أدوي/, 'pharmacy'],[/مخبز|مخابز|حلويات|حلوى/, 'bakery'],[/عطر|عطور|تجميل/, 'perfume'],
 [/ملابس|أزياء/, 'clothing'],[/إلكترون|الكترون|أجهزة/, 'electronics'],[/بقال|سوبر ماركت/, 'groceries'],
 [/قرطاس|مكتبات|كتب/, 'stationery'],[/منزل|أثاث/, 'household'],[/منظف|تنظيف/, 'cleaning'],
 [/إكسسوار|اكسسوار/, 'accessories'],[/عسل/, 'honey'],[/هدايا|هدية/, 'gift'],
];
export function suggestDiscoveryIcon(name:string,destination:DiscoveryDestination):BuiltinDiscoveryCategoryIcon{
 if(destination==='parcels')return 'parcel';
 if(destination==='rides')return 'ride';
 if(destination==='shopping')return 'shopping-bag';
 if(destination==='reservations')return 'tag';
 return suggestions.find(([pattern])=>pattern.test(name))?.[1]??'grid';
}
