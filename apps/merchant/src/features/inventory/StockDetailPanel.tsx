import type { StockInspection, ReadStockHistory, StockLocationActions, StockCountActions, ShipmentActions, PurchaseActions, StockReceivingActions } from './contracts';
import { LotCountPanel } from './counts/LotCountPanel';
import { StockLotPanel } from './lots/StockLotPanel';
import type { StockDetail } from '@bthwani/api-client';
import type { GTINAccess } from '../catalog/identity/GTINLookup';
import { ReplenishmentPanel } from './replenishment/ReplenishmentPanel';
import { ReorderSettings } from './reorder/ReorderSettings';
import { Banner, Body, Button, Card, MetricTile, Row, SectionTitle } from '@bthwani/ui/components';
import { useRef, useState } from 'react';
import { StockTransferPanel } from './locations/StockTransferPanel';

import { CountApprovalHistoryPanel } from './counts/CountApprovalHistoryPanel';
import { StockCountPanel } from './counts/StockCountPanel';

import { StockShipmentsPanel } from './locations/StockShipmentsPanel';

import { PurchaseOrdersPanel } from './purchases/PurchaseOrdersPanel';

import { StockReceivingPanel } from './receiving/StockReceivingPanel';

const kinds={opening:'رصيد افتتاحي',recount:'جرد الكمية',unit_recount:'جرد بوحدة جديدة',reserve:'حجز',release:'تحرير',consume:'استهلاك',transfer_in:'وارد من نقل',transfer_out:'صادر في نقل',receive:'استلام مخزون'};
const states={held:'محجوز',released:'محرر',consumed:'مستهلك',removed:'غير متاح بعد تعديل الطلب'};

export function StockDetailPanel({result,busy,onReload,onClose,history,locations,counts,receiving,purchases,shipments,access,focusStock}:{result:StockInspection['result'];busy:boolean;onReload:()=>void;onClose:()=>void;history:ReadStockHistory;locations:StockLocationActions;counts:StockCountActions;receiving:StockReceivingActions;purchases:PurchaseActions;shipments:ShipmentActions;access:GTINAccess;focusStock?:string}){
 const detail=typeof result==='object'?result:null;
 const identity=detail?`${detail.storeId}:${detail.itemId}:${detail.stockId}`:'';
 return <Card gap="sm" padding="md">
  <SectionTitle>تفاصيل المخزون</SectionTitle>
  {result==='loading'?<Body role="status">جارٍ تحميل تفاصيل المخزون.</Body>:null}
  {result==='unavailable'?<Banner tone="warning" role="alert">تعذّر عرض تفاصيل المخزون. أعد المحاولة.</Banner>:null}
  <Button disabled={busy} onPress={onReload}>تحديث تفاصيل المخزون</Button>
  {detail?<>
   <ReplenishmentPanel key={`advice-${identity}`} storeId={detail.storeId} itemId={detail.itemId} stockId={detail.stockId}
    disabled={busy||!access.active} read={id=>access.client.replenishmentEvidence(access.session,detail.storeId,id)}/>
   <ReorderSettings key={`reorder-${identity}-${focusStock??""}`} access={access} itemId={detail.itemId} focusStock={focusStock}/>
   <StockTransferPanel key={identity} itemId={detail.itemId} stockId={detail.stockId} actions={locations} counts={counts} receiving={receiving} busy={busy} onReloadDetail={onReload}/>
   <StockCountPanel key={`count-${identity}`} detail={{...detail,expectedMovement:detail.recentMovements[0]?.id}} actions={counts} busy={busy} onReload={onReload}/>
   <CountApprovalHistoryPanel key={`approval-${identity}`} itemId={detail.itemId} stockId={detail.stockId} read={counts.history} busy={busy}/>
   <StockReceivingPanel key={`receive-${identity}`} detail={detail} actions={receiving} busy={busy} onReload={onReload}/>
   <StockShipmentsPanel key={`shipments-${identity}`} storeId={detail.storeId} itemId={detail.itemId} stockId={detail.stockId} unit={detail.unit} actions={shipments} locations={locations} busy={busy}/>
   <LotCountPanel key={`lot-count-${identity}`} storeId={detail.storeId} itemId={detail.itemId} root={detail.stockId} actions={purchases.lotCounts} locations={locations} busy={busy}/>
   <StockLotPanel key={`lots-${identity}`} itemId={detail.itemId} root={detail.stockId} actions={purchases} locations={locations} busy={busy}/>
   <PurchaseOrdersPanel key={`purchases-${identity}`} storeId={detail.storeId} itemId={detail.itemId} stockId={detail.stockId} unit={detail.unit} actions={purchases} locations={locations} busy={busy}/>
   <StockSnapshot key={identity} detail={detail} busy={busy} history={history}/>
  </>:null}
  <Button disabled={busy} onPress={onClose}>إغلاق تفاصيل المخزون</Button>
 </Card>
}

