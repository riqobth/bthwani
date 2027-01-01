import { useCallback, useEffect, useRef, useState } from 'react';
import { Alert, Button, Card, Checkbox, Form, Input, Modal, Space, Typography } from 'antd';
import { ServiceError, type ParcelPolicy, type PublishParcelPolicyInput, type Session, type productClient } from '@bthwani/api-client';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';
import {ParcelPolicySummary, itemLabels, sizeLabels, reasonLabels} from './ParcelPolicySummary';
import {
  matchesPublishedPolicy, parcelItems, parcelReturnReasons, parcelSizes, policyDraft,
  policyInput, validPolicyCheckpoint, type ParcelPolicyDraft,
} from './parcel-policy-state';

type Client = ReturnType<typeof productClient>;
type Props = {
  client: Client;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};
function selected<T extends string>(values: readonly (string|number)[], allowed: readonly T[]): T[] {
  return values.filter((v):v is T => typeof v==='string' && allowed.includes(v as T));
}
function pendingPolicies(prefix: string): PublishParcelPolicyInput[] {
  const values: PublishParcelPolicyInput[]=[];
  for(let i=0;i<localStorage.length;i++){
    const key=localStorage.key(i);
    if(!key?.startsWith(prefix))continue;
    const value:unknown=JSON.parse(localStorage.getItem(key)??'null');
    if(!validPolicyCheckpoint(value)||key!==prefix+value.requestId)throw new Error('Invalid saved policy');
    values.push(value);
  }
  return values.sort((a,b)=>a.requestId.localeCompare(b.requestId));
}

export function ParcelPolicyPanel(props: Props) {
  const {client,session,onUnauthorized,onForbidden}=props;
  const [verified,setVerified]=useState<{client:Client;session:Session;scope:string;attempt:number}>();
  const [failed,setFailed]=useState(false);
  const [attempt,setAttempt]=useState(0);
  useEffect(()=>{
    let live=true;
    setFailed(false);
    void client.me(session).then(()=>{
      const scope=client.context(session);
      if(!scope||!/^[a-f0-9]{64}$/.test(scope))throw new Error('Account scope unavailable');
      if(live)setVerified({client,session,scope,attempt});
    }).catch((e:unknown)=>{
      if(!live)return;
      if(e instanceof ServiceError&&e.status===401)onUnauthorized();
      else if(e instanceof ServiceError&&e.status===403)onForbidden();
      else setFailed(true);
    });
    return ()=>{live=false;};
  },[client,session,onUnauthorized,onForbidden,attempt]);
  if(!verified||verified.client!==client||verified.session!==session||verified.attempt!==attempt)
    return failed?<Alert type="warning" title="تعذّر التحقق من الحساب"
      action={<Button onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button>}/>:<Alert type="info" title="جارٍ التحقق من الحساب…"/>;
  return <Workspace key={verified.scope} {...props} scope={verified.scope}/>;
}

