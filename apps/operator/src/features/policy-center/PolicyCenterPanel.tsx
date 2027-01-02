import {useEffect, useMemo, useState} from 'react';
import {Alert, Button, Card, Col, Collapse, Input, Row, Select, Space, Tag, Typography} from 'antd';
import {Link, useSearchParams} from 'react-router';
import {
  formatMoney, parseIntegerInput, ServiceError,
  type Session, type productClient, type VehicleServicePolicyService,
} from '@bthwani/api-client';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {operatorDestination} from '../../ui/operator-destination';
import {OperatorIcon} from '../../ui/OperatorIcon';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {StoreStaffPolicySummary} from '../merchants/StoreStaffPolicyPanel';
import {ParcelPolicySummary} from '../logistics/ParcelPolicySummary';
import {OrderAttentionPolicySummary} from '../orders/OrderAttentionPolicyPanel';
import {cancellationScopeDescription, OrderCancellationPolicySummary} from '../orders/OrderCancellationPolicyPanel';
import {allowedRideClassVehicles, classes, documents, expiryOptions, vehicleServiceLabels, vehicleServices, vehicles} from '../fleet/vehicle-policy-options';
import {latestPoliciesByCurrency} from './current-policies';

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  active: boolean;
  onUnauthorized: () => void;
  onForbidden: () => void;
};
type Readback<T> =
  | {state: 'loading'}
  | {state: 'error'}
  | {state: 'forbidden'}
  | {state: 'ready'; value: T};

// Every owner is read independently. A newer request, account or refresh
// invalidates the previous result before it can be displayed as current.
function usePolicyReadback<T>(
  read: () => Promise<T>, refresh: number, handleScopedError: (err: unknown) => boolean,
) {
  const [entry, setEntry] = useState<{read: () => Promise<T>; refresh: number; result: Readback<T>}>();
  useEffect(() => {
    let current = true;
    let generation = 0;
    const load = () => {
      const attempt = ++generation;
      setEntry({read, refresh, result: {state: 'loading'}});
      void read().then(
        value => { if (current && attempt === generation) setEntry({read, refresh, result: {state: 'ready', value}}); },
        error => {
          if (!current || attempt !== generation) return;
          const forbidden = error instanceof ServiceError && error.status === 403;
          setEntry({read, refresh, result: {state: forbidden ? 'forbidden' : 'error'}});
          if (error instanceof ServiceError && (error.status === 401 || forbidden)) handleScopedError(error);
        },
      );
    };
    const onVisible = () => { if (document.visibilityState === 'visible') load(); };
    load();
    window.addEventListener('focus', load);
    document.addEventListener('visibilitychange', onVisible);
    return () => {
      current = false;
      window.removeEventListener('focus', load);
      document.removeEventListener('visibilitychange', onVisible);
    };
  }, [read, refresh, handleScopedError]);
  return entry?.read === read && entry.refresh === refresh ? entry.result : {state: 'loading' as const};
}

function ReadState({state}: {state: 'loading' | 'error' | 'forbidden'}) {
  if (state === 'loading') return <Typography.Text type="secondary">جارٍ تحميل القاعدة السارية…</Typography.Text>;
  return <Alert type="warning" showIcon title={state === 'forbidden'
    ? 'لا تتوفر صلاحية عرض هذه القاعدة.'
    : 'تعذّر تحميل القاعدة الحالية. حدّث المركز للمحاولة مجددًا.'}/>;
}

function OwnerLink({to, children}: {to: string; children: string}) {
  return <Link to={to}>{children}</Link>;
}

