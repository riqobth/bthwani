import type {ReactNode} from 'react';
import {AccountMenuRow,Body,Stack} from '@bthwani/ui/components';

export type AccountDestination='orders'|'subscriptions'|'addresses'|'wallet'|'support'|'appearance'|'security'|'favorites'|'savedLists'|'parcels'|'rides'|'shopping'|'offerAlerts';

const groups=[
 {label:'الطلبات والخدمات',items:[
  {id:'orders',label:'طلباتي',icon:'clipboard'},
  {id:'subscriptions',label:'الاشتراكات',icon:'award'},
  {id:'parcels',label:'وصل لي',icon:'package'},
  {id:'rides',label:'نقل الركاب',icon:'navigation'},
  {id:'shopping',label:'الشراء من المواقع العالمية',icon:'globe'},
 ]},
 {label:'التسوق',items:[
  {id:'favorites',label:'المفضلة',icon:'heart'},
  {id:'savedLists',label:'قوائم التسوق',icon:'list'},
  {id:'offerAlerts',label:'الإشعارات والتنبيهات',icon:'bell'},
  {id:'wallet',label:'رصيدي',icon:'credit-card'},
  {id:'addresses',label:'إدارة العناوين',icon:'map-pin'},
 ]},
 {label:'الحساب والمساعدة',items:[
  {id:'support',label:'تواصل معنا',icon:'help-circle'},
  {id:'appearance',label:'مظهر التطبيق',icon:'sun'},
  {id:'security',label:'الأمان والإشعارات',icon:'shield'},
 ]},
] as const;

export function CustomerAccountLinks({onOpen,appearanceContent}:{onOpen:(destination:AccountDestination)=>void;appearanceContent?:ReactNode}){
 return <Stack gap="lg" width="100%" maxWidth={620} alignSelf="center">
  {groups.map(group=><Stack key={group.label} gap="sm">
   <Body emphasis="strong" color="muted">{group.label}</Body>
   {group.items.map(({id,label,icon})=>id==='appearance'&&appearanceContent
    ?<Stack key={id} gap="sm">{appearanceContent}</Stack>
    :<AccountMenuRow key={id} label={label} icon={icon} onPress={()=>onOpen(id)}/>)}
  </Stack>)}
 </Stack>;
}
