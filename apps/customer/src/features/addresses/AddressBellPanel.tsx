import {useCallback,useEffect,useState} from 'react';
import type {AddressArrivalBell,Session} from '@bthwani/api-client';
import type { ProductClient as Client } from '@bthwani/api-client';
import {Banner,Body,Button,Field,Row,Stack} from '@bthwani/ui-expo/components';

function clockText(minute:number){return `${String(Math.floor(minute/60)).padStart(2,'0')}:${String(minute%60).padStart(2,'0')}`;}
export function parseBellClock(value:string):number|undefined {
 const ascii=value.replace(/[٠-٩۰-۹]/g,c=>String(c.charCodeAt(0)-(c>='۰'?0x6f0:0x660)));
 const match=/^(\d{2}):(\d{2})$/.exec(ascii);
 if(!match)return undefined;
 const h=Number(match[1]),m=Number(match[2]);
 return h<24&&m<60?h*60+m:undefined;
}

export function AddressBellPanel({client,session,id}:{client:Client;session:Session;id:number}) {
 const [open,setOpen]=useState(false);
 const [saved,setSaved]=useState<AddressArrivalBell>();
 const [mode,setMode]=useState<AddressArrivalBell['mode']>('sound');
 const [quiet,setQuiet]=useState(false);
 const [start,setStart]=useState('22:00'),[end,setEnd]=useState('07:00');
 const [attempt,setAttempt]=useState(0);
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const [failed,setFailed]=useState(false);
 const apply=useCallback((value:AddressArrivalBell)=>{
  setSaved(value);setMode(value.mode);setQuiet(value.quietStartMinute!==null);
  setStart(clockText(value.quietStartMinute??1320));setEnd(clockText(value.quietEndMinute??420));
 },[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry repeats the read
 useEffect(()=>{
  if(!open)return;
  let active=true;setSaved(undefined);setFailed(false);setMessage('');
  void client.customerAddressBell(session,id).then(value=>{if(active)apply(value);}).catch(()=>{
   if(active){setFailed(true);setMessage('تعذّر تحميل تفضيلات الجرس.');}
  });
  return ()=>{active=false;};
 },[client,session,id,open,attempt,apply]);
 const from=parseBellClock(start),to=parseBellClock(end);
 const valid=!quiet||(from!==undefined&&to!==undefined&&from!==to);
 async function save(){
  if(!saved||!valid||busy)return;
  setBusy(true);setMessage('');setFailed(false);
  try{
   const result=await client.updateCustomerAddressBell(session,id,{mode,revision:saved.revision,
    quietStartMinute:quiet&&from!=null?from:null,quietEndMinute:quiet&&to!=null?to:null});
   apply(result);setMessage('تم حفظ تفضيلات الجرس.');
  }catch{
   setSaved(undefined);setFailed(true);setMessage('لم يتأكد الحفظ. حدّث التفضيلات قبل المحاولة مجددًا.');
  }finally{setBusy(false);}
 }
 return <Stack gap="xs">
  <Button compact variant="ghost" expanded={open} disabled={busy} onPress={()=>setOpen(v=>!v)}>تفضيلات جرس الوصول</Button>
  {open?<Stack gap="sm">
   {message?<Banner tone={failed?'warning':'success'} role="status">{message}</Banner>:null}
   {failed?<Button compact variant="secondary" onPress={()=>setAttempt(v=>v+1)}>تحديث التفضيلات</Button>:null}
   {saved?<>
    <Body color="muted">اختر طريقة التنبيه لهذا العنوان. سيُستخدم التفضيل عند تفعيل جرس الوصول.</Body>
    <Row gap="xs" flexWrap="wrap">
     {([['sound','صوت'],['vibrate','اهتزاز'],['silent','صامت']] as const).map(([value,label])=>
      <Button key={value} compact selected={mode===value} variant={mode===value?'primary':'secondary'} disabled={busy} onPress={()=>setMode(value)}>{label}</Button>)}
    </Row>
    <Button compact variant="secondary" selected={quiet} disabled={busy} onPress={()=>setQuiet(v=>!v)}>
     {quiet?'إيقاف ساعات الهدوء':'تفعيل ساعات الهدوء'}
    </Button>
    {quiet?<>
     <Body color="muted">وقت اليمن، بنظام 24 ساعة. يمكن أن تمتد الفترة بعد منتصف الليل.</Body>
     <Field label="بداية الهدوء" value={start} onChangeText={setStart} maxLength={5} disabled={busy}/>
     <Field label="نهاية الهدوء" value={end} onChangeText={setEnd} maxLength={5} disabled={busy}/>
     {!valid?<Body color="warning" role="status">أدخل وقتين مختلفين مثل 22:00 و07:00.</Body>:null}
    </>:null}
    <Button disabled={busy||!valid} onPress={()=>void save()}>حفظ تفضيلات الجرس</Button>
   </>:null}
  </Stack>:null}
 </Stack>;
}