function Workspace({client,session,onUnauthorized,onForbidden,scope}:Props&{scope:string}){
  const prefix='bthwani.parcel-policy.v1.'+scope+'.request.';
  const [policy,setPolicy]=useState<ParcelPolicy|null>(null);
  const [ready,setReady]=useState(false);
  const [pending,setPending]=useState<PublishParcelPolicyInput[]>([]);
  const [draft,setDraft]=useState<ParcelPolicyDraft|null>(null);
  const [review,setReview]=useState<PublishParcelPolicyInput|null>(null);
  const [busy,setBusy]=useState(false);
  const [message,setMessage]=useState('');
  const [error,setError]=useState('');
  const live=useRef(true), running=useRef(false), generation=useRef(0);
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const handleAuth=useCallback((e:unknown)=>{
    if(e instanceof ServiceError&&[401,403].includes(e.status)){
      setPolicy(null);setPending([]);setDraft(null);setReview(null);setReady(false);
      handleScopedError(e);
      if(e.status===403)setError('لا تتوفر صلاحية إدارة سياسة وصل لي لهذا الحساب.');
      return true;
    }
    return false;
  },[handleScopedError]);
  const load=useCallback(async()=>{
    const attempt=++generation.current;
    setReady(false);setError('');
    try{
      const saved=pendingPolicies(prefix);
      const current=await client.operatorParcelPolicy(session);
      if(!live.current||attempt!==generation.current)return;
      setPending(saved);setPolicy(current);setReady(true);
    }catch(e:unknown){
      if(!live.current||attempt!==generation.current||handleAuth(e))return;
      setError('تعذّر تحميل سياسة وصل لي أو طلبات الاعتماد المحفوظة. أعد المحاولة.');
    }
  },[client,session,prefix,handleAuth]);
  useEffect(()=>{
    live.current=true;void load();
    const storage=(e:StorageEvent)=>{if(e.key===null||e.key.startsWith(prefix))void load();};
    window.addEventListener('storage',storage);
    return ()=>{live.current=false;++generation.current;window.removeEventListener('storage',storage);};
  },[load,prefix]);
  function update<K extends keyof ParcelPolicyDraft>(key:K,value:ParcelPolicyDraft[K]){
    setDraft(old=>old?{...old,[key]:value}:old);
  }
  function prepare(){
    if(!draft||!ready||pending.length||draft.version!==(policy?.version??0))return;
    try{
      const input=policyInput(draft,crypto.randomUUID());
      if(!input)throw new Error('Invalid policy');
      setError('');setReview(input);
    }catch{setError('راجع الأنواع والأحجام والوزن قبل الاعتماد.');}
  }
  async function publish(input:PublishParcelPolicyInput){
    if(running.current)return;
    running.current=true;setBusy(true);setError('');setMessage('');
    const key=prefix+input.requestId;
    try{
      // Persist the exact command before sending so a lost response can be retried.
      localStorage.setItem(key,JSON.stringify(input));
      setPending(pendingPolicies(prefix));
      const result=await client.publishOperatorParcelPolicy(session,input);
      if(!matchesPublishedPolicy(result,input))throw new Error('Unexpected policy receipt');
      localStorage.removeItem(key);
      if(!live.current)return;
      setDraft(null);setReview(null);setMessage('تم اعتماد إصدار سياسة وصل لي رقم '+result.version+'.');
      await load();
    }catch(e:unknown){
      if(!live.current)return;
      if(handleAuth(e))return;
      if(e instanceof ServiceError&&[400,409].includes(e.status)){
        try{localStorage.removeItem(key);}catch{setError('تعذّر تنظيف طلب الاعتماد المحفوظ.');return;}
        setReview(null);setDraft(null);
        setMessage('لم يُعتمد الطلب. راجع الإصدار الحالي قبل المحاولة.');
        await load();
      }else{
        setReview(null);setError('لم تتأكد نتيجة الاعتماد. أعد إرسال الطلب المحفوظ نفسه للتحقق.');
        try{setPending(pendingPolicies(prefix));}catch{setReady(false);}
      }
    }finally{running.current=false;if(live.current)setBusy(false);}
  }
  const stale=!!draft&&draft.version!==(policy?.version??0);
  const input=draft?policyInput(draft,''):null;
  return <Card title="شروط خدمة وصل لي" extra={<Button disabled={busy} onClick={()=>void load()}>تحديث</Button>}>
    <Space orientation="vertical" size="middle" style={{width:'100%'}}>
      <Typography.Paragraph>تسري السياسة المعتمدة على الطلبات الجديدة فقط. يحتفظ كل طلب بإصداره عند الاعتماد.</Typography.Paragraph>
      {error?<Alert type="warning" showIcon title={error}/>:null}
      {message?<Alert type="info" showIcon title={message}/>:null}
      {pending.map(item=><Alert key={item.requestId} type="warning" showIcon title="طلب اعتماد لم تُحسم نتيجته"
        description={<ParcelPolicySummary policy={item}/>}
        action={<Button disabled={busy} onClick={()=>setReview(item)}>استعادة الطلب</Button>}/>)}
      {!ready&&!error?<Typography.Text type="secondary">جارٍ تحميل السياسة…</Typography.Text>:null}
      {ready&&policy?<Card size="small" title={'الإصدار الحالي '+policy.version}><ParcelPolicySummary policy={policy}/></Card>:null}
      {ready&&!policy?<Alert type="info" title="لا توجد سياسة منشورة. تبقى قواعد الطلب الحالية سارية."/>:null}
      {!draft?<Button type="primary" disabled={!ready||busy||pending.length>0}
        onClick={()=>{setDraft(policyDraft(policy));setMessage('');setError('');}}>إنشاء إصدار سياسة</Button>:null}
      {draft?<Form layout="vertical" onFinish={prepare}>
        {stale?<Alert type="warning" title="تغيّر إصدار السياسة. ألغِ المسودة وراجع الإصدار الحالي."/>:null}
        <Form.Item label="أنواع الأغراض المسموحة" required>
          <Checkbox.Group options={parcelItems.map(value=>({value,label:itemLabels[value]}))} value={draft.items}
            disabled={busy} onChange={v=>update('items',selected(v,parcelItems))}/>
        </Form.Item>
        <Form.Item label="أحجام الأغراض المسموحة" required>
          <Checkbox.Group options={parcelSizes.map(value=>({value,label:sizeLabels[value]}))} value={draft.sizes}
            disabled={busy} onChange={v=>update('sizes',selected(v,parcelSizes))}/>
        </Form.Item>
        <Form.Item label="الوزن الأقصى بالكيلوجرام" htmlFor="parcel-policy-weight" required>
          <Input id="parcel-policy-weight" inputMode="decimal" value={draft.weight} disabled={busy}
            onChange={e=>update('weight',e.target.value)}/>
        </Form.Item>
        <Form.Item label="الشحنات القابلة للكسر">
          <Checkbox checked={draft.allowFragile} disabled={busy}
            onChange={e=>update('allowFragile',e.target.checked)}>
            السماح بطلب شحن غرض قابل للكسر
          </Checkbox>
          <Typography.Text type="secondary" style={{display:'block',marginTop:8}}>
            يؤثر هذا الخيار على الطلبات الجديدة. تبقى الطلبات القائمة مرتبطة بإصدار السياسة الذي استقبلها.
          </Typography.Text>
        </Form.Item>
        <Form.Item label="أسباب الإرجاع المسموحة">
          <Checkbox.Group options={parcelReturnReasons.map(value=>({value,label:reasonLabels[value]}))} value={draft.reasons}
            disabled={busy} onChange={v=>update('reasons',selected(v,parcelReturnReasons))}/>
          {!draft.reasons.length?<Typography.Text type="secondary">لن يُسمح بالإرجاع لأي سبب في هذا الإصدار.</Typography.Text>:null}
        </Form.Item>
        <Space><Button type="primary" htmlType="submit" disabled={!input||stale||!ready||busy||pending.length>0}>مراجعة الإصدار</Button>
          <Button disabled={busy} onClick={()=>setDraft(null)}>إلغاء المسودة</Button></Space>
      </Form>:null}
    </Space>
    <Modal title="تأكيد اعتماد سياسة وصل لي" open={!!review} okText={pending.length?'إعادة إرسال الطلب نفسه':'تأكيد الاعتماد'}
      cancelText="إلغاء" confirmLoading={busy} onCancel={()=>{if(!busy)setReview(null);}}
      onOk={()=>{if(review)void publish(review);}}>
      {review?<Space orientation="vertical">
        <Typography.Text>سيُطبق الإصدار على الطلبات الجديدة بعد الاعتماد. الإصدار السابق {review.expectedVersion}.</Typography.Text>
        <ParcelPolicySummary policy={review}/>
      </Space>:null}
    </Modal>
  </Card>;
}
