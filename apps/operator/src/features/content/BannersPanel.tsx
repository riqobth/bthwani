import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  ServiceError,
  type BannerStatus,
  type BannerTone,
  type MerchandisingBanner,
  type ProductClient as Client,
  type Session,
} from '@bthwani/api-client';
import { Alert, Button, Card, Form, Modal, Segmented, Space, Table, Tabs, Tag, Typography } from 'antd';
import { BannerFormFields, bannerRouteOptions, bannerToneMeta as toneMeta } from './BannerFormFields';
import { BannerImageEditor } from './BannerImageEditor';
import { BannerScheduleModal } from './BannerScheduleModal';
import { sortBanners } from './banner-order';
import type { ColumnsType } from 'antd/es/table';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';
import { ServiceFilterControl, type ServiceFilter } from '../../ui/service-filter';
import { bannerServices } from './banner-service';

const statusMeta: Record<BannerStatus, { label: string; color: string }> = {
  draft: { label: 'مسودة', color: 'default' },
  published: { label: 'منشورة', color: 'success' },
  archived: { label: 'مؤرشفة', color: 'warning' },
};

type BannerFormValues = {
  placement:MerchandisingBanner['placement'];
  title: string;
  subtitle?: string;
  ctaLabel?: string;
  routeKind: string;
  storeId?: number;
  reservationTarget?:string;
  tone: BannerTone;
  status: BannerStatus;
  sortOrder: number;
};

