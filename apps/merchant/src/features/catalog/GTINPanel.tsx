import {useCallback,useEffect,useRef,useState} from 'react';
import {normalizeGTIN,ServiceError,type productClient,type Session,type CatalogItem} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,ItemTitle,Stack} from '@bthwani/ui-expo/components';
import {BarcodeCamera,cameraAvailable} from './BarcodeCamera';

export type GTINAccess={client:ReturnType<typeof productClient>;session:Session;storeId:number;active:boolean};

function CodeInput({value,onChange,active,disabled}:{value:string;onChange:(v:string)=>void;active:boolean;disabled:boolean}){
 const [scanning,setScanning]=useState(false);
 useEffect(()=>{if(!active)setScanning(false)},[active]);
 return <Stack gap="sm">
  <Field label="باركود المنتج" value={value} onChangeText={onChange} keyboardType="numeric" disabled={disabled}/>
  {cameraAvailable&&active&&!scanning?<Button variant="secondary" disabled={disabled} onPress={()=>setScanning(true)}>مسح بالكاميرا</Button>:null}
  {active&&scanning?<BarcodeCamera onClose={()=>setScanning(false)} onScan={v=>{onChange(v);setScanning(false)}}/>:null}
 </Stack>;
}
export function GTINLookup({access,items,onStock,canOpenStock=true}:{access:GTINAccess;items:CatalogItem[];onStock:(id:number)=>void;canOpenStock?:boolean}){
 const [value,setValue]=useState('');
 const [matches,setMatches]=useState<number[]>();
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const generation=useRef(0);
 useEffect(()=>()=>{generation.current++},[]);
 async function find(){
  const code=normalizeGTIN(value);
  if(!code){setMessage('أدخل باركود GTIN صحيحًا من 8 أو 12 أو 13 أو 14 رقمًا.');return;}
  const current=++generation.current;setBusy(true);setMessage('');setMatches(undefined);
  try{const ids=await access.client.findOwnerGTIN(access.session,access.storeId,code);if(current===generation.current)setMatches(ids);}
  catch{if(current===generation.current)setMessage('تعذّر البحث في المتجر. أعد المحاولة.');}
  finally{if(current===generation.current)setBusy(false);}
 }
 return <Card gap="sm">
  <ItemTitle>البحث بباركود المنتج</ItemTitle>
  <CodeInput value={value} onChange={v=>{setValue(v);setMatches(undefined);setMessage('')}} active={access.active} disabled={busy}/>
  <Button disabled={busy||!access.active} onPress={()=>void find()}>بحث في المتجر</Button>
  {message?<Banner tone="warning" role="status">{message}</Banner>:null}
  {matches?.length===0?<Banner tone="info" role="status">لا يوجد صنف مرتبط بهذا الباركود.</Banner>:null}
  {matches?.map(id=><Button key={id} variant="secondary" disabled={!canOpenStock} onPress={()=>onStock(id)}>عرض مخزون {items.find(i=>i.id===id)?.title??String(id)}</Button>)}
 </Card>;
}

export function GTINEditor({access,itemId,initialCode='',onClose}:{access:GTINAccess;itemId:number;initialCode?:string;onClose:()=>void}){
 const [original,setOriginal]=useState<string>();
 const [value,setValue]=useState('');
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const mounted=useRef(true);
 useEffect(()=>{mounted.current=true;return ()=>{mounted.current=false}},[]);
 const {client,session,storeId}=access;
 const load=useCallback(async()=>{
  setBusy(true);setMessage('');
  try{const code=await client.ownerGTIN(session,storeId,itemId);
   if(mounted.current){setOriginal(code);setValue(code||initialCode)}}
  catch{if(mounted.current)setMessage('تعذّرت قراءة الباركود الحالي.');}
  finally{if(mounted.current)setBusy(false)}
 },[client,session,storeId,itemId,initialCode]);
 useEffect(()=>{void load()},[load]);
 async function save(clear=false){
  const code=clear?'':normalizeGTIN(value);
  if(original===undefined||code===null){setMessage('أدخل باركود GTIN صحيحًا.');return;}
  setBusy(true);setMessage('');
  try{await access.client.setOwnerGTIN(access.session,access.storeId,itemId,original,code);
   if(mounted.current){setOriginal(code);setValue(code);setMessage('حُفظ الباركود.');}}
  catch(e){if(mounted.current){
   setOriginal(undefined);
   setMessage(e instanceof ServiceError&&e.status===409?'الباركود مستخدم أو تغيّر. أعد القراءة للتحقق.':'لم يتأكد الحفظ. أعد القراءة قبل المحاولة.');
  }}finally{if(mounted.current)setBusy(false)}
 }
 return <Card gap="sm">
  <Body color="muted">يرتبط الباركود بوحدة SKU في هذا المتجر.</Body>
  {original!==undefined?<>
   <CodeInput value={value} onChange={setValue} active={access.active} disabled={busy}/>
   <Button disabled={busy||!access.active} onPress={()=>void save()}>حفظ الباركود</Button>
   {original?<Button variant="ghost" disabled={busy||!access.active} onPress={()=>void save(true)}>إزالة الباركود</Button>:null}
  </>:<Button disabled={busy} onPress={()=>void load()}>إعادة قراءة الباركود</Button>}
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  <Button variant="ghost" disabled={busy} onPress={onClose}>إغلاق</Button>
 </Card>;
}
