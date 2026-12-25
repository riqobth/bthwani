import {useEffect,useId,useRef,useState,type ReactNode} from 'react';
import {parseIntegerInput,ServiceError} from '@bthwani/api-client';
import {Alert,Button,Form,Input,Space} from 'antd';

type Props<T>={title:string;load:(orderId:number)=>Promise<T>;render:(result:T)=>ReactNode;onUnauthorized:()=>void};
export function CaptainOrderLookup<T>({title,load,render,onUnauthorized}:Props<T>){
 const inputId=useId();
 const [query,setQuery]=useState(''),[result,setResult]=useState<T>();
 const [status,setStatus]=useState<'idle'|'loading'|'missing'|'denied'|'error'>('idle');
 const generation=useRef(0);
 useEffect(()=>()=>{generation.current++;},[]);
 const id=parseIntegerInput(query,1,Number.MAX_SAFE_INTEGER);
 function change(value:string){generation.current++;setQuery(value);setResult(undefined);setStatus('idle');}
 async function search(){
  if(id===null)return;
  const current=++generation.current;setResult(undefined);setStatus('loading');
  try{
   const row=await load(id);
   if(generation.current!==current)return;
   setResult(row);setStatus('idle');
  }catch(err){
   if(generation.current!==current)return;
   if(err instanceof ServiceError&&err.status===401){onUnauthorized();return;}
   setStatus(err instanceof ServiceError&&err.status===404?'missing':
    err instanceof ServiceError&&err.status===403?'denied':'error');
  }
 }
 return <Space orientation="vertical" size="small" style={{width:'100%'}}>
  <Form layout="vertical" onFinish={()=>void search()}>
   <Form.Item label={title} htmlFor={inputId} validateStatus={query&&id===null?"error":undefined} help={query&&id===null?"أدخل رقم طلب صحيحًا ضمن النطاق المدعوم.":undefined}>
    <Input id={inputId} aria-label={title} inputMode="numeric" maxLength={16} value={query} onChange={e=>change(e.target.value)}/>
   </Form.Item>
   <Button htmlType="submit" disabled={id===null||status==='loading'} aria-busy={status==='loading'}>{status==='loading'?'جارٍ البحث…':'بحث'}</Button>
  </Form>
  {status==='missing'?<Alert type="info" title="لم يُعثر على سجل لهذا الطلب."/>:null}
  {status==='denied'?<Alert type="warning" title="ليس لهذا الحساب إذن قراءة هذا السجل."/>:null}
  {status==='error'?<Alert type="warning" title="تعذّر البحث عن السجل. أعد المحاولة."/>:null}
  {result!==undefined?render(result):null}
 </Space>;
}