function AppearanceReference({client, session, refresh, onUnauthorized, onForbidden}: Props & {refresh: number}) {
  const {handle} = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const read = useMemo(() => () => client.operatorApplicationAppearance(session, 'merchant'), [client, session]);
  const result = usePolicyReadback(read, refresh, handle);
  return <Card title="تخصيص تطبيق التاجر" extra={<Tag>المظهر</Tag>}>
    <Space orientation="vertical" size="middle" style={{width: '100%'}}>
      <Typography.Text type="secondary">نطاق القاعدة · تخصيص التاجر لمظهر تطبيقه.</Typography.Text>
      {result.state !== 'ready' ? <ReadState state={result.state}/> : <>
        <Tag color={result.value.published.personalAllowed ? 'success' : 'default'}>
          {result.value.published.personalAllowed ? 'التخصيص مسموح' : 'التخصيص موقوف'}
        </Tag>
        <Typography.Text type="secondary">
          {result.value.publishedRevision ? `الإصدار المنشور #${result.value.publishedRevision}` : 'الإعداد الافتراضي'}
        </Typography.Text>
        {result.value.history.length ? <Collapse size="small" items={[{
          key:'history', label:'سجل إصدارات المظهر', children:<Space orientation="vertical" size="small">
            {result.value.history.map(revision => <Typography.Text key={revision}>الإصدار {revision}</Typography.Text>)}
          </Space>,
        }]}/> : null}
        <OwnerLink to={operatorDestination('appearance-merchant')}>فتح إدارة مظهر التاجر وسجل الإصدارات</OwnerLink>
      </>}
    </Space>
  </Card>;
}

function ParcelReference({client, session, refresh, onUnauthorized, onForbidden}: Props & {refresh: number}) {
  const {handle} = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const read = useMemo(() => () => client.operatorParcelPolicy(session), [client, session]);
  const result = usePolicyReadback(read, refresh, handle);
  return <Card title="شروط خدمة وصل لي" extra={<Tag>وصل لي</Tag>}>
    <Space orientation="vertical" size="middle" style={{width: '100%'}}>
      <Typography.Text type="secondary">نطاق القاعدة · طلبات وصل لي الجديدة.</Typography.Text>
      {result.state !== 'ready' ? <ReadState state={result.state}/> : <>
        {result.value ? <>
          <Typography.Text>الإصدار {result.value.version} · نُشر في {formatProductDateTime(result.value.publishedAt)}</Typography.Text>
          <ParcelPolicySummary policy={result.value}/>
        </> : <Typography.Text type="secondary">لا يوجد إصدار منشور بعد.</Typography.Text>}
        <OwnerLink to={operatorDestination('logistics', undefined, undefined, undefined, 'service-conditions')}>
          فتح شروط خدمة وصل لي
        </OwnerLink>
      </>}
    </Space>
  </Card>;
}

function OrderAttentionReference({client,session,refresh,onUnauthorized,onForbidden}:Props&{refresh:number}){
  const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
  const read=useMemo(()=>()=>client.operatorOrderAttentionPolicy(session),[client,session]);
  const result=usePolicyReadback(read,refresh,handle);
  return <Card title="مدد متابعة طلبات المتاجر" extra={<Tag>الطلبات</Tag>}>
    <Space orientation="vertical" size="middle" style={{width:'100%'}}>
      <Typography.Text type="secondary">نطاق القاعدة · طلبات المتاجر الجديدة.</Typography.Text>
      {result.state!=='ready'?<ReadState state={result.state}/>:<>
        {result.value?<OrderAttentionPolicySummary policy={result.value}/>:
          <Typography.Text type="secondary">لم تُضبط مدد المتابعة بعد.</Typography.Text>}
        <OwnerLink to={operatorDestination('order-monitor',undefined,undefined,undefined,'order-conditions')}>
          فتح إدارة مدد متابعة الطلبات
        </OwnerLink>
      </>}
    </Space>
  </Card>;
}

