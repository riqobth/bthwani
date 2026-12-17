import { Button, SectionTitle, Body, Stack } from '@bthwani/ui-expo/components';
import { useRef, useState } from 'react';
import type { StockDetail, StockMovementPage } from '@bthwani/api-client';

const kinds={opening:'رصيد افتتاحي',recount:'جرد الكمية',unit_recount:'جرد بوحدة جديدة',reserve:'حجز',release:'تحرير',consume:'استهلاك'};
const states={held:'محجوز',released:'محرر',consumed:'مستهلك'};
export type StockInspection={
 storeId:number;
 itemId:number;
 result:StockDetail|'loading'|'unavailable';
};

export type ReadOlderMovements=(itemId:number, stockId:string, before:string)=>Promise<StockMovementPage|null>;

export function StockDetailPanel({result,busy,onReload,onClose,onOlder}:{result:StockInspection['result'];busy:boolean;onReload:()=>void;onClose:()=>void;onOlder:ReadOlderMovements}){
 const detail=typeof result==='object'?result:null;
 return <Stack gap="sm" padding="md" borderWidth={1} borderColor="border" radius="medium">
  <SectionTitle align="right">تفاصيل المخزون</SectionTitle>
  {result==='loading'?<Body align="right" role="status">جارٍ تحميل تفاصيل المخزون.</Body>:null}
  {result==='unavailable'?<Body align="right" role="alert" color="warning">تعذّر عرض تفاصيل المخزون. أعد المحاولة.</Body>:null}
  <Button disabled={busy} onPress={onReload}>تحديث تفاصيل المخزون</Button>
  {detail?<StockSnapshot detail={detail} busy={busy} onOlder={onOlder}/>:null}
  <Button disabled={busy} onPress={onClose}>إغلاق تفاصيل المخزون</Button>
 </Stack>
}

function StockSnapshot({detail,busy,onOlder}:{detail:StockDetail;busy:boolean;onOlder:ReadOlderMovements}){
 const [page,setPage]=useState<StockMovementPage>();
 const [failed,setFailed]=useState(false);
 const loading=useRef(false);
 const movements=page?.movements??detail.recentMovements;
 const more=page?.more??detail.moreMovements;
 const tail=movements.at(-1)?.id;
 async function loadOlder(){
  if(!tail||busy||loading.current)return;
  loading.current=true;setFailed(false);
  try{
   const older=await onOlder(detail.itemId,detail.stockId,tail);
   if(older)setPage(older);
   else setFailed(true);
  }finally{loading.current=false}
 }
 return <>
  <Body align="right">المتاح: {detail.availableQty} · المحجوز: {detail.heldQty} · {detail.unit}</Body>
  <Body align="right">هذه قراءة للرصيد المتاح والالتزامات المسجلة، وليست جردًا فعليًا للمستودع.</Body>
  <Body align="right">أحدث الحجوزات</Body>
  {detail.recentReservations.length===0?<Body align="right">لا توجد حجوزات مسجلة.</Body>:detail.recentReservations.map(r=>
   <Body key={r.orderId} align="right">طلب {r.orderId} · {states[r.state]} · {r.quantity} {r.unit}{r.origin==='legacy_snapshot'?' · التزام سابق':''}</Body>)}
  {detail.moreReservations?<Body align="right">نعرض أحدث 20 حجزًا فقط.</Body>:null}
  <Body align="right">{page?'حركات المخزون الأقدم':'أحدث حركات المخزون'}</Body>
  {movements.map(m=><Body key={m.id} align="right">
   {kinds[m.kind]} · {m.kind==='unit_recount'?'السابق: '+m.availableBefore+' '+m.previousUnit+' · الحالي: '+m.availableAfter+' '+m.unit:(m.availableBefore===null?'':m.availableBefore+' ← ')+m.availableAfter+' '+m.unit}{m.orderId===null?'':' · طلب '+m.orderId}{m.origin==='legacy_baseline'?' · رصيد عند الترحيل':''}
  </Body>)}
  {failed?<Body align="right" role="alert" color="warning">تعذّر عرض الحركات الأقدم. أعد المحاولة.</Body>:null}
  {more&&tail?<Button disabled={busy} onPress={loadOlder}>عرض حركات أقدم</Button>:null}
  {page?<Button disabled={busy} onPress={()=>{setFailed(false);setPage(undefined)}}>العودة إلى أحدث الحركات</Button>:null}
 </>
}