type Props = {
  client: Client;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

const placementMeta:Record<MerchandisingBanner['placement'],{label:string;description:string}>={
  discovery:{label:'اللافتات العلوية',description:'إعلانات المنصة الأفقية بين الدوام والتصنيفات، مثل الاشتراكات وإطلاق الخدمات.'},
  discovery_offers:{label:'عروض التسوق السفلية',description:'صور عروض المتاجر الكبيرة تحت التصنيفات. يفتح الضغط متجر العرض.'},
  reservations:{label:'عروض الحجوزات',description:'لافتات صفحة الحجوزات ووجهاتها الخاصة بها.'},
};
const placements=['discovery','discovery_offers','reservations'] as const;
function bannerDefaults(placement:MerchandisingBanner['placement']):Partial<BannerFormValues>{
  return {placement,routeKind:placement==='reservations'?'none':placement==='discovery_offers'?'store':'browse',
    tone:'highlight',status:'draft',sortOrder:100};
}

function buildDestination(values:BannerFormValues):MerchandisingBanner['destination']{
  if(values.routeKind==='store'&&values.storeId)return {kind:'store',storeId:values.storeId};
  if(values.routeKind==='reservation_offer'&&values.reservationTarget){
    const [storeId,offerId]=values.reservationTarget.split(':').map(Number);
    if(storeId!==undefined&&offerId!==undefined&&Number.isSafeInteger(storeId)&&storeId>0&&Number.isSafeInteger(offerId)&&offerId>0)return {kind:'reservation_offer',storeId,offerId};
  }
  return {kind:values.routeKind as 'none'|'browse'|'parcels'|'rides'|'market'|'reservations'};
}

function validPendingBannerPayload(value:{title:string;subtitle:string;ctaLabel:string;placement:MerchandisingBanner['placement'];destination:MerchandisingBanner['destination'];tone:BannerTone;status:BannerStatus;sortOrder:number}):boolean{
  if(!value||typeof value!=='object'||!value.destination||typeof value.destination!=='object')return false;
  const destination=value.destination;
  const destinationStoreId=destination.storeId;
  const destinationOfferId=destination.offerId;
  const validDestination=value.placement==='discovery'
    ?(['none','browse','parcels','rides','market','reservations'].includes(destination.kind)||(destination.kind==='store'&&destinationStoreId!==undefined&&Number.isSafeInteger(destinationStoreId)&&destinationStoreId>0))
    :value.placement==='discovery_offers'?(destination.kind==='store'&&destinationStoreId!==undefined&&Number.isSafeInteger(destinationStoreId)&&destinationStoreId>0)
    :(destination.kind==='none'||(destination.kind==='reservation_offer'&&destinationStoreId!==undefined&&destinationOfferId!==undefined&&Number.isSafeInteger(destinationStoreId)&&destinationStoreId>0&&Number.isSafeInteger(destinationOfferId)&&destinationOfferId>0));
  return typeof value.title==='string'&&typeof value.subtitle==='string'&&typeof value.ctaLabel==='string'&&
    (value.placement==='discovery'||value.placement==='discovery_offers'||value.placement==='reservations')&&validDestination&&
    ['accent','highlight','success','info'].includes(value.tone)&&['draft','published','archived'].includes(value.status)&&
    Number.isInteger(value.sortOrder)&&value.sortOrder>=0&&value.sortOrder<=10000;
}

export function BannersPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const { handle: handleScopedError, capture } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [createForm] = Form.useForm<BannerFormValues>();
  const [editForm] = Form.useForm<BannerFormValues>();
  const createRouteKind = Form.useWatch('routeKind', createForm);
  const editRouteKind = Form.useWatch('routeKind', editForm);
  const createPlacement=Form.useWatch('placement',createForm);
  const editPlacement=Form.useWatch('placement',editForm);
  const [reservationTargets,setReservationTargets]=useState<{value:string;label:string}[]>([]);
  const reservationSearchGeneration=useRef(0);
  const [rows, setRows] = useState<MerchandisingBanner[]>([]);
  const [activePlacement,setActivePlacement]=useState<MerchandisingBanner['placement']>('discovery');
  const [serviceFilter,setServiceFilter]=useState<ServiceFilter>('all');
  const unfinishedForms=useRef<Partial<Record<MerchandisingBanner['placement'],Partial<BannerFormValues>>>>({});
  const [filterStatus, setFilterStatus] = useState<'all' | BannerStatus>('all');
  const [imageBanner,setImageBanner]=useState<MerchandisingBanner|null>(null);
  const [scheduling,setScheduling]=useState<MerchandisingBanner|null>(null);
  const [windowStart,setWindowStart]=useState('');
  const [windowEnd,setWindowEnd]=useState('');
  const [editing, setEditing] = useState<MerchandisingBanner | null>(null);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const accountScope = client.context(session);

  // biome-ignore lint/correctness/useExhaustiveDependencies: Reset drafts when the authenticated account changes.
  useEffect(() => {
    setRows([]);
    setSaving(false);
    setEditing(null);
    setImageBanner(null);
    setScheduling(null);
    setError('');
    setNotice('');
    unfinishedForms.current = {};
    createForm.resetFields();
    editForm.resetFields();
  }, [accountScope, createForm, editForm]);

  const load = useCallback(async () => {
    const current = capture();
    setLoading(true);
    setError('');
    try {
      const banners = await client.operatorBanners(session);
      if (current()) setRows(sortBanners(banners));
    } catch (e) {
      if (!current()) return;
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        setRows([]);
        handleScopedError(e);
        if (e.status === 403) setError('لا تتوفر صلاحية عرض لافتات الواجهة لهذا الحساب.');
        return;
      }
      setError('تعذّر تحميل لافتات الواجهة.');
    } finally {
      if (current()) setLoading(false);
    }
  }, [client, session, handleScopedError, capture]);

  useEffect(() => {
    void load();
  }, [load]);

  const serviceRows=useMemo(()=>serviceFilter==='all'?rows:rows.filter(row=>bannerServices(row).includes(serviceFilter)),[rows,serviceFilter]);
  const counts = useMemo(() => {
    const result = { all: serviceRows.length, published: 0, draft: 0, archived: 0 };
    for (const row of serviceRows) result[row.status] += 1;
    return result;
  }, [serviceRows]);

  const visibleRows = useMemo(
    () => (filterStatus === 'all' ? serviceRows : serviceRows.filter(r => r.status === filterStatus)),
    [serviceRows, filterStatus],
  );

  function changePlacement(value:string){
    const next=placements.find(item=>item===value);
    if(!next||next===activePlacement)return;
    unfinishedForms.current[activePlacement]=createForm.getFieldsValue(true);
    createForm.resetFields();
    createForm.setFieldsValue({...bannerDefaults(next),...unfinishedForms.current[next],placement:next});
    setActivePlacement(next);
    setFilterStatus('all');
    setNotice('');setError('');
  }

  const refreshReservationTargets=useCallback(async(query='')=>{
    const generation=++reservationSearchGeneration.current;
    try{
      const page=await client.publicReservationOffers(query?{query}:{});
      if(generation!==reservationSearchGeneration.current)return;
      setReservationTargets(page.items.map(offer=>({value:`${offer.storeId}:${offer.id}`,label:`${offer.storeName} · ${offer.title}`})));
    }catch{if(generation===reservationSearchGeneration.current)setReservationTargets([])}
  },[client]);

  function openEdit(banner: MerchandisingBanner) {
    const destination=banner.destination;
    const routeKind=destination.kind;
    const storeId=destination.kind==='store'?destination.storeId:undefined;
    const reservationTarget=destination.kind==='reservation_offer'&&destination.storeId&&destination.offerId?`${destination.storeId}:${destination.offerId}`:undefined;
    const reservationOfferId=destination.kind==='reservation_offer'?destination.offerId:undefined;
    if(reservationOfferId&&reservationTarget)void client.publicReservationOffer(reservationOfferId).then(offer=>setReservationTargets(current=>
      current.some(item=>item.value===reservationTarget)?current:[{value:reservationTarget,label:`${offer.storeName} · ${offer.title}`},...current])).catch(()=>{});
    editForm.setFieldsValue({
      placement:banner.placement,
      title: banner.title,
      subtitle: banner.subtitle,
      ctaLabel: banner.ctaLabel,
      routeKind,
      storeId,
      reservationTarget,
      tone: banner.tone,
      status: banner.status,
      sortOrder: banner.sortOrder,
    });
    setEditing(banner);
    setError('');
    setNotice('');
  }

  async function onCreate(values: BannerFormValues) {
    const current = capture();
    const scope = client.context(session);
    const storageKey = typeof scope === 'string' && /^[a-f0-9]{64}$/.test(scope)
      ? `bthwani.content.banner.create.${scope}` : null;
    let requestId: string | null = null;
    const removeCheckpoint = async () => {
      if (!storageKey || !requestId || !navigator.locks) return;
      await navigator.locks.request(storageKey, () => {
        const raw = localStorage.getItem(storageKey);
        if (raw && JSON.parse(raw).requestId === requestId) localStorage.removeItem(storageKey);
      });
    };
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const body = {
        title: values.title.trim(),
        subtitle: (values.subtitle ?? '').trim(),
        ctaLabel: (values.ctaLabel ?? '').trim(),
        placement:values.placement,
        destination:buildDestination(values),
        tone: values.tone,
        status: values.status,
        sortOrder: values.sortOrder,
      };
      const fingerprint=JSON.stringify(body);
      let checkpoint:{requestId:string;fingerprint:string;payload:typeof body}|null=null;
      if (!storageKey || !navigator.locks) throw new Error('Checkpoint unavailable');
      await navigator.locks.request(storageKey, () => {
       try{
        const raw=localStorage.getItem(storageKey);
        if(raw){
          const parsed=JSON.parse(raw) as {requestId?:unknown;fingerprint?:unknown;payload?:unknown};
          if(typeof parsed.requestId==='string'&&/^[0-9a-f-]{36}$/i.test(parsed.requestId)&&typeof parsed.payload==='object'&&parsed.payload!==null){
            const pending=parsed.payload as typeof body;
            if(JSON.stringify(pending)===parsed.fingerprint&&validPendingBannerPayload(pending)){
              checkpoint={requestId:parsed.requestId,fingerprint:parsed.fingerprint as string,payload:pending};
            }
          }
        }
       }catch{throw new Error('Invalid checkpoint');}
       if(!checkpoint){
         checkpoint={requestId:crypto.randomUUID(),fingerprint,payload:body};
         localStorage.setItem(storageKey,JSON.stringify(checkpoint));
       }
      });
      if (!current()) return;
      // The lock callback assigns the checkpoint before this continuation.
      const saved = checkpoint as {requestId:string;fingerprint:string;payload:typeof body} | null;
      if (!saved) throw new Error('Checkpoint unavailable');
      if(saved.fingerprint!==fingerprint){
        const destination=saved.payload.destination;
        setActivePlacement(saved.payload.placement);
        setFilterStatus('all');
        createForm.setFieldsValue({...saved.payload,routeKind:destination.kind,
          storeId:destination.kind==='store'?destination.storeId:undefined,
          reservationTarget:destination.kind==='reservation_offer'?`${destination.storeId}:${destination.offerId}`:undefined});
        setError('أُعيدت بيانات إنشاء سابق غير مؤكد. أرسلها كما هي لإعادة المحاولة الآمنة قبل بدء إنشاء آخر.');
        return;
      }
      requestId = saved.requestId;
      const created = await client.createOperatorBanner(session, {...body,requestId});
      await removeCheckpoint();
      if (!current()) return;
      setRows(prev => sortBanners([created, ...prev]));
      createForm.resetFields();
      createForm.setFieldsValue(bannerDefaults(values.placement));
      delete unfinishedForms.current[values.placement];
      setNotice(`تم إنشاء اللافتة #${created.id}.`);
      if(created.status==='draft')setImageBanner(created);
    } catch (e) {
      if (!current()) return;
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        handleScopedError(e);
        if (e.status === 403) setError('لا تتوفر صلاحية إنشاء اللافتات لهذا الحساب.');
        return;
      }
      if(e instanceof ServiceError&&[400,404,409].includes(e.status)){try{await removeCheckpoint()}catch{}}
      setError('تعذّر تأكيد الإنشاء. أُبقي طلب الإعادة آمنًا عند انقطاع الاتصال. راجع القائمة قبل إعادة المحاولة.');
    } finally {
      if (current()) setSaving(false);
    }
  }

  function openSchedule(banner:MerchandisingBanner){
    const input=(value:string|null|undefined)=>value?new Date(value).toISOString().slice(0,19):'';
    setWindowStart(input(banner.startsAt));
    setWindowEnd(input(banner.endsAt));
    setScheduling(banner);
    setError('');setNotice('');
  }

  async function saveSchedule(){
    if(!scheduling||saving)return;
    const instant=(value:string,original:string|null|undefined)=>{
      if(!value)return null;
      if(original&&new Date(original).toISOString().slice(0,19)===value)return original;
      return new Date(`${value}Z`).toISOString();
    };
    let startsAt:string|null,endsAt:string|null;
    try{
      startsAt=instant(windowStart,scheduling.startsAt);
      endsAt=instant(windowEnd,scheduling.endsAt);
      if(startsAt&&endsAt&&Date.parse(startsAt)>=Date.parse(endsAt))throw new Error('window');
    }catch{setError('يجب أن تكون نهاية الفترة بعد بدايتها.');return;}
    setSaving(true);setError('');setNotice('');
    try{
      const updated=await client.scheduleOperatorBanner(session,scheduling.id,{revision:scheduling.revision,startsAt,endsAt});
      setRows(prev=>sortBanners(prev.map(row=>row.id===updated.id?updated:row)));
      setScheduling(null);setNotice('تم حفظ فترة نشر اللافتة.');
    }catch(e){
      setScheduling(null);
      if(e instanceof ServiceError&&(e.status===401||e.status===403)){
        handleScopedError(e);
        if(e.status===403)setError('لا تتوفر صلاحية جدولة اللافتات لهذا الحساب.');
        return;
      }
      setRows([]);await load();
      setError(e instanceof ServiceError&&e.status===409?'تغيّرت اللافتة. راجع القائمة قبل المحاولة.':'تعذّر تأكيد الحفظ. راجع القائمة بعد تحديثها.');
    }finally{setSaving(false);}
  }

  async function moveBanner(banner:MerchandisingBanner,direction:'up'|'down'){
    if(saving||serviceFilter!=='all'||filterStatus!=='all')return;
    const placementRows=rows.filter(row=>row.placement===banner.placement);
    const index=placementRows.findIndex(row=>row.id===banner.id);
    const neighbor=placementRows[index+(direction==='up'?-1:1)];
    if(index<0||!neighbor)return;
    setSaving(true);setError('');setNotice('');
    try{
      const updated=await client.moveOperatorBanner(session,banner.id,{
        revision:banner.revision,neighborId:neighbor.id,neighborRevision:neighbor.revision,direction,
      });
      setRows(sortBanners(updated));
      setNotice(`تم تغيير ترتيب اللافتة #${banner.id}.`);
    }catch(error){
      if(error instanceof ServiceError&&(error.status===401||error.status===403)){
        handleScopedError(error);
        if(error.status===403)setError('لا تتوفر صلاحية ترتيب اللافتات لهذا الحساب.');
        return;
      }
      setRows([]);
      await load();
      setError(error instanceof ServiceError&&error.status===409
        ?'تغيّر ترتيب اللافتات. أُعيد تحميل القائمة، راجعها قبل المحاولة.'
        :'تعذر تأكيد الترتيب. راجع القائمة بعد إعادة تحميلها.');
    }finally{setSaving(false);}
  }

  async function applyUpdate(
    banner: MerchandisingBanner,
    patch: Partial<{
      title: string;
      subtitle: string;
      ctaLabel: string;
      placement:MerchandisingBanner['placement'];
      destination:MerchandisingBanner['destination'];
      tone: BannerTone;
      status: BannerStatus;
      sortOrder: number;
    }>,
    successMessage: string,
  ): Promise<boolean> {
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const updated = await client.updateOperatorBanner(session, banner.id, {
        revision: banner.revision,
        title: patch.title ?? banner.title,
        subtitle: patch.subtitle ?? banner.subtitle,
        ctaLabel: patch.ctaLabel ?? banner.ctaLabel,
        placement: patch.placement ?? banner.placement,
        destination: patch.destination ?? banner.destination,
        tone: patch.tone ?? banner.tone,
        status: patch.status ?? banner.status,
        sortOrder: patch.sortOrder ?? banner.sortOrder,
      });
      setRows(prev => sortBanners(prev.map(item => (item.id === updated.id ? updated : item))));
      setNotice(successMessage.replace('{id}', String(updated.id)).replace('{status}', statusMeta[updated.status].label));
      return true;
    } catch (e) {
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        handleScopedError(e);
        if (e.status === 403) setError('لا تتوفر صلاحية تعديل اللافتات لهذا الحساب.');
        return false;
      }
      if (e instanceof ServiceError && e.status === 409) {
        setError('تغيّرت اللافتة من جلسة أخرى. أعيد تحميل القائمة.');
        void load();
        return false;
      }
      setError('تعذّر تحديث اللافتة.');
      return false;
    } finally {
      setSaving(false);
    }
  }

  async function onEditSubmit(values: BannerFormValues) {
    if (!editing) return;
    const ok = await applyUpdate(
      editing,
      {
        title: values.title.trim(),
        subtitle: (values.subtitle ?? '').trim(),
        ctaLabel: (values.ctaLabel ?? '').trim(),
        placement:values.placement,
        destination:buildDestination(values),
        tone: values.tone,
        status: values.status,
        sortOrder: values.sortOrder,
      },
      'تم حفظ تعديلات اللافتة #{id}.',
    );
    if (ok) {
      setEditing(null);
    }
  }

  const columns: ColumnsType<MerchandisingBanner> = [
    {
      title: 'اللافتة',
      dataIndex: 'title',
      render: (title: string, record) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>{title}</Typography.Text>
          {record.subtitle ? <Typography.Text type="secondary">{record.subtitle}</Typography.Text> : null}
          {record.ctaLabel ? (
            <Typography.Text type="secondary" style={{ fontSize: 12 }}>
              الزر: {record.ctaLabel}
            </Typography.Text>
          ) : null}
        </Space>
      ),
    },
    {
      title: 'موضع الظهور',
      dataIndex: 'placement',
      render: (placement: MerchandisingBanner['placement']) => placementMeta[placement].label,
    },
    {
      title: 'الوجهة',
      dataIndex: 'destination',
      render: (destination:MerchandisingBanner['destination']) => <Tag>{destination.kind==='store'?`متجر #${destination.storeId}`:destination.kind==='reservation_offer'?`عرض #${destination.offerId}`:bannerRouteOptions.find(option=>option.value===destination.kind)?.label??destination.kind}</Tag>,
    },
    {
      title: 'النمط',
      dataIndex: 'tone',
      render: (tone: BannerTone) => toneMeta[tone],
    },
    {
      title: 'الترتيب',
      dataIndex: 'sortOrder',
      width: 165,
      render: (sortOrder: number, record) => (
        <Space size={4} wrap>
          <Typography.Text style={{whiteSpace:'nowrap'}}>{sortOrder}</Typography.Text>
          <Button
            size="small"
            disabled={saving || filterStatus!=='all' || serviceFilter!=='all' || rows.filter(row=>row.placement===record.placement)[0]?.id===record.id}
            aria-label={`تقديم اللافتة ${record.title}`}
            onClick={() => void moveBanner(record,'up')}
          >
            أعلى
          </Button>
          <Button
            size="small"
            disabled={saving || filterStatus!=='all' || serviceFilter!=='all' || rows.filter(row=>row.placement===record.placement).at(-1)?.id===record.id}
            aria-label={`تأخير اللافتة ${record.title}`}
            onClick={() => void moveBanner(record,'down')}
          >
            أسفل
          </Button>
        </Space>
      ),
    },
    {
      title: 'الحالة',
      dataIndex: 'status',
      render: (status: BannerStatus) => <Tag color={statusMeta[status].color}>{statusMeta[status].label}</Tag>,
    },
    {
      title: 'إجراءات',
      render: (_, record) => (
        <Space wrap>
          <Button size="small" disabled={saving} onClick={() => openEdit(record)}>
            تعديل
          </Button>
          {record.status==='draft'?<Button size="small" disabled={saving} onClick={()=>setImageBanner(record)}>صورة اللافتة</Button>:null}
          <Button size="small" disabled={saving} onClick={()=>openSchedule(record)}>جدولة النشر</Button>
          {record.status !== 'published' ? (
            <Button
              size="small"
              type="primary"
              disabled={saving}
              onClick={() =>
                void applyUpdate(record, { status: 'published' }, 'تم تحديث حالة اللافتة #{id} إلى «{status}».')
              }
            >
              نشر
            </Button>
          ) : null}
          {record.status === 'published' ? (
            <Button
              size="small"
              disabled={saving}
              onClick={() =>
                void applyUpdate(record, { status: 'archived' }, 'تم تحديث حالة اللافتة #{id} إلى «{status}».')
              }
            >
              أرشفة
            </Button>
          ) : null}
          {record.status === 'archived' ? (
            <Button
              size="small"
              disabled={saving}
              onClick={() =>
                void applyUpdate(record, { status: 'draft' }, 'تم تحديث حالة اللافتة #{id} إلى «{status}».')
              }
            >
              إعادة لمسودة
            </Button>
          ) : null}
        </Space>
      ),
    },
  ];

  return (
    <Space orientation="vertical" size="large" style={{ width: '100%' }}>
      {notice ? <Alert type="success" showIcon title={notice} /> : null}
      {error ? <Alert type="warning" showIcon title={error} /> : null}
      <Typography.Title level={4}>إنشاء لافتة حسب موضع الظهور</Typography.Title>
      <Tabs activeKey={activePlacement} onChange={changePlacement}
        items={placements.map(placement=>({key:placement,label:placementMeta[placement].label,disabled:saving}))}/>
      <Typography.Text type="secondary">{placementMeta[activePlacement].description}</Typography.Text>
      <Card title={`إضافة · ${placementMeta[activePlacement].label}`}>
        <Form
          form={createForm}
          name="createBanner"
          layout="vertical"
          initialValues={bannerDefaults('discovery')}
          onValuesChange={changed=>{if('placement' in changed){createForm.setFieldsValue({routeKind:changed.placement==='reservations'?'none':changed.placement==='discovery_offers'?'store':'browse',storeId:undefined,reservationTarget:undefined});if(changed.placement==='reservations')void refreshReservationTargets();}}}
          onFinish={values => void onCreate(values)}
        >
          <BannerFormFields routeKind={createRouteKind} placement={createPlacement} reservationTargets={reservationTargets} onSearchReservationTargets={q=>void refreshReservationTargets(q)} statusLabel="الحالة الأولية" withPlaceholders fixedPlacement />
          <Button type="primary" htmlType="submit" loading={saving}>
            إنشاء مسودة
          </Button>
        </Form>
      </Card>

      <Card
        title="اللافتات المسجّلة"
        extra={
          <Space wrap>
            <Segmented
              value={filterStatus}
              onChange={value => setFilterStatus(value as 'all' | BannerStatus)}
              options={[
                { value: 'all', label: `الكل (${counts.all})` },
                { value: 'published', label: `منشورة (${counts.published})` },
                { value: 'draft', label: `مسودة (${counts.draft})` },
                { value: 'archived', label: `مؤرشفة (${counts.archived})` },
              ]}
            />
            <Button onClick={() => void load()} loading={loading}>
              تحديث
            </Button>
          </Space>
        }
      >
        <Space orientation="vertical" style={{width:'100%'}}>
        <ServiceFilterControl value={serviceFilter} onChange={setServiceFilter} disabled={saving}/>
        <Typography.Text type="secondary">تُعرض اللافتات المرتبطة بالخدمة من موضع ظهورها أو وجهتها. تشمل «الكل» اللافتات العامة أيضًا.</Typography.Text>
        {filterStatus!=='all'||serviceFilter!=='all'?<Typography.Text type="secondary">اختر الكل في فلتر الخدمة والحالة لتغيير الترتيب داخل موضع الظهور.</Typography.Text>:null}
        <Table
          rowKey="id"
          columns={columns}
          dataSource={visibleRows}
          loading={loading}
          locale={{emptyText:'لا توجد لافتات مطابقة.'}}
          scroll={{ x: 720 }}
          pagination={{ pageSize: 10, hideOnSinglePage: true }}
        />
        </Space>
      </Card>

      {imageBanner?<BannerImageEditor key={imageBanner.id} client={client} session={session} banner={imageBanner}
        onClose={()=>setImageBanner(null)}
        onSaved={updated=>{setRows(prev=>sortBanners(prev.map(row=>row.id===updated.id?updated:row)));setImageBanner(null);setNotice('تم حفظ صورة اللافتة.');}}
        onUncertain={()=>{setImageBanner(null);setRows([]);void load().then(()=>setError('تعذّر تأكيد حفظ الصورة. راجع القائمة قبل المحاولة.'));}}/>:null}

      <BannerScheduleModal
        open={scheduling !== null}
        saving={saving}
        windowStart={windowStart}
        windowEnd={windowEnd}
        error={error}
        onChangeStart={setWindowStart}
        onChangeEnd={setWindowEnd}
        onCancel={() => setScheduling(null)}
        onSave={() => void saveSchedule()}
      />

      <Modal
        open={editing !== null}
        title={editing ? `تعديل اللافتة #${editing.id}` : 'تعديل اللافتة'}
        okText="حفظ التعديلات"
        cancelText="إلغاء"
        confirmLoading={saving}
        onCancel={() => setEditing(null)}
        onOk={() => editForm.submit()}
        destroyOnHidden
      >
        <Form form={editForm} name="editBanner" layout="vertical" onValuesChange={changed=>{if('placement' in changed){editForm.setFieldsValue({routeKind:changed.placement==='reservations'?'none':changed.placement==='discovery_offers'?'store':'browse',storeId:undefined,reservationTarget:undefined});if(changed.placement==='reservations')void refreshReservationTargets();}}} onFinish={values => void onEditSubmit(values)}>
          <BannerFormFields routeKind={editRouteKind} placement={editPlacement} reservationTargets={reservationTargets} onSearchReservationTargets={q=>void refreshReservationTargets(q)} statusLabel="الحالة" includeArchived />
        </Form>
      </Modal>
    </Space>
  );
}