function OrderCancellationReference({client,session,refresh,onUnauthorized,onForbidden}:Props&{refresh:number}){
  const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
  const read=useMemo(()=>()=>client.operatorCancellationPolicy(session),[client,session]);
  const result=usePolicyReadback(read,refresh,handle);
  return <Card title="سياسة إلغاء طلبات المتاجر" extra={<Tag>الطلبات</Tag>}>
    <Space orientation="vertical" size="middle" style={{width:'100%'}}>
      <Typography.Text type="secondary">{cancellationScopeDescription}</Typography.Text>
      {result.state!=='ready'?<ReadState state={result.state}/>:<>
        {result.value?<OrderCancellationPolicySummary policy={result.value}/>:
          <Typography.Text type="secondary">لم يُنشر إصدار لسياسة الإلغاء بعد.</Typography.Text>}
        <OwnerLink to={operatorDestination('order-monitor',undefined,undefined,undefined,'cancellation-conditions')}>
          فتح إدارة سياسة الإلغاء
        </OwnerLink>
      </>}
    </Space>
  </Card>;
}

function StoreStaffReference({client,session,refresh,onUnauthorized,onForbidden}:Props&{refresh:number}){
  const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
  const read=useMemo(()=>()=>client.operatorStoreStaffPolicy(session),[client,session]);
  const result=usePolicyReadback(read,refresh,handle);
  return <Card title="سياسة دعوات موظفي المتاجر" extra={<Tag>المتاجر</Tag>}>
    <Space orientation="vertical" size="middle">
      {result.state!=='ready'?<ReadState state={result.state}/>:<>
        <StoreStaffPolicySummary policy={result.value}/>
        <OwnerLink to={operatorDestination('stores',undefined,undefined,undefined,'staff-policy')}>فتح إدارة سياسة الدعوات</OwnerLink>
      </>}
    </Space>
  </Card>;
}

function DeliveryThresholdReference({client,session,refresh,onUnauthorized,onForbidden}:Props&{refresh:number}){
  const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
  const read=useMemo(()=>()=>client.operatorDeliveryThresholdPolicy(session),[client,session]);
  const result=usePolicyReadback(read,refresh,handle);
  return <Card title="سياسة حدود توصيل المتاجر" extra={<Tag>المتاجر</Tag>}>
    <Space orientation="vertical" size="middle">
      {result.state!=='ready'?<ReadState state={result.state}/>:<>
        <Typography.Text>الحد الأدنى · {result.value.allowStoreMinimum?'مسموح':'غير مسموح'}</Typography.Text>
        <Typography.Text>حد التوصيل المجاني · {result.value.allowStoreFreeThreshold?'مسموح':'غير مسموح'}</Typography.Text>
        <Typography.Text type="secondary">الإصدار {result.value.version}</Typography.Text>
        <OwnerLink to={operatorDestination('stores',undefined,undefined,undefined,'delivery-threshold-policy')}>فتح إدارة السياسة</OwnerLink>
      </>}
    </Space>
  </Card>;
}

