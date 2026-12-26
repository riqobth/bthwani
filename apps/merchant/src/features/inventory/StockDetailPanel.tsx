import {LotCountPanel} from './LotCountPanel';
import { StockLotPanel } from './StockLotPanel';
import type { StockDetail,StockMovementPage,StockReservationPage } from '@bthwani/api-client';
import { Banner,Body,Button,Card,MetricTile,Row,SectionTitle } from '@bthwani/ui-expo/components';
import { useRef,useState } from 'react';
import { StockTransferPanel,type StockLocationActions } from './StockTransferPanel';
import {CountApprovalHistoryPanel} from './CountApprovalHistoryPanel';
import {StockCountPanel,type StockCountActions} from './StockCountPanel';
import {StockShipmentsPanel,type ShipmentActions} from './StockShipmentsPanel';
import {PurchaseOrdersPanel,type PurchaseActions} from './PurchaseOrdersPanel';
import {StockReceivingPanel,type StockReceivingActions} from './StockReceivingPanel';

const kinds={opening:'رصيد افتتاحي',recount:'جرد الكمية',unit_recount:'جرد بوحدة جديدة',reserve:'حجز',release:'تحرير',consume:'استهلاك',transfer_in:'وارد من نقل',transfer_out:'صادر في نقل',receive:'استلام مخزون'};
const states={held:'محجوز',released:'محرر',consumed:'مستهلك'};
export type StockInspection={
 storeId:number;
 itemId:number;
 result:StockDetail|'loading'|'unavailable';
};

export type ReadStockHistory={
 movements:(itemId:number,stockId:string,before:string)=>Promise<StockMovementPage|null>;
 reservations:(itemId:number,stockId:string,before:number)=>Promise<StockReservationPage|null>;
};

export function StockDetailPanel({result,busy,onReload,onClose,history,locations,counts,receiving,purchases,shipments}:{result:StockInspection['result'];busy:boolean;onReload:()=>void;onClose:()=>void;history:ReadStockHistory;locations:StockLocationActions;counts:StockCountActions;receiving:StockReceivingActions;purchases:PurchaseActions;shipments:ShipmentActions}){
 const detail=typeof result==='object'?result:null;
 const identity=detail?`${detail.storeId}:${detail.itemId}:${detail.stockId}`:'';
 return <Card gap="sm" padding="md">
  <SectionTitle>تفاصيل المخزون</SectionTitle>
  {result==='loading'?<Body role="status">جارٍ تحميل تفاصيل المخزون.</Body>:null}
  {result==='unavailable'?<Banner tone="warning" role="alert">تعذّر عرض تفاصيل المخزون. أعد المحاولة.</Banner>:null}
  <Button disabled={busy} onPress={onReload}>تحديث تفاصيل المخزون</Button>
  {detail?<>
   <StockTransferPanel key={identity} itemId={detail.itemId} stockId={detail.stockId} actions={locations} counts={counts} receiving={receiving} busy={busy} onReloadDetail={onReload}/>
   <StockCountPanel key={`count-${identity}`} detail={{...detail,expectedMovement:detail.recentMovements[0]?.id}} actions={counts} busy={busy} onReload={onReload}/>
   <CountApprovalHistoryPanel key={`approval-${identity}`} itemId={detail.itemId} stockId={detail.stockId} read={counts.history} busy={busy}/>
   <StockReceivingPanel key={`receive-${identity}`} detail={detail} actions={receiving} busy={busy} onReload={onReload}/>
   <StockShipmentsPanel key={`shipments-${identity}`} storeId={detail.storeId} itemId={detail.itemId} stockId={detail.stockId} unit={detail.unit} actions={shipments} locations={locations} busy={busy}/>
   <LotCountPanel key={`lot-count-${identity}`} storeId={detail.storeId} itemId={detail.itemId} root={detail.stockId} actions={purchases.lotCounts} locations={locations} busy={busy}/>
   <StockLotPanel key={`lots-${identity}`} itemId={detail.itemId} root={detail.stockId} actions={purchases} locations={locations} busy={busy}/>
   <PurchaseOrdersPanel key={`purchases-${identity}`} storeId={detail.storeId} itemId={detail.itemId} stockId={detail.stockId} stockVersion={detail.recentMovements[0]?.id} unit={detail.unit} actions={purchases} locations={locations} busy={busy}/>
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
   <Body key={r.orderId}>طلب {r.orderId} · {states[r.state]} · {r.quantity} {r.unit}{r.origin==='legacy_snapshot'?' · التزام سابق':''}</Body>)}
  {reservation.failed?<Body role="alert" color="warning">تعذّر عرض الحجوزات الأقدم. أعد المحاولة.</Body>:null}
  {(reservation.page?.more??detail.moreReservations)&&reservationTail?<Button disabled={busy} onPress={()=>reservation.load(reservationTail)}>عرض حجوزات أقدم</Button>:null}
  {reservation.page?<Button disabled={busy} onPress={reservation.reset}>العودة إلى أحدث الحجوزات</Button>:null}
  <Body>{movement.page?'حركات المخزون الأقدم':'أحدث حركات المخزون'}</Body>
  {movements.map(m=><Body key={m.id}>
   {kinds[m.kind]} · {m.kind==='unit_recount'?'السابق: '+m.availableBefore+' '+m.previousUnit+' · الحالي: '+m.availableAfter+' '+m.unit:(m.availableBefore===null?'':m.availableBefore+' ← ')+m.availableAfter+' '+m.unit}{m.orderId===null?'':' · طلب '+m.orderId}{m.origin==='legacy_baseline'?' · رصيد عند الترحيل':''}
  </Body>)}
  {movement.failed?<Body role="alert" color="warning">تعذّر عرض الحركات الأقدم. أعد المحاولة.</Body>:null}
  {(movement.page?.more??detail.moreMovements)&&movementTail?<Button disabled={busy} onPress={()=>movement.load(movementTail)}>عرض حركات أقدم</Button>:null}
  {movement.page?<Button disabled={busy} onPress={movement.reset}>العودة إلى أحدث الحركات</Button>:null}
 </>
}
