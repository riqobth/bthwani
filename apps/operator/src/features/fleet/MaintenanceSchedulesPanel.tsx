import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Form,Input,InputNumber,Select,Space,Tag,Typography} from 'antd';
import {ServiceError,validMaintenanceScheduleInput,type MaintenanceSchedule,type MaintenanceScheduleInput,
 type OperatorCaptainVehicle,type VehicleMaintenanceRecord,type Session,type productClient} from '@bthwani/api-client';

type Category=VehicleMaintenanceRecord['category'];
const categories:Record<Category,string>={service:'صيانة دورية',repair:'إصلاح',tyres:'إطارات',other:'أخرى'};
function today(){
 const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Aden',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());
 return ['year','month','day'].map(t=>parts.find(p=>p.type===t)?.value).join('-');
}
function marker(key:string):MaintenanceScheduleInput|null{
 const raw=sessionStorage.getItem(key);if(!raw)return null;
 const value:unknown=JSON.parse(raw);if(!validMaintenanceScheduleInput(value))throw new Error('Invalid schedule attempt');
 return value;
}
type Props={client:ReturnType<typeof productClient>;session:Session;vehicles:OperatorCaptainVehicle[];
 onUnauthorized:()=>void;onForbidden:()=>void};
export function MaintenanceSchedulesPanel({client,session,vehicles,onUnauthorized,onForbidden}:Props){
 const [rows,setRows]=useState<MaintenanceSchedule[]>([]),[records,setRecords]=useState<VehicleMaintenanceRecord[]>([]);
 const [key,setKey]=useState(''),[pending,setPending]=useState<MaintenanceScheduleInput|null>(null);
 const [review,setReview]=useState<MaintenanceScheduleInput|null>(null),[saving,setSaving]=useState(false);
 const [error,setError]=useState(''),[notice,setNotice]=useState(''),[loading,setLoading]=useState(false);
 const [captain,setCaptain]=useState<number>(),[category,setCategory]=useState<Category>('service');
 const [days,setDays]=useState<number|null>(30),[due,setDue]=useState(today);
 const [completing,setCompleting]=useState<number>(),[maintenance,setMaintenance]=useState<number>();
 const lock=useRef(false);
 const handleError=useCallback((e:unknown)=>{
  if(e instanceof ServiceError&&e.status===401){onUnauthorized();return}
  if(e instanceof ServiceError&&e.status===403){onForbidden();return}
  setError('تعذر تحميل بيانات الجدولة.');
 },[onUnauthorized,onForbidden]);
 const load=useCallback(async(before?:number)=>{
  setLoading(true);
  try{
   const page=await client.operatorMaintenanceSchedules(session,before);
   setRows(p=>before?[...p,...page]:page);
  }catch(e){handleError(e)}finally{setLoading(false)}
 },[client,session,handleError]);
 const loadRecords=useCallback(async(before?:number)=>{
  try{
   const page=await client.operatorVehicleMaintenance(session,before);
   setRecords(p=>before?[...p,...page]:page);
  }catch(e){handleError(e)}
 },[client,session,handleError]);
 useEffect(()=>{void load();void loadRecords()},[load,loadRecords]);
 useEffect(()=>{
  let live=true;
  setKey('');setPending(null);
  void(async()=>{
   try{
    await client.me(session);const scope=client.context(session);
    if(!live)return;
    if(!scope||typeof crypto.randomUUID!=='function')throw new Error('Unavailable');
    const k='bthwani:maintenance-schedule:v1:'+scope;
    setPending(marker(k));setKey(k);
   }catch(e){if(live)handleError(e)}
  })();
  return ()=>{live=false};
 },[client,session,handleError]);
 const vehicle=vehicles.find(v=>v.captainPersonId===captain);
 const blocked=saving||!!pending||!key;
 function prepare(input:Omit<MaintenanceScheduleInput,'requestId'>){
  if(blocked)return;
  const command={...input,requestId:crypto.randomUUID()};
  if(validMaintenanceScheduleInput(command))setReview(command);
 }
 async function send(command:MaintenanceScheduleInput){
  if(!key||lock.current)return;
  lock.current=true;setSaving(true);setError('');setNotice('');setReview(null);
  let submitted=false;
  try{
   const previous=marker(key);
   if(previous&&JSON.stringify(previous)!==JSON.stringify(command))throw new Error('Pending command');
   if(!previous)sessionStorage.setItem(key,JSON.stringify(command));
   setPending(command);submitted=true;
   await client.commandMaintenanceSchedule(session,command);
   sessionStorage.removeItem(key);setPending(null);setCompleting(undefined);setMaintenance(undefined);
   setNotice('حُفظت جدولة الصيانة.');await load();
  }catch(e){
   if(e instanceof ServiceError&&e.status===401){onUnauthorized();return}
   if(e instanceof ServiceError&&e.status===403){onForbidden();return}
   if(submitted&&e instanceof ServiceError&&[400,409].includes(e.status)){
    sessionStorage.removeItem(key);setPending(null);setError('لم يُقبل الطلب. حدّث الجدول وراجع البيانات.');await load();
   }else setError(submitted?'تعذر تأكيد النتيجة. أعد التحقق من الطلب نفسه.':'تعذر حفظ محاولة الجدولة.');
  }finally{lock.current=false;setSaving(false)}
 }
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Typography.Text type="secondary">تُحسب الصيانة التالية من تاريخ الإنجاز الفعلي. لا تؤثر الجدولة في أهلية إسناد المركبة.</Typography.Text>
  {error?<Alert type="warning" showIcon title={error}/>:null}
  {notice?<Alert type="success" showIcon title={notice}/>:null}
  {pending?<Button loading={saving} onClick={()=>void send(pending)}>إعادة التحقق من الجدولة المعلقة</Button>:null}
  <Form layout="vertical" disabled={blocked}>
   <Form.Item label="مركبة الجدولة" htmlFor="schedule-vehicle"><Select id="schedule-vehicle" value={captain}
    onChange={v=>{setCaptain(v);setReview(null)}} options={vehicles.map(v=>({value:v.captainPersonId,label:`${v.plateNumber} · ${v.makeModel} · #${v.captainPersonId}`}))}/></Form.Item>
   <Form.Item label="نوع الجدولة" htmlFor="schedule-category"><Select id="schedule-category" value={category}
    onChange={v=>{setCategory(v);setReview(null)}} options={Object.entries(categories).map(([value,label])=>({value,label}))}/></Form.Item>
   <Form.Item label="الفاصل بالأيام" htmlFor="schedule-days"><InputNumber id="schedule-days" min={1} max={3650} precision={0} value={days}
    onChange={v=>{setDays(v);setReview(null)}}/></Form.Item>
   <Form.Item label="تاريخ الاستحقاق" htmlFor="schedule-due"><Input id="schedule-due" type="date" min="1900-01-01" max="2090-12-31" value={due}
    onChange={e=>{setDue(e.target.value);setReview(null)}}/></Form.Item>
   <Button disabled={blocked||!vehicle||days===null||!due} onClick={()=>{if(vehicle&&days!==null)prepare({
    action:'create',captainPersonId:vehicle.captainPersonId,vehicleRevision:vehicle.revision,category,intervalDays:days,nextDue:due})}}>مراجعة الجدولة</Button>
  </Form>
  {review?<Space wrap>
   <Typography.Text>{review.action==='create'?`${vehicle?.plateNumber} · ${categories[category]} · ${days} يومًا · ${due}`:
    `#${review.scheduleId} · ${review.action==='complete'?'إنجاز':review.action==='pause'?'إيقاف':'استئناف'}`}</Typography.Text>
   <Button type="primary" disabled={blocked} onClick={()=>void send(review)}>تأكيد الجدولة</Button>
   <Button onClick={()=>setReview(null)}>رجوع</Button>
  </Space>:null}
  <Button loading={loading} onClick={()=>void load()}>تحديث الجدول</Button>
  {rows.map(s=><Space key={s.id} orientation="vertical" style={{width:'100%'}}>
   <Space wrap><Typography.Text strong>{s.plateNumber} · {categories[s.category]}</Typography.Text>
    <Tag color={!s.active?'default':s.nextDue<=today()?'warning':'success'}>{!s.active?'متوقف':s.nextDue<=today()?'مستحق':'قادم'}</Tag>
    <Typography.Text>{s.nextDue} · كل {s.intervalDays} يومًا</Typography.Text></Space>
   <Space wrap>
    <Button disabled={blocked} onClick={()=>prepare({action:s.active?'pause':'resume',scheduleId:s.id,revision:s.revision})}>{s.active?'إيقاف الجدولة':'استئناف الجدولة'}</Button>
    {s.active?<Button disabled={blocked} onClick={()=>{setCompleting(s.id);setMaintenance(undefined);setReview(null)}}>ربط صيانة منجزة</Button>:null}
   </Space>
   {completing===s.id?<Space wrap>
    <Select aria-label="سجل الصيانة المنجزة" placeholder="اختر سجل الصيانة" value={maintenance} onChange={setMaintenance}
     options={records.filter(m=>m.captainPersonId===s.captainPersonId&&m.vehicleRevision===s.vehicleRevision&&m.category===s.category&&m.id!==s.lastMaintenanceId)
      .map(m=>({value:m.id,label:`#${m.id} · ${m.completedOn} · ${m.notes}`}))}/>
    <Button disabled={blocked||!maintenance} onClick={()=>{if(maintenance)prepare({action:'complete',scheduleId:s.id,revision:s.revision,maintenanceId:maintenance})}}>مراجعة الإنجاز</Button>
    <Button onClick={()=>void loadRecords(records.at(-1)?.id)} disabled={records.length===0||records.length%100!==0}>سجلات أقدم</Button>
   </Space>:null}
  </Space>)}
  {rows.length>0&&rows.length%100===0?<Button disabled={loading} onClick={()=>void load(rows.at(-1)?.id)}>جدولات أقدم</Button>:null}
 </Space>;
}