function CommissionReference({client, session, refresh, onUnauthorized, onForbidden}: Props & {refresh: number}) {
  const {handle} = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const read = useMemo(() => () => client.operatorCommissionPolicies(session), [client, session]);
  const result = usePolicyReadback(read, refresh, handle);
  const [params, setParams] = useSearchParams();
  const storeId = parseIntegerInput(params.get('storeId') ?? '', 1, Number.MAX_SAFE_INTEGER) ?? undefined;
  const selected = result.state === 'ready' ? result.value.find(row => row.storeId === storeId) : undefined;
  function selectStore(id: number | undefined) {
    setParams(id === undefined ? {} : {storeId: String(id)});
  }
  return <Card title="عمولات المتاجر" extra={<Tag>المالية</Tag>}>
    <Space orientation="vertical" size="middle" style={{width: '100%'}}>
      <Typography.Text type="secondary">نطاق القاعدة · كل متجر وفق شروطه المالية.</Typography.Text>
      {result.state !== 'ready' ? <ReadState state={result.state}/> : <>
        <Select aria-label="متجر العمولة" showSearch allowClear optionFilterProp="label"
          placeholder="اختر متجرًا لعرض عمولته" value={selected?.storeId} onChange={selectStore}
          style={{width: '100%'}}
          options={result.value.map(row => ({value: row.storeId, label: `${row.storeName} · #${row.storeId}`}))}/>
        {params.has('storeId') && !selected ? <Alert type="warning" showIcon title="المتجر المطلوب غير متاح لهذا الحساب."/> : null}
        {selected ? <>
          <Typography.Text>العمولة الحالية · {(selected.commissionBps / 100).toFixed(2)}%</Typography.Text>
          <Typography.Text type="secondary">{selected.revision ? `الإصدار ${selected.revision}` : 'القيمة التجريبية الافتراضية'}</Typography.Text>
          <Typography.Text type="secondary">{selected.canManage ? 'يمكنك طلب تعديل عمولة هذا المتجر.' : 'الاطلاع متاح لهذا المتجر.'}</Typography.Text>
        </> : null}
        {(!params.has('storeId') || selected) ?
          <OwnerLink to={operatorDestination('ledger', undefined, selected?.storeId, undefined, 'commissions')}>
            فتح إدارة عمولات المتاجر
          </OwnerLink> : null}
      </>}
    </Space>
  </Card>;
}

function SyntheticDeliveryFundingReference({client, session, refresh, onUnauthorized, onForbidden}: Props & {refresh: number}) {
  const {handle} = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const read = useMemo(() => () => client.readSyntheticDeliveryFunding(session), [client, session]);
  const result = usePolicyReadback(read, refresh, handle);
  return <Card title="ميزانية اشتراكات التوصيل التجريبية" extra={<Tag>المالية</Tag>}>
    <Space orientation="vertical" size="small" style={{width:'100%'}}>
      <Typography.Text type="secondary">نطاق القاعدة · رعاية رسوم التوصيل ضمن السوق التجريبي المحلي.</Typography.Text>
      {result.state !== 'ready' ? <ReadState state={result.state}/> : <>
        <Typography.Text>الميزانية · {formatMoney(result.value.capMinor, result.value.currency)}</Typography.Text>
        <Typography.Text>المحجوز والمستهلك · {formatMoney(result.value.reservedMinor, result.value.currency)}</Typography.Text>
        <Typography.Text type="secondary">الإصدار {result.value.revision}</Typography.Text>
        <OwnerLink to={operatorDestination('ledger', undefined, undefined, undefined, 'synthetic-delivery-funding')}>
          فتح إدارة ميزانية اشتراكات التوصيل
        </OwnerLink>
      </>}
    </Space>
  </Card>;
}

function CampaignBudgetReference({client,session,refresh,onUnauthorized,onForbidden}:Props&{refresh:number}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const read=useMemo(()=>()=>client.operatorCampaigns(session),[client,session]);
 const result=usePolicyReadback(read,refresh,handle);
 const [campaignId,setCampaignId]=useState<number>();
 const campaigns=result.state==='ready'?result.value.filter(c=>c.budgetCapMinor!==undefined&&c.budgetCurrency):[];
 const selected=campaigns.find(c=>c.id===campaignId)??campaigns[0];
 return <Card title="سقف ميزانية الحملات" extra={<Tag>التسويق</Tag>}>
  <Space orientation="vertical" size="small" style={{width:'100%'}}>
   <Typography.Text type="secondary">نطاق القاعدة · سقف الحملة الذي يحدده التاجر عند إنشائها.</Typography.Text>
   {result.state!=='ready'?<ReadState state={result.state}/>:selected&&selected.budgetCurrency&&selected.budgetCapMinor!==undefined?<>
    <Select aria-label="حملة الميزانية" showSearch optionFilterProp="label" style={{width:'100%'}}
     value={selected.id} onChange={setCampaignId}
     options={campaigns.map(c=>({value:c.id,label:c.title+' · '+c.storeName}))}/>
    <Typography.Text>المصروف · {formatMoney(selected.spentMinor,selected.budgetCurrency)}</Typography.Text>
    <Typography.Text>السقف · {formatMoney(selected.budgetCapMinor,selected.budgetCurrency)}</Typography.Text>
    <Tag color={selected.budgetExhaustedAt?'warning':'default'}>
     {selected.budgetExhaustedAt?'توقفت لاستنفاد الميزانية':selected.enabled?'الحملة مفعّلة':'الحملة موقوفة'}
    </Tag>
    <OwnerLink to={operatorDestination('marketing-campaigns',selected.id)}>فتح الحملة في إدارة التسويق</OwnerLink>
   </>:<>
    <Typography.Text type="secondary">لا توجد حملات بسقف ميزانية متاح للعرض.</Typography.Text>
    <OwnerLink to={operatorDestination('marketing-campaigns')}>فتح إدارة الحملات التسويقية</OwnerLink>
   </>}
  </Space>
 </Card>;
}

