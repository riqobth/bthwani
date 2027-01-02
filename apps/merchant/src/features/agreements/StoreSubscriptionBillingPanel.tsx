import {evaluateSubscriptionFeatureUsage, formatMoney} from '@bthwani/api-client';
import type {productClient, Session, StoreSubscriptionBilling, SubscriptionFeatureEntitlement} from '@bthwani/api-client';
import {Banner, Body, Button, Card, EmptyState, Row, SectionTitle, Stack} from '@bthwani/ui/components';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {useEffect, useState} from 'react';
import {AppState} from 'react-native';

const entitlementLabels = {
 active: 'فعّال', grace_period: 'فترة السماح', suspended: 'موقوف', cancelled: 'ملغى',
};
const invoiceLabels = {
 open: 'مفتوحة', past_due: 'متأخرة', paid: 'مدفوعة', void: 'ملغاة',
};

export function StoreSubscriptionBillingPanel({client, session, storeId, active}: {
 client: ReturnType<typeof productClient>; session: Session; storeId: number; active: boolean;
}) {
 const [rows, setRows] = useState<StoreSubscriptionBilling[]>([]);
 const [state, setState] = useState<'loading' | 'ready' | 'error' | 'denied'>('loading');
 const [hasMore, setHasMore] = useState(false);
 const [now, setNow] = useState(Date.now);
 const [request, setRequest] = useState<{before?: number}>({});
 const [featuresBySub, setFeaturesBySub] = useState<Record<number, SubscriptionFeatureEntitlement[] | 'loading' | 'error'>>({});
 const toggleFeatures = (subscriptionId: number) => {
  if (featuresBySub[subscriptionId] !== undefined) {
   setFeaturesBySub(prev => {const next = {...prev}; delete next[subscriptionId]; return next;});
   return;
  }
  setFeaturesBySub(prev => ({...prev, [subscriptionId]: 'loading'}));
  client.listSubscriptionFeatureEntitlements(session, subscriptionId).then(items => {
   setFeaturesBySub(prev => ({...prev, [subscriptionId]: items}));
  }).catch(() => {
   setFeaturesBySub(prev => ({...prev, [subscriptionId]: 'error'}));
  });
 };
 useEffect(() => {
  if (!active) {if (request.before !== undefined) setRequest({}); setRows([]); setHasMore(false); return;}
  let current = true;
  setState('loading');
  client.storeSubscriptionBilling(session, storeId, request.before).then(result => {
   if (!current) return;
   setRows(previous => request.before === undefined ? result : [...previous, ...result]);
   setNow(Date.now());
   setHasMore(result.length === 30);
   setState('ready');
  }).catch((error: unknown) => {
   if (!current) return;
   const denied = error instanceof Error && 'status' in error && (error.status === 401 || error.status === 403);
   if (denied) {setRows([]); setHasMore(false);}
   setState(denied ? 'denied' : 'error');
  });
  return () => {current = false;};
 }, [active, client, session, storeId, request]);
 useEffect(() => {
  if (!active) return;
  const subscription = AppState.addEventListener('change', next => {
   if (next === 'active') {setNow(Date.now()); setRequest({}); setRows([]);}
  });
  return () => subscription.remove();
 }, [active]);
 useEffect(() => {
  if (!active) return;
  const deadlines = rows.flatMap(row => row.entitlementState === 'grace_period' && row.entitlementActive && row.graceEndsAt
   ? [Date.parse(row.graceEndsAt)] : []).filter(deadline => deadline > now);
  if (!deadlines.length) return;
  const delay = Math.min(Math.min(...deadlines) - Date.now(), 2147483647);
  const timer = setTimeout(() => {
   const current = Date.now();
   setNow(current);
   if (current >= Math.min(...deadlines)) {setRows([]); setRequest({});}
  }, Math.max(0, delay));
  return () => clearTimeout(timer);
 }, [active, now, rows]);
 const refresh = () => {setRows([]); setRequest({});};
 const last = rows[rows.length - 1];
 return <Card padding="lg" gap="md">
  <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
   <Stack gap="xs" flex={1}>
    <SectionTitle>اشتراكات خدمات المتجر</SectionTitle>
    <Body color="muted">حالة الاستفادة من الخدمة مستقلة عن حالة الفاتورة.</Body>
   </Stack>
   <Button compact disabled={state === 'loading'} onPress={refresh}>تحديث الاشتراكات</Button>
  </Row>
  {state === 'loading' ? <Body color="muted">جارٍ تحميل الاشتراكات…</Body> : null}
  {state === 'error' ? <Stack gap="sm">
   <Banner tone="warning" role="alert">تعذر تحميل الاشتراكات. يمكنك إعادة المحاولة.</Banner>
   <Button compact onPress={() => setRequest({...request})}>إعادة المحاولة</Button>
  </Stack> : null}
  {state === 'denied' ? <Banner tone="warning" role="alert">لا تملك صلاحية عرض فواتير هذا المتجر.</Banner> : null}
  {state === 'ready' && rows.length === 0 ? <EmptyState title="لا توجد اشتراكات خدمات لهذا المتجر."/> : null}
  {rows.map(row => <Stack key={row.id} background="control" radius="control" padding="md" gap="sm">
   <SectionTitle>{row.planLabel}</SectionTitle>
   <Body>قيمة الاشتراك · {formatMoney(row.priceMinor, row.currency)}</Body>
   <Body>حالة الاشتراك · {entitlementLabels[row.entitlementState]}</Body>
   <Body color="muted">المهلة المعلنة · {row.gracePeriodDays} أيام</Body>
   <Body>الاستفادة من الخدمة · {row.entitlementActive && row.graceEndsAt && Date.parse(row.graceEndsAt) <= now ? 'تحتاج إلى تحديث الحالة' : row.entitlementActive ? 'متاحة' : 'غير متاحة'}</Body>
   {row.graceEndsAt ? <Body>نهاية فترة السماح · {formatProductDateTime(row.graceEndsAt)}</Body> : null}
   <Body color="muted">نهاية الفترة الحالية · {formatProductDateTime(row.currentPeriodEnd)}</Body>
   {row.invoice ? <Stack gap="xs">
    <Body emphasis="strong">الفاتورة #{row.invoice.id} · {invoiceLabels[row.invoice.state]}</Body>
    <Body>قيمة الفاتورة · {formatMoney(row.invoice.amountMinor, row.invoice.currency)}</Body>
    <Body color="muted">تاريخ الاستحقاق · {formatProductDateTime(row.invoice.dueAt)}</Body>
   </Stack> : <Body color="muted">لا توجد فاتورة معروضة لهذا الاشتراك.</Body>}
   <Stack gap="xs">
    <Button compact variant="secondary" expanded={featuresBySub[row.id] !== undefined} onPress={() => toggleFeatures(row.id)}>
     {featuresBySub[row.id] !== undefined ? 'إخفاء مزايا الباقة' : 'مزايا الباقة والاستخدام'}
    </Button>
    {featuresBySub[row.id] === 'loading' ? <Body size="caption" color="muted">جارٍ تحميل المزايا…</Body> :
     featuresBySub[row.id] === 'error' ? <Body size="caption" color="warning">تعذّر تحميل مزايا الباقة.</Body> :
     Array.isArray(featuresBySub[row.id]) && (featuresBySub[row.id] as SubscriptionFeatureEntitlement[]).length === 0 ?
      <Body size="caption" color="muted">لا توجد مزايا مخصصة مسجلة لهذه الباقة.</Body> :
     Array.isArray(featuresBySub[row.id]) ? (featuresBySub[row.id] as SubscriptionFeatureEntitlement[]).map(f => {
      const ev = evaluateSubscriptionFeatureUsage(f);
      const kindLabel = f.kind === 'metered' ? 'بالاستخدام' : f.kind === 'capacity' ? 'سعة متزامنة' : 'تفعيل';
      return <Stack key={f.featureCode} gap="xs" padding="sm" background="surface" radius="control" borderWidth={1} borderColor="border">
       <Body emphasis="strong">{f.featureCode} · {kindLabel} · {f.available ? 'متاحة' : 'غير متاحة'}</Body>
       {f.kind !== 'toggle' ? <Body size="caption" color="muted">
        الاستخدام {f.usedCount}{f.freeQuota !== null ? ` من ${f.freeQuota}` : ''}{ev.remaining !== null ? ` · المتبقي ${ev.remaining}` : ''}
       </Body> : null}
       {ev.projectedOverageMinor !== null && ev.projectedOverageCurrency && ev.projectedOverageMinor > 0n ?
        <Body size="caption" color="warning">تجاوز متوقع: {formatMoney(ev.projectedOverageMinor, ev.projectedOverageCurrency)}</Body> : null}
      </Stack>;
     }) : null}
   </Stack>
  </Stack>)}
  {state === 'ready' && last && hasMore ?
   <Button onPress={() => setRequest({before: last.id})}>عرض اشتراكات أقدم</Button> : null}
 </Card>;
}
