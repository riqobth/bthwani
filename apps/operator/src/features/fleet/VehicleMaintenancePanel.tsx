import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, Button, Form, Input, Select, Space, Table, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import { ServiceError, type OperatorCaptainVehicle, type RecordVehicleMaintenanceInput,
 type Session, type VehicleMaintenanceRecord, type productClient } from "@bthwani/api-client";

type Category=RecordVehicleMaintenanceInput["category"];
const categories:Record<Category,string>={service:"صيانة دورية",repair:"إصلاح",tyres:"إطارات",other:"أخرى"};
type Marker={requestId:string;digest:string;captainPersonId:number;vehicleRevision:number;category:Category;completedOn:string};
function readMarker(key:string):Marker|null{
 const raw=sessionStorage.getItem(key);
 if(!raw)return null;
 const value=JSON.parse(raw) as Marker;
 if(!value||!(/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value.requestId))||!(/^[0-9a-f]{64}$/.test(value.digest))||
  !Number.isSafeInteger(value.captainPersonId)||value.captainPersonId<1||!Number.isSafeInteger(value.vehicleRevision)||value.vehicleRevision<1||
  !Object.hasOwn(categories,value.category)||!/^\d{4}-\d{2}-\d{2}$/.test(value.completedOn))throw new Error("Invalid maintenance marker");
 return value;
}
async function digest(input:Omit<RecordVehicleMaintenanceInput,"requestId">){
 const bytes=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(JSON.stringify([
  input.captainPersonId,input.vehicleRevision,input.category,input.completedOn,input.notes])));
 return Array.from(new Uint8Array(bytes),b=>b.toString(16).padStart(2,"0")).join("");
}
function today(){
 const parts=new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Aden",year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(new Date());
 const part=(type:string)=>parts.find(p=>p.type===type)?.value;
 return [part("year"),part("month"),part("day")].join("-");
}
type Props={client:ReturnType<typeof productClient>;session:Session;vehicles:OperatorCaptainVehicle[];
 onUnauthorized:()=>void;onForbidden:()=>void};
