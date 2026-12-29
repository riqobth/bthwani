import {formatMoney,moneyInputText,parseIntegerInput,parseMoneyInput,ServiceError,type productClient} from '@bthwani/api-client';
import {Body,Button,Field,Stack} from '@bthwani/ui/components';
import {useEffect,useRef,useState} from 'react';
import type {reviewCart} from '../cart/cart';
import {budgetPlanTotal,matchesBudgetOffers,suggestBudget,type BudgetQuantities} from '../cart/budget-plan';

type Review=ReturnType<typeof reviewCart>;
type Preview=Awaited<ReturnType<ReturnType<typeof productClient>['previewStoreBudget']>>;

// Comparison is read-only. Applying an edited proposal changes only the cart.
export function BudgetPreview({api,storeId,review,disabled,onApply}:{
 api:ReturnType<typeof productClient>;storeId:number;review:Review;disabled:boolean;
 onApply:(quantities:BudgetQuantities,budget:number)=>boolean
}){
 const [open,setOpen]=useState(false);
 const [budget,setBudget]=useState('');
 const [result,setResult]=useState<{scope:string;value:Preview}|null>(null);
 const [failure,setFailure]=useState<{scope:string;changed:boolean}|null>(null);
 const [loading,setLoading]=useState(false);
 const [proposal,setProposal]=useState<{scope:string;quantities:BudgetQuantities}|null>(null);
 const [notice,setNotice]=useState('');
 const sequence=useRef(0);
 const currency=review.currency;
 const amount=currency?parseMoneyInput(budget,currency):null;
 const suggested=currency&&review.total!==null?moneyInputText(review.total,currency):null;
 const scope=JSON.stringify([storeId,currency,amount,review.valid,review.items]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: scope and availability changes invalidate pending previews.
 useEffect(()=>{
  setLoading(false);setResult(null);setFailure(null);setProposal(null);
  return ()=>{sequence.current++};
 },[scope,api,disabled]);
 const current=result?.scope===scope?result.value:null;
 const error=failure?.scope===scope?failure:null;
 const quantities=proposal?.scope===scope?proposal.quantities:null;
 const proposalTotal=quantities&&amount!==null?budgetPlanTotal(review.items,quantities,amount):null;
 function propose(){
  if(!current||amount===null)return;
  const next=suggestBudget(review.items,amount);
  if(next){setProposal({scope,quantities:next});setNotice('')}
 }
 async function readPreview(amount:number,currency:string){
  return api.previewStoreBudget(storeId,{currency,budgetMinor:amount,
   items:review.items.map(item=>({itemId:item.itemId,quantity:item.quantity}))});
 }
 async function compare(){
  if(disabled||!review.valid||!currency||amount===null)return;
  const request=++sequence.current;
  setLoading(true);setFailure(null);setResult(null);setProposal(null);setNotice('');
  try{
   const value=await readPreview(amount,currency);
   if(request!==sequence.current)return;
   if(!matchesBudgetOffers(review.items,value)){setFailure({scope,changed:true});return}
   setResult({scope,value});
  }catch(error){
   if(request===sequence.current)setFailure({scope,changed:error instanceof ServiceError&&error.status===409});
  }finally{if(request===sequence.current)setLoading(false)}
 }
 async function apply(){
  if(disabled||loading||!quantities||amount===null||!currency||proposalTotal===null)return;
  const request=++sequence.current;
  setLoading(true);setFailure(null);setNotice('');
  try{
   const value=await readPreview(amount,currency);
   if(request!==sequence.current)return;
   if(!matchesBudgetOffers(review.items,value)){
    setResult(null);setProposal(null);setFailure({scope,changed:true});return;
   }
   const saved=onApply(quantities,amount);
   setNotice(saved?'تم تحديث السلة. راجعها قبل تأكيد الشراء.':'تغيرت السلة أو تعذر حفظها. راجع السلة الحالية.');
   if(saved)setProposal(null);
  }catch(error){
   if(request!==sequence.current)return;
   const changed=error instanceof ServiceError&&error.status===409;
   if(changed){setResult(null);setProposal(null)}
   setFailure({scope,changed});
  }finally{if(request===sequence.current)setLoading(false)}
 }
 return <Stack gap="sm">
  <Button compact variant="ghost" expanded={open} disabled={disabled} onPress={()=>setOpen(v=>!v)}>مقارنة الميزانية</Button>
  {open&&currency?<Stack gap="sm" padding="md" radius="control" background="tint">
   <Body color="muted">أدخل ميزانية الأصناف بعملة {currency}. لا يشمل التقدير التوصيل أو الخصومات، وتُراجع الكميات عند اختيار موقع الاستلام.</Body>
   <Field label="ميزانية الأصناف" aria-label="ميزانية الأصناف" keyboardType="decimal-pad" value={budget} disabled={disabled||loading}
    onChangeText={value=>{setBudget(value);setResult(null);setFailure(null);setProposal(null);setNotice('')}}/>
   {suggested!==null?<Button variant="ghost" disabled={disabled||loading} onPress={()=>{
    setBudget(suggested);setResult(null);setFailure(null);setProposal(null);setNotice('');
   }}>استخدام إجمالي السلة كميزانية</Button>:null}
   <Button variant="secondary" disabled={disabled||loading||amount===null||!review.valid} onPress={()=>void compare()}>
    {loading?'جارٍ التحقق…':'مقارنة الأسعار الحالية'}
   </Button>
   {error?<Body role="alert" color="warning">{error.changed?'تغيرت العروض أو الكميات. حدّث المتجر وراجع السلة.':'تعذرت المقارنة. أعد المحاولة.'}</Body>:null}
   {current?<Body role="status" color={current.remainingMinor<0?'warning':'success'}>
    {current.remainingMinor<0?'تتجاوز السلة الميزانية بمقدار ':'المتبقي من الميزانية '}{formatMoney(Math.abs(current.remainingMinor),currency)}
   </Body>:null}
   {current&&!quantities?<Button variant="secondary" disabled={disabled||loading} onPress={propose}>اقتراح سلة ضمن الميزانية</Button>:null}
   {quantities&&amount!==null?<>
    <Body color="muted">نقترح الكميات بترتيب أصناف سلتك. عدّلها حتى تناسب ميزانيتك. الكمية صفر تزيل الصنف عند التطبيق.</Body>
    {review.items.map(item=><Stack key={item.itemId} gap="xs">
     <Body>{item.expected.title} · {item.expected.unit} · {formatMoney(item.expected.priceMinor,currency)}</Body>
     <Field aria-label={'الكمية المقترحة · '+item.expected.title+' · '+item.itemId}
      keyboardType="numeric" disabled={disabled||loading} value={quantities[item.itemId]??''}
      onChangeText={value=>setProposal(old=>old?.scope===scope?
       {...old,quantities:{...old.quantities,[item.itemId]:value}}:old)}/>
    </Stack>)}
    {proposalTotal!==null?<Body role="status">إجمالي المقترح · {formatMoney(proposalTotal,currency)}</Body>:
     <Body role="alert" color="warning">راجع الكميات. يجب ألا يتجاوز المقترح الميزانية أو كميات السلة.</Body>}
    <Button variant="primary" disabled={disabled||loading||proposalTotal===null||
     !Object.values(quantities).some(value=>(parseIntegerInput(value,0,10000)??0)>0)}
     onPress={()=>void apply()}>{loading?'جارٍ التحقق…':'تطبيق السلة المقترحة'}</Button>
    <Button variant="ghost" disabled={disabled} onPress={()=>setProposal(null)}>إغلاق الاقتراح</Button>
   </>:null}
   {notice?<Body role="status">{notice}</Body>:null}
  </Stack>:null}
 </Stack>;
}
