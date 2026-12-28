import {useWindowDimensions} from 'react-native';
import {Button,Stack} from '@bthwani/ui/components';

const sections=[
 ['details','بيانات المتجر'],['operations','استقبال الطلبات'],['hours','ساعات العمل'],
 ['delivery','التوصيل والمناطق'],['branches','الفروع'],['appearance','مظهر المتجر'],
 ['pages','صفحات المتجر'],
] as const;
export type StoreSettingsSection=typeof sections[number][0];

export function StoreSettingsNavigation({section,onChange}:{section:StoreSettingsSection;onChange:(section:StoreSettingsSection)=>void}){
 const {width,fontScale}=useWindowDimensions();
 const available=width/Math.max(1,fontScale);
 const link=([id,label]:typeof sections[number],flex?:number)=><Button key={id} flex={flex}
  selected={section===id} variant={section===id?'tonal':'ghost'} compact
  onPress={()=>onChange(id)}>{label}</Button>;
 if(available<540){
  const columns=available<300?1:2;
  const rows=Array.from({length:Math.ceil(sections.length/columns)},(_,index)=>sections.slice(index*columns,(index+1)*columns));
  return <Stack testID="store-settings-navigation" gap="xs">{rows.map(row=><Stack key={row.map(([id])=>id).join('-')} flexDirection="row" gap="xs">
   {row.map(item=>link(item,1))}
  </Stack>)}</Stack>;
 }
 return <Stack testID="store-settings-navigation" flexDirection="row" flexWrap="wrap" gap="sm">{sections.map(item=>link(item))}</Stack>;
}
