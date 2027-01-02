import {ScrollView} from 'react-native';
import {spacing} from '@bthwani/design-system';
import {Button} from '@bthwani/ui/components';

const sections=[
 ['details','بيانات المتجر'],['operations','استقبال الطلبات'],['hours','ساعات العمل'],
 ['delivery','التوصيل والمناطق'],['branches','الفروع'],['appearance','مظهر المتجر'],
 ['pages','صفحات المتجر'],
] as const;
export type StoreSettingsSection=typeof sections[number][0];

export function StoreSettingsNavigation({section,onChange}:{section:StoreSettingsSection;onChange:(section:StoreSettingsSection)=>void}){
 return <ScrollView testID="store-settings-navigation" horizontal showsHorizontalScrollIndicator={false}
  contentContainerStyle={{gap:spacing.xs,paddingVertical:spacing.xxs}}>
  {sections.map(([id,label])=><Button key={id} selected={section===id}
   variant={section===id?'tonal':'secondary'} compact
   onPress={()=>onChange(id)}>{label}</Button>)}
 </ScrollView>;
}