function AccountingPeriodsReference({client,session,refresh,onUnauthorized,onForbidden}:Props&{refresh:number}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const read=useMemo(()=>()=>client.operatorAccountingPeriods(session),[client,session]);
 const result=usePolicyReadback(read,refresh,handle);
 const latest=result.state==='ready'?result.value[0]:undefined;
 return <Card title="الفترات المحاسبية والمطابقة" extra={<Tag>المالية</Tag>}>
  <Space orientation="vertical" size="small" style={{width:'100%'}}>
   <Typography.Text type="secondary">نطاق القاعدة · قفل الفترات المحاسبية وتسوية القيود في الفترة المفتوحة.</Typography.Text>
   {result.state!=='ready'?<ReadState state={result.state}/>:<>
    {latest?<>
     <Typography.Text>آخر فترة مقفلة · {latest.periodKey}</Typography.Text>
     <Typography.Text type="secondary">تاريخ القفل · {formatProductDateTime(latest.lockedAt)}</Typography.Text>
     <Typography.Text type="secondary">الفترات المقفلة · {result.value.length}</Typography.Text>
    </>:<Typography.Text type="secondary">لا توجد فترات محاسبية مقفلة بعد.</Typography.Text>}
    <OwnerLink to={operatorDestination('ledger',undefined,undefined,undefined,'accounting-periods')}>
     فتح إقفال الفترات وقيود التسوية
    </OwnerLink>
    <OwnerLink to={operatorDestination('ledger')}>فتح دفتر الأستاذ والمطابقة</OwnerLink>
   </>}
  </Space>
 </Card>;
}

function DeliveryFundingScope({client,session,refresh,onUnauthorized,onForbidden,storeId,currency}:
 Props&{refresh:number;storeId:number;currency:string}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const read=useMemo(()=>()=>client.operatorDeliveryFunding(session,storeId,currency),[client,session,storeId,currency]);
 const result=usePolicyReadback(read,refresh,handle);
 const current=result.state==='ready'?result.value.versions.find(v=>v.versionId===result.value.currentVersion):undefined;
 return result.state!=='ready'?<ReadState state={result.state}/>:<>
  <Typography.Text>{result.value.currentVersion?'اتفاقية مفعّلة':'لا توجد اتفاقية مفعّلة لهذه العملة.'}</Typography.Text>
  {result.value.currentVersion&&<Typography.Text dir="ltr">{result.value.currentVersion}</Typography.Text>}
  {current&&<Typography.Text>الممول · {current.sponsor==='platform'?'المنصة':'المتجر'}</Typography.Text>}
  <OwnerLink to={operatorDestination('ledger',undefined,storeId,undefined,'delivery-funding')+'&currency='+currency}>
   فتح اتفاقيات تمويل التوصيل لهذا المتجر
  </OwnerLink>
 </>;
}

