import {useCallback,useEffect,useRef,useState} from "react";
import {Alert,Button,Form,Input,Select,Space,Table,Typography} from "antd";
import type {ColumnsType} from "antd/es/table";
import {normalizeDecimalDigits,parseIntegerInput,ServiceError, type RegisteredVehicle,
 type RecordVehicleFuelInput,type Session,type VehicleFuelReport,type productClient} from "@bthwani/api-client";
import {useOperatorScopedAccess as useFleetScopedAccess} from "../session/useOperatorScopedAccess";

type Fuel=RecordVehicleFuelInput["fuelType"];
const fuels:Record<Fuel,string>={petrol:"بنزين",diesel:"ديزل",other:"أخرى"};
type Marker=Omit<RecordVehicleFuelInput,"reference">&{digest:string};
function readMarker(key:string):Marker|null{
 const raw=sessionStorage.getItem(key);
 if(!raw)return null;
 const m=JSON.parse(raw) as Marker;
 if(!m||!/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(m.requestId)||
  !/^[0-9a-f]{64}$/.test(m.digest)||!Number.isSafeInteger(m.captainPersonId)||m.captainPersonId<1||
  !Number.isSafeInteger(m.vehicleId)||m.vehicleId<1||
  !Number.isSafeInteger(m.vehicleRevision)||m.vehicleRevision<1||!Object.hasOwn(fuels,m.fuelType)||
  !Number.isSafeInteger(m.volumeMl)||m.volumeMl<1||m.volumeMl>1000000000||
  !Number.isSafeInteger(m.odometerKm)||m.odometerKm<0||m.odometerKm>10000000||
  !/^\d{4}-\d{2}-\d{2}$/.test(m.fueledOn))throw new Error("Invalid fuel marker");
 return m;
}
async function digest(input:Omit<RecordVehicleFuelInput,"requestId">){
 const bytes=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(JSON.stringify([
  input.captainPersonId,input.vehicleId,input.vehicleRevision,input.fuelType,input.volumeMl,input.odometerKm,input.fueledOn,input.reference])));
 return Array.from(new Uint8Array(bytes),b=>b.toString(16).padStart(2,"0")).join("");
}
function millilitres(text:string):number|null{
 const normalized=normalizeDecimalDigits(text).trim().replace("٫",".");
 if(!/^\d{1,7}(?:\.\d{1,3})?$/.test(normalized))return null;
 const [whole,fraction=""]=normalized.split(".");
 const value=Number(whole)*1000+Number(fraction.padEnd(3,"0"));
 return value>=1&&value<=1000000000?value:null;
}
function litresText(ml:number){
 return `${Math.floor(ml/1000)}.${String(ml%1000).padStart(3,"0")}`;
}
function today(){
 const parts=new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Aden",year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(new Date());
 return ["year","month","day"].map(type=>parts.find(p=>p.type===type)?.value).join("-");
}
type Props={client:ReturnType<typeof productClient>;session:Session;vehicles:RegisteredVehicle[];onUnauthorized:()=>void;onForbidden:()=>void};
export function VehicleFuelPanel({client,session,vehicles,onUnauthorized,onForbidden}:Props){
 const {handle:handleScopedError}=useFleetScopedAccess(client,session,onUnauthorized,onForbidden);
 const [rows,setRows]=useState<VehicleFuelReport[]>([]),[loading,setLoading]=useState(false),[saving,setSaving]=useState(false);
 const [error,setError]=useState(""),[notice,setNotice]=useState(""),[key,setKey]=useState("");
 const [pending,setPending]=useState<Marker|null>(null),[vehicleId,setVehicleId]=useState<number>(),[fuel,setFuel]=useState<Fuel>();
 const [volume,setVolume]=useState(""),[odometer,setOdometer]=useState(""),[date,setDate]=useState(today),[reference,setReference]=useState("");
 const [review,setReview]=useState(false);
 const lock=useRef(false);
 const load=useCallback(async(before?:number)=>{
  setLoading(true);setError("");
  try{const page=await client.operatorVehicleFuelReports(session,before);setRows(prev=>before?[...prev,...page]:page)}
  catch(err){
   if(err instanceof ServiceError&&(err.status===401||err.status===403)){
    setRows([]);handleScopedError(err);
    if(err.status===403)setError("لا تتوفر صلاحية عرض تقارير الوقود لهذا الحساب.");
    return;
   }
   setError("تعذر تحميل تقارير الوقود.");
  }finally{setLoading(false)}
 },[client,session,handleScopedError]);
 useEffect(()=>{void load()},[load]);
 useEffect(()=>{
  let active=true;setKey("");setPending(null);
  void (async()=>{
   try{
    await client.me(session);
    const scope=client.context(session);
    if(!active)return;
    if(!scope||!crypto.subtle||typeof crypto.randomUUID!=="function")throw new Error("Unavailable");
    const storageKey=`bthwani:vehicle-fuel:v2:${scope}`;
    const marker=readMarker(storageKey);
    if(marker){setVehicleId(marker.vehicleId);setFuel(marker.fuelType);setVolume(litresText(marker.volumeMl));
     setOdometer(String(marker.odometerKm));setDate(marker.fueledOn)}
    setPending(marker);setKey(storageKey);
   }catch(err){
    if(!active)return;
    if(err instanceof ServiceError&&err.status===401){onUnauthorized();return}
    if(err instanceof ServiceError&&err.status===403){onForbidden();return}
    setError("تعذر التحقق من الحساب أو استعادة محاولة الوقود.");
   }
  })();
  return ()=>{active=false};
 },[client,session,onUnauthorized,onForbidden]);
 const vehicle=vehicles.find(v=>v.id===vehicleId);
 const ml=millilitres(volume),km=parseIntegerInput(odometer,0,10000000);
 const selectedCaptain=pending?.captainPersonId??vehicle?.captainPersonId;
 const valid=!!key&&!!vehicleId&&!!selectedCaptain&&!!fuel&&!!(pending||vehicle)&&ml!==null&&km!==null&&date>="1900-01-01"&&date<=today()&&
  !!reference.trim()&&Array.from(reference.trim()).length<=120;
 async function save(){
  const revision=pending?.vehicleRevision??vehicle?.revision;
  if(!valid||lock.current||!vehicleId||!selectedCaptain||!fuel||ml===null||km===null||revision===undefined)return;
  lock.current=true;setSaving(true);setReview(false);setError("");setNotice("");
  let submitted=false;
  try{
   const input={captainPersonId:selectedCaptain,vehicleId,vehicleRevision:revision,fuelType:fuel,volumeMl:ml,odometerKm:km,fueledOn:date,reference:reference.trim()};
   const hash=await digest(input),old=readMarker(key);
   if(old&&old.digest!==hash){setError("أعد إدخال بيانات محاولة الوقود السابقة نفسها.");return}
   const {reference:unused,...metadata}=input;
   void unused;
   const marker=old??{...metadata,requestId:crypto.randomUUID(),digest:hash};
   if(!old)sessionStorage.setItem(key,JSON.stringify(marker));
   setPending(marker);submitted=true;
   await client.recordVehicleFuel(session,{...input,requestId:marker.requestId});
   sessionStorage.removeItem(key);setPending(null);setReference("");setVolume("");setOdometer("");setVehicleId(undefined);setFuel(undefined);
   setNotice("سُجل تقرير الوقود.");await load();
  }catch(err){
   if(err instanceof ServiceError&&(err.status===401||err.status===403)){
    handleScopedError(err);
    if(err.status===403)setError("لا تتوفر صلاحية تسجيل تقارير الوقود لهذا الحساب.");
    return;
   }
   if(submitted&&err instanceof ServiceError&&[400,409].includes(err.status)){
    sessionStorage.removeItem(key);setPending(null);setError("لم يُقبل التقرير. حدّث المركبات وراجع البيانات.");
   }else setError(submitted?"لم تتأكد النتيجة. أعد إدخال المرجع نفسه للتحقق.":"تعذر حفظ المحاولة. لم يُرسل التقرير.");
  }finally{lock.current=false;setSaving(false)}
 }
 const columns:ColumnsType<VehicleFuelReport>=[
  {title:"المركبة",key:"vehicle",render:(_,r)=><Space orientation="vertical" size={0}><Typography.Text strong>{r.plateNumber}</Typography.Text><Typography.Text type="secondary">{r.makeModel}</Typography.Text></Space>},
  {title:"الوقود",key:"fuel",render:(_,r)=>fuels[r.fuelType]},
  {title:"اللترات",key:"volume",render:(_,r)=>litresText(r.volumeMl)},
  {title:"العداد كم",dataIndex:"odometerKm"},{title:"التاريخ",dataIndex:"fueledOn"},{title:"المرجع",dataIndex:"reference"}
 ];
 const change=(fn:()=>void)=>{fn();setReview(false)};
 return <Space orientation="vertical" size="middle" style={{width:"100%"}}>
  <Typography.Text type="secondary">سجّل كمية الوقود والعداد من مستند التعبئة. لا ينشئ التقرير قيدًا ماليًا.</Typography.Text>
  {error?<Alert type="warning" showIcon title={error}/>:null}
  {notice?<Alert type="success" showIcon title={notice}/>:null}
  {pending?<Alert type="warning" showIcon title="توجد محاولة غير مؤكدة. أدخل مرجع التعبئة الأصلي للتحقق منها."/>:null}
  <Form layout="vertical" disabled={saving||!key}>
   <Form.Item label="المركبة" htmlFor="fuel-vehicle"><Select id="fuel-vehicle" value={vehicleId} disabled={!!pending}
    onChange={v=>change(()=>setVehicleId(v))} options={vehicles.map(v=>({value:v.id,label:`${v.plateNumber} · ${v.makeModel} · #${v.id} (كابتن #${v.captainPersonId})`}))}/></Form.Item>
   <Form.Item label="نوع الوقود" htmlFor="fuel-type"><Select id="fuel-type" value={fuel} disabled={!!pending}
    onChange={v=>change(()=>setFuel(v))} options={Object.entries(fuels).map(([value,label])=>({value,label}))}/></Form.Item>
   <Form.Item label="الكمية باللتر" htmlFor="fuel-volume"><Input id="fuel-volume" inputMode="decimal" value={volume} disabled={!!pending}
    onChange={e=>change(()=>setVolume(e.target.value))}/></Form.Item>
   <Form.Item label="قراءة العداد بالكيلومتر" htmlFor="fuel-odometer"><Input id="fuel-odometer" inputMode="numeric" value={odometer} disabled={!!pending}
    onChange={e=>change(()=>setOdometer(e.target.value))}/></Form.Item>
   <Form.Item label="تاريخ التعبئة" htmlFor="fuel-date"><Input id="fuel-date" type="date" min="1900-01-01" max={today()} value={date} disabled={!!pending}
    onChange={e=>change(()=>setDate(e.target.value))}/></Form.Item>
   <Form.Item label="مرجع التعبئة" htmlFor="fuel-reference"><Input id="fuel-reference" value={reference} maxLength={120}
    onChange={e=>change(()=>setReference(e.target.value))}/></Form.Item>
   {review?<Space wrap><Typography.Text>{vehicle?.plateNumber??`#${vehicleId}`} · {fuel?fuels[fuel]:""} · {volume} لتر · {odometer} كم · {date} · {reference}</Typography.Text>
    <Button type="primary" loading={saving} disabled={!valid} onClick={()=>void save()}>تأكيد تقرير الوقود</Button>
    <Button onClick={()=>setReview(false)}>رجوع</Button></Space>:
    <Button type="primary" disabled={!valid} onClick={()=>setReview(true)}>مراجعة تقرير الوقود</Button>}
  </Form>
  <Button loading={loading} onClick={()=>void load()}>تحديث تقارير الوقود</Button>
  <Table rowKey="id" columns={columns} dataSource={rows} loading={loading} scroll={{x:700}} pagination={{pageSize:10,hideOnSinglePage:true}}/>
  {rows.length>0&&rows.length%100===0?<Button disabled={loading} onClick={()=>void load(rows.at(-1)?.id)}>تقارير أقدم</Button>:null}
 </Space>;
}
