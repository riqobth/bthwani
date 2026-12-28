import {useEffect,useRef,useState} from 'react';
import {formatMoney,parseIntegerInput,ServiceError,type productClient,type Session} from '@bthwani/api-client';
import {Body,Button,Card,Field,MetricTile,Row,SectionTitle,Stack} from '@bthwani/ui/components';

type Client=ReturnType<typeof productClient>;
type Earnings=Awaited<ReturnType<Client['captainEarnings']>>;
type Receipt=Awaited<ReturnType<Client['captainEarning']>>;
function EarningReceipt({receipt}:{receipt:Receipt}){
 return <Stack gap="xs" padding="sm" background="tint" radius="medium">
  <Body emphasis="strong">{formatMoney(receipt.amountMinor,receipt.currency)}</Body>
  <Body>الطلب {receipt.orderId} · إصدار السياسة {receipt.policyVersion}</Body>
  <Body color="muted">القيد {receipt.entryId} · {receipt.confirmedAt}</Body>
 </Stack>;
}
function EarningLookup({client,session}:{client:Client;session:Session}){
 const [query,setQuery]=useState(''),[receipt,setReceipt]=useState<Receipt>();
 const [status,setStatus]=useState<'idle'|'loading'|'missing'|'error'>('idle');
 const generation=useRef(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Invalidate requests when the authenticated client or session changes.
 useEffect(()=>()=>{generation.current++;},[client,session]);
 const id=parseIntegerInput(query,1,Number.MAX_SAFE_INTEGER);
 function change(value:string){generation.current++;setQuery(value);setReceipt(undefined);setStatus('idle');}
 async function lookup(){
  if(id===null)return;
  const current=++generation.current;setReceipt(undefined);setStatus('loading');
  try{
   const result=await client.captainEarning(session,id);
   if(generation.current!==current)return;
   setReceipt(result);setStatus('idle');
  }catch(err){
   if(generation.current!==current)return;
   setStatus(err instanceof ServiceError&&err.status===404?'missing':'error');
  }
 }
 return <Card gap="md">
  <SectionTitle>البحث عن قيد طلب</SectionTitle>
  <Field label="رقم الطلب" value={query} onChangeText={change} keyboardType="numeric" maxLength={16}
   error={query&&id===null?"أدخل رقم طلب صحيحًا ضمن النطاق المدعوم.":undefined}/>
  <Button disabled={id===null||status==='loading'} onPress={()=>void lookup()}>البحث عن القيد</Button>
  {status==='loading'?<Body color="muted">جارٍ البحث…</Body>:null}
  {status==='missing'?<Body color="muted">لا يوجد قيد أرباح مؤكد لهذا الطلب في حسابك.</Body>:null}
  {status==='error'?<Body color="muted">تعذّر البحث عن القيد. أعد المحاولة.</Body>:null}
  {receipt?<EarningReceipt receipt={receipt}/>:null}
 </Card>;
}
export function CaptainEarningsPanel({earnings,client,session}:{earnings:Earnings;client:Client;session:Session}){
 return <Stack gap="lg">
  {!earnings.balances.length?<Card gap="sm"><Body emphasis="strong">لا توجد أرصدة أرباح مسجلة بعد</Body>
   <Body color="muted">تظهر الأرباح بعد تسجيلها عند اكتمال المهام المؤهلة.</Body></Card>:null}
  {earnings.balances.map(balance=><Card key={balance.currency} gap="md">
   <SectionTitle>{balance.currency}</SectionTitle>
   <Row gap="md" flexWrap="wrap">
    <MetricTile label="الأرباح المؤكدة" value={formatMoney(balance.confirmedMinor,balance.currency)} tone="success"/>
    <MetricTile label="محجوز للعهدة النقدية" value={formatMoney(balance.codReservedMinor,balance.currency)} tone="warning"/>
    <MetricTile label="المتاح" value={formatMoney(balance.availableMinor,balance.currency)} tone="accent"/>
   </Row>
  </Card>)}
  <EarningLookup client={client} session={session}/>
  <Card gap="md">
   <SectionTitle>إكراميات العملاء</SectionTitle>
   {!earnings.tips.length?<Body color="muted">لا توجد إكراميات مسجلة بعد.</Body>:null}
   {earnings.tips.map(tip=><Stack key={tip.id} gap="xs" padding="sm" background="tint" radius="medium">
    <Body emphasis="strong">{formatMoney(tip.amountMinor,tip.currency)}</Body>
    <Body>{tip.kind==='ride'?'الرحلة':'طلب التوصيل'} {tip.targetId}</Body>
    <Body color="muted">القيد {tip.id} · {tip.createdAt}</Body>
   </Stack>)}
  </Card>
  <Card gap="md">
   <SectionTitle>أحدث قيود الأرباح المؤكدة</SectionTitle>
   {!earnings.receipts.length?<Body color="muted">لا توجد قيود مؤكدة.</Body>:null}
   {earnings.receipts.map(receipt=><EarningReceipt key={receipt.entryId} receipt={receipt}/>)}
  </Card>
  <Card gap="md">
   <SectionTitle>أرباح بانتظار التأكيد</SectionTitle>
   {!earnings.pending.length?<Body color="muted">لا توجد أرباح بانتظار التأكيد.</Body>:null}
   {earnings.pending.map(item=><Stack key={item.orderId+':'+item.assignmentRevision} gap="xs" padding="sm" background="tint" radius="medium">
    <Body emphasis="strong">{formatMoney(item.amountMinor,item.currency)}</Body>
    <Body>الطلب {item.orderId} · إصدار السياسة {item.policyVersion}</Body>
   </Stack>)}
  </Card>
 </Stack>;
}