function DeliveryFundingReference(props:Props&{refresh:number}){
 const {client,session,refresh,onUnauthorized,onForbidden}=props;
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const read=useMemo(()=>()=>client.operatorPublishedStores(session),[client,session]);
 const stores=usePolicyReadback(read,refresh,handle);
 const [storeId,setStoreId]=useState<number>();
 const [currency,setCurrency]=useState('YER');
 const selected=stores.state==='ready'&&stores.value.some(s=>s.id===storeId)?storeId:undefined;
 return <Card title="اتفاقيات تمويل حدود التوصيل" extra={<Tag>المالية</Tag>}>
  <Space orientation="vertical" size="small" style={{width:'100%'}}>
   <Typography.Text type="secondary">نطاق القاعدة · إعفاء حدود التوصيل التجريبي لكل متجر وعملة.</Typography.Text>
   {stores.state!=='ready'?<ReadState state={stores.state}/>:<>
    <Select aria-label="متجر اتفاقية التمويل" showSearch allowClear optionFilterProp="label"
     style={{width:'100%'}} placeholder="اختر متجرًا" value={selected} onChange={setStoreId}
     options={stores.value.map(s=>({value:s.id,label:`${s.name} · #${s.id}`}))}/>
    <Input aria-label="عملة اتفاقية التمويل" dir="ltr" maxLength={3} value={currency}
     onChange={e=>setCurrency(e.target.value.toUpperCase())}/>
    {!/^[A-Z]{3}$/.test(currency)?<Typography.Text type="warning">أدخل رمز عملة من ثلاثة أحرف.</Typography.Text>:
     selected!==undefined?<DeliveryFundingScope key={selected+':'+currency} {...props} storeId={selected} currency={currency}/>:null}
   </>}
  </Space>
 </Card>;
}

function SyntheticDeliveryPlansReference({client, session, refresh, onUnauthorized, onForbidden}: Props & {refresh: number}) {
  const {handle} = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const read = useMemo(() => async () => {
    const [plans, stores] = await Promise.all([
      client.operatorDeliveryStudyPlans(session), client.deliveryStudyStores(session),
    ]);
    return {plans: plans.filter(plan => plan.published), stores};
  }, [client, session]);
  const result = usePolicyReadback(read, refresh, handle);
  return <Card title="خطط اشتراكات التوصيل التجريبية" extra={<Tag>التسويق</Tag>}>
    <Space orientation="vertical" size="small" style={{width:'100%'}}>
      <Typography.Text type="secondary">نطاق القاعدة · شروط الخطط المنشورة للمتاجر المحددة محليًا.</Typography.Text>
      {result.state !== 'ready' ? <ReadState state={result.state}/> : <>
        {result.value.plans.length ? result.value.plans.map(plan => <Space key={plan.id} orientation="vertical" size="small">
          <Typography.Text strong>{plan.name} · الإصدار {plan.revision}</Typography.Text>
          <Typography.Text>{formatMoney(plan.price, plan.currency)} · {plan.deliveries} توصيلات · {plan.days} يومًا</Typography.Text>
          <Typography.Text type="secondary">الحد الأدنى {formatMoney(plan.minimum, plan.currency)}</Typography.Text>
          <Typography.Text type="secondary">المتاجر · {plan.storeIds.map(id =>
            result.value.stores.find(store => store.id === id)?.name ?? `#${id}`).join('، ')}</Typography.Text>
        </Space>) : <Typography.Text type="secondary">لا توجد خطط منشورة.</Typography.Text>}
        <OwnerLink to={operatorDestination('delivery-subscriptions')}>فتح إدارة اشتراكات التوصيل</OwnerLink>
      </>}
    </Space>
  </Card>;
}