function useOlderPage<Cursor,Page>(read:(cursor:Cursor)=>Promise<Page|null>){
 const [page,setPage]=useState<Page>();
 const [failed,setFailed]=useState(false);
 const loading=useRef(false);
 async function load(cursor:Cursor){
  if(loading.current)return;
  loading.current=true;setFailed(false);
  try{
   const older=await read(cursor);
   if(older)setPage(older);
   else setFailed(true);
  }finally{loading.current=false}
 }
 function reset(){setFailed(false);setPage(undefined)}
 return {page,failed,load,reset};
}

function StockSnapshot({detail,busy,history}:{detail:StockDetail;busy:boolean;history:ReadStockHistory}){
 const movement=useOlderPage((before:string)=>history.movements(detail.itemId,detail.stockId,before));
 const reservation=useOlderPage((before:number)=>history.reservations(detail.itemId,detail.stockId,before));
 const movements=movement.page?.movements??detail.recentMovements;
 const reservations=reservation.page?.reservations??detail.recentReservations;
 const movementTail=movements.at(-1)?.id;
 const reservationTail=reservations.at(-1)?.orderId;
 return <>
  <Row gap="sm" flexWrap="wrap">
   <MetricTile label={`المتاح (${detail.unit})`} value={detail.availableQty} tone={Number(detail.availableQty)>0?'success':'warning'}/>
   <MetricTile label={`المحجوز (${detail.unit})`} value={detail.heldQty} tone={Number(detail.heldQty)>0?'accent':'neutral'}/>
  </Row>
  <Body>هذه قراءة للرصيد المتاح والالتزامات المسجلة، وليست جردًا فعليًا للمستودع.</Body>
  <Body>{reservation.page?'الحجوزات الأقدم':'أحدث الحجوزات'}</Body>
  {reservations.length===0?<Body>لا توجد حجوزات مسجلة.</Body>:reservations.map(r=>
   <Body key={r.orderId}>طلب {r.orderId} · {states[r.state]} · {r.quantity} {r.unit}</Body>)}
  {reservation.failed?<Body role="alert" color="warning">تعذّر عرض الحجوزات الأقدم. أعد المحاولة.</Body>:null}
  {(reservation.page?.more??detail.moreReservations)&&reservationTail?<Button disabled={busy} onPress={()=>reservation.load(reservationTail)}>عرض حجوزات أقدم</Button>:null}
  {reservation.page?<Button disabled={busy} onPress={reservation.reset}>العودة إلى أحدث الحجوزات</Button>:null}
  <Body>{movement.page?'حركات المخزون الأقدم':'أحدث حركات المخزون'}</Body>
  {movements.map(m=><Body key={m.id}>
   {kinds[m.kind]} · {m.kind==='unit_recount'?'السابق: '+m.availableBefore+' '+m.previousUnit+' · الحالي: '+m.availableAfter+' '+m.unit:(m.availableBefore===null?'':m.availableBefore+' ← ')+m.availableAfter+' '+m.unit}{m.orderId===null?'':' · طلب '+m.orderId}
  </Body>)}
  {movement.failed?<Body role="alert" color="warning">تعذّر عرض الحركات الأقدم. أعد المحاولة.</Body>:null}
  {(movement.page?.more??detail.moreMovements)&&movementTail?<Button disabled={busy} onPress={()=>movement.load(movementTail)}>عرض حركات أقدم</Button>:null}
  {movement.page?<Button disabled={busy} onPress={movement.reset}>العودة إلى أحدث الحركات</Button>:null}
 </>
}