export function VehicleMaintenancePanel({client,session,vehicles,onUnauthorized,onForbidden}:Props){
 const [records,setRecords]=useState<VehicleMaintenanceRecord[]>([]);
 const [loading,setLoading]=useState(false),[saving,setSaving]=useState(false);
 const [error,setError]=useState(""),[notice,setNotice]=useState("");
 const [key,setKey]=useState(""),[pending,setPending]=useState<Marker|null>(null);
 const [captain,setCaptain]=useState<number>(),[category,setCategory]=useState<Category>("service");
 const [date,setDate]=useState(today),[notes,setNotes]=useState(""),[review,setReview]=useState(false);
 const lock=useRef(false);
 const load=useCallback(async(before?:number)=>{
  setLoading(true);setError("");
  try{
   const page=await client.operatorVehicleMaintenance(session,before);
   setRecords(prev=>before?[...prev,...page]:page);
  }catch(err){
   if(err instanceof ServiceError&&err.status===401){onUnauthorized();return}
   if(err instanceof ServiceError&&err.status===403){onForbidden();return}
   setError("تعذر تحميل سجل الصيانة.");
  }finally{setLoading(false)}
 },[client,session,onUnauthorized,onForbidden]);
 useEffect(()=>{void load()},[load]);
 useEffect(()=>{
  let active=true;
  setKey("");setPending(null);
  void (async()=>{
   try{
    await client.me(session);
    const scope=client.context(session);
    if(!active)return;
    if(!scope||!crypto.subtle||typeof crypto.randomUUID!=="function")throw new Error("Unavailable");
    const storageKey=`bthwani:vehicle-maintenance:v1:${scope}`;
    const marker=readMarker(storageKey);
    if(marker){setCaptain(marker.captainPersonId);setCategory(marker.category);setDate(marker.completedOn)}
    setPending(marker);setKey(storageKey);
   }catch(err){
    if(!active)return;
    if(err instanceof ServiceError&&err.status===401){onUnauthorized();return}
    if(err instanceof ServiceError&&err.status===403){onForbidden();return}
    setError("تعذر التحقق من الحساب أو استعادة محاولة الصيانة.");
   }
  })();
  return ()=>{active=false};
 },[client,session,onUnauthorized,onForbidden]);
 const vehicle=vehicles.find(v=>v.captainPersonId===captain);
 const valid=!!key&&!!captain&&(!!vehicle||!!pending)&&!!date&&date>="1900-01-01"&&date<=today()&&
  !!notes.trim()&&Array.from(notes.trim()).length<=500;
 async function save(){
  const revision=pending?.vehicleRevision??vehicle?.revision;
  if(!valid||lock.current||!captain||revision===undefined)return;
  lock.current=true;setSaving(true);setError("");setNotice("");setReview(false);
  let submitted=false;
  try{
   const input={captainPersonId:captain,vehicleRevision:revision,
    category,completedOn:date,notes:notes.trim()};
   const hash=await digest(input);
   const old=readMarker(key);
   if(old&&old.digest!==hash){setError("أعد إدخال بيانات المحاولة السابقة نفسها قبل تسجيل صيانة أخرى.");return}
   const marker=old??{requestId:crypto.randomUUID(),digest:hash,captainPersonId:captain,
    vehicleRevision:input.vehicleRevision,category,completedOn:date};
   if(!old)sessionStorage.setItem(key,JSON.stringify(marker));
   setPending(marker);submitted=true;
   await client.recordVehicleMaintenance(session,{...input,requestId:marker.requestId});
   sessionStorage.removeItem(key);setPending(null);setNotes("");setCaptain(undefined);
   setNotice("سُجلت الصيانة.");await load();
  }catch(err){
   if(err instanceof ServiceError&&err.status===401){onUnauthorized();return}
   if(err instanceof ServiceError&&err.status===403){onForbidden();return}
   if(submitted&&err instanceof ServiceError&&[400,409].includes(err.status)){
    sessionStorage.removeItem(key);setPending(null);
    setError("لم يُقبل الطلب. حدّث قائمة المركبات وراجع البيانات.");
   }else setError(submitted?"لم تتأكد النتيجة. أعد إدخال البيانات نفسها للتحقق.":"تعذر حفظ محاولة الصيانة. لم يُرسل الطلب.");
  }finally{lock.current=false;setSaving(false)}
 }
 const columns:ColumnsType<VehicleMaintenanceRecord>=[
  {title:"المركبة",key:"vehicle",render:(_,r)=><Space orientation="vertical" size={0}><Typography.Text strong>{r.plateNumber}</Typography.Text><Typography.Text type="secondary">{r.makeModel} · #{r.captainPersonId}</Typography.Text></Space>},
  {title:"الصيانة",key:"category",render:(_,r)=>categories[r.category]},
  {title:"تاريخ الإنجاز",dataIndex:"completedOn"},
  {title:"التفاصيل",dataIndex:"notes"},
 ];
 return <Space orientation="vertical" size="middle" style={{width:"100%"}}>
  <Typography.Text type="secondary">سجّل الصيانة المنجزة. لا يغيّر التسجيل اعتماد المركبة أو أهلية الإسناد.</Typography.Text>
  {error?<Alert type="warning" showIcon title={error}/>:null}
  {notice?<Alert type="success" showIcon title={notice}/>:null}
  {pending?<Alert type="warning" showIcon title="توجد محاولة غير مؤكدة. أدخل وصفها الأصلي للتحقق منها."/>:null}
  <Form layout="vertical" disabled={saving||!key}>
   <Form.Item label="المركبة" htmlFor="maintenance-vehicle"><Select id="maintenance-vehicle" value={captain} disabled={!!pending}
    onChange={v=>{setCaptain(v);setReview(false)}} options={vehicles.map(v=>({value:v.captainPersonId,label:`${v.plateNumber} · ${v.makeModel} · #${v.captainPersonId}`}))}/></Form.Item>
   <Form.Item label="نوع الصيانة" htmlFor="maintenance-category"><Select id="maintenance-category" value={category} disabled={!!pending}
    onChange={v=>{setCategory(v);setReview(false)}} options={Object.entries(categories).map(([value,label])=>({value,label}))}/></Form.Item>
   <Form.Item label="تاريخ الإنجاز" htmlFor="maintenance-date"><Input id="maintenance-date" type="date" value={date} min="1900-01-01" max={today()} disabled={!!pending}
    onChange={e=>{setDate(e.target.value);setReview(false)}}/></Form.Item>
   <Form.Item label="وصف العمل" htmlFor="maintenance-notes"><Input.TextArea id="maintenance-notes" value={notes} maxLength={500} onChange={e=>{setNotes(e.target.value);setReview(false)}}/></Form.Item>
   {review?<Space wrap>
    <Typography.Text>{vehicle?.plateNumber??`#${captain}`} · {categories[category]} · {date} · {notes}</Typography.Text>
    <Button type="primary" loading={saving} disabled={!valid} onClick={()=>void save()}>تأكيد تسجيل الصيانة</Button>
    <Button onClick={()=>setReview(false)}>رجوع</Button>
   </Space>:<Button type="primary" disabled={!valid} onClick={()=>setReview(true)}>مراجعة الصيانة</Button>}
  </Form>
  <Button loading={loading} onClick={()=>void load()}>تحديث سجل الصيانة</Button>
  <Table rowKey="id" columns={columns} dataSource={records} loading={loading} scroll={{x:650}} pagination={{pageSize:10,hideOnSinglePage:true}}/>
  {records.length>0&&records.length%100===0?<Button disabled={loading} onClick={()=>void load(records.at(-1)?.id)}>سجلات أقدم</Button>:null}
 </Space>;
}