function VehicleReference({service, label, client, session, refresh, onUnauthorized, onForbidden}:
  Props & {service: VehicleServicePolicyService; label: string; refresh: number}) {
  const {handle} = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const read = useMemo(() => () => client.operatorVehicleServicePolicy(session, service), [client, session, service]);
  const result = usePolicyReadback(read, refresh, handle);
  const policy = result.state === 'ready' ? result.value.policy : null;
  return <Card title={`شروط المركبات · ${label}`} extra={<Tag>الأسطول</Tag>}>
    <Space orientation="vertical" size="middle" style={{width: '100%'}}>
      <Typography.Text type="secondary">نطاق القاعدة · أهلية المركبات والوثائق للخدمة.</Typography.Text>
      {result.state !== 'ready' ? <ReadState state={result.state}/> : <>
        <Typography.Text>{result.value.version ? `الإصدار ${result.value.version}` : 'لا يوجد إصدار منشور'}</Typography.Text>
        {result.value.publishedAt ? <Typography.Text type="secondary">
          نُشر في {formatProductDateTime(result.value.publishedAt)}
        </Typography.Text> : null}
        {policy ? <>
          <Typography.Text>المركبات المسموحة · {policy.vehicleTypes.length ? policy.vehicleTypes.map(type =>
            <Tag key={type}>{vehicles.find(option => option.value === type)?.label}</Tag>) : 'لا توجد مركبات مسموحة'}</Typography.Text>
          {service === 'ride' ? classes.map(rideClass => {
            const allowed = allowedRideClassVehicles(policy, rideClass.value);
            return <Typography.Text key={rideClass.value}>فئة {rideClass.label} · {allowed.length
              ? allowed.map(type => <Tag key={type}>{vehicles.find(option => option.value === type)?.label}</Tag>)
              : 'لا توجد مركبات مسموحة'}</Typography.Text>;
          }) : null}
          <Typography.Text>الوثائق · {policy.documents.length
            ? policy.documents.map(doc => <Tag key={doc.type}>
                {documents.find(option => option.value === doc.type)?.label} · {expiryOptions.find(option => option.value === doc.expiry)?.label}
              </Tag>)
            : 'لا توجد وثائق مطلوبة في هذا الإصدار'}</Typography.Text>
          <Typography.Text type="secondary">المنطقة الزمنية · {policy.timeZone}</Typography.Text>
        </> : null}
        <OwnerLink to={`${operatorDestination('fleet')}?policyService=${service}`}>فتح شروط المركبات في الأسطول</OwnerLink>
      </>}
    </Space>
  </Card>;
}

function CaptainPayReference({client, session, refresh, onUnauthorized, onForbidden}: Props & {refresh: number}) {
  const {handle} = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const read = useMemo(() => () => client.captainPayPolicies(session), [client, session]);
  const result = usePolicyReadback(read, refresh, handle);
  const latest = result.state === 'ready' ? latestPoliciesByCurrency(result.value) : [];
  return <Card title="أجر الكابتن" extra={<Tag>المالية</Tag>}>
    <Space orientation="vertical" size="middle" style={{width: '100%'}}>
      <Typography.Text type="secondary">نطاق القاعدة · سياسة الأجر الممولة من المنصة.</Typography.Text>
      {result.state !== 'ready' ? <ReadState state={result.state}/> : <>
        {latest.length ? latest.map(policy => <Space key={policy.currency} orientation="vertical" size="small">
          <Typography.Text>{formatMoney(policy.amountMinor, policy.currency)} · الإصدار {policy.version}</Typography.Text>
          <Typography.Text type="secondary">اعتُمد في {formatProductDateTime(policy.approvedAt)}</Typography.Text>
        </Space>) : <Typography.Text type="secondary">لا توجد سياسة أجر معتمدة.</Typography.Text>}
        {result.value.length ? <Collapse size="small" items={[{
          key:'history', label:'أحدث إصدارات الأجر', children:<Space orientation="vertical" size="small">
            {[...result.value].sort((a,b) => b.version-a.version).slice(0,5).map(policy =>
              <Typography.Text key={policy.version}>الإصدار {policy.version} · {formatMoney(policy.amountMinor, policy.currency)} · {formatProductDateTime(policy.approvedAt)}</Typography.Text>)}
          </Space>,
        }]}/> : null}
        <OwnerLink to={operatorDestination('captain-pay')}>فتح إدارة أجور الكباتن وسجل السياسات</OwnerLink>
      </>}
    </Space>
  </Card>;
}

export function PolicyCenterPanel(props: Props) {
  const [refresh, setRefresh] = useState(0);
  if (!props.active) return null;
  return <Space orientation="vertical" size="large" style={{width: '100%'}}>
    <div className="operator-overview-toolbar" style={{marginBottom: 0}}>
      <Typography.Text type="secondary">راجع القواعد السارية ونطاقها، وافتح القسم المسؤول لإدارتها.</Typography.Text>
      <Button icon={<OperatorIcon name="refresh" size={17}/>} onClick={() => setRefresh(n => n + 1)}>تحديث السياسات</Button>
    </div>
    <Typography.Text type="secondary">تظهر معلومات السريان وسجل التعديلات عند إتاحتها من القسم المسؤول.</Typography.Text>
    <Row gutter={[16, 16]}>
      <Col xs={24} xl={12}><AppearanceReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}><Card title="دفعات التسوق العالمي" extra={<Tag>المالية</Tag>}>
        <OwnerLink to={operatorDestination('ledger')}>فتح سياسة الدفعات في دفتر الأستاذ</OwnerLink>
      </Card></Col>
      <Col xs={24} xl={12}><CommissionReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}><SyntheticDeliveryFundingReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}><DeliveryFundingReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}><SyntheticDeliveryPlansReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}><ParcelReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}><OrderAttentionReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}><StoreStaffReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}><DeliveryThresholdReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}><OrderCancellationReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}><CaptainPayReference {...props} refresh={refresh}/></Col>
      {vehicleServices.map(service => <Col key={service} xs={24} xl={12}>
        <VehicleReference {...props} service={service} label={vehicleServiceLabels[service]} refresh={refresh}/>
      </Col>)}
      <Col xs={24} xl={12}>
        <Card title="إعدادات الإسناد والمناوبات والتتبع وأهلية الانضمام" extra={<Tag>التوصيل</Tag>}>
          <Space orientation="vertical" size="small" style={{width: '100%'}}>
            <Typography.Text type="secondary">نطاق القاعدة · مراجعة أهلية انضمام الكباتن، المناوبات، استبعاد المواقع المتقادمة، وتوسيع نطاق البحث.</Typography.Text>
            <OwnerLink to={operatorDestination('captains')}>فتح إدارة الكباتن والمناوبات</OwnerLink>
            <OwnerLink to={operatorDestination('captains', undefined, undefined, undefined, 'joining')}>مراجعة طلبات انضمام الكباتن</OwnerLink>
            <OwnerLink to={operatorDestination('dispatch-monitor')}>فتح مراقبة الإسناد وتوسيع النطاق</OwnerLink>
          </Space>
        </Card>
      </Col>
      <Col xs={24} xl={12}><CampaignBudgetReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}><AccountingPeriodsReference {...props} refresh={refresh}/></Col>
      <Col xs={24} xl={12}>
        <Card title="مراجعة اعتراضات الكباتن" extra={<Tag>الدعم</Tag>}>
          <Space orientation="vertical" size="small" style={{width: '100%'}}>
            <Typography.Text type="secondary">نطاق القاعدة · حفظ القرار الأصلي ومراجعة اعتراضات التقييمات والقرارات.</Typography.Text>
            <OwnerLink to={operatorDestination('support',undefined,undefined,undefined,'captain-appeals')}>فتح مراجعة اعتراضات الكباتن</OwnerLink>
          </Space>
        </Card>
      </Col>
    </Row>
  </Space>;
}
