import {QuantityOfferFields} from './QuantityOfferFields';
import {couponLimitLabel,discountLabel} from './coupon-display';
import {couponDateAfter,couponDateInstant,couponScheduleLabel,couponScheduleState} from './coupon-schedule';
import {DraftCouponExperience} from './DraftCouponExperience';
import {CouponExperience} from './CouponExperience';
import {CouponScheduleEditor} from './CouponScheduleEditor';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {merchantRequestId,supportsMerchantRequestId} from '../../commands/request-id';
import Feather from '@expo/vector-icons/Feather';
import {
  ServiceError,
  formatMoney,
  parseIntegerInput,
  type CreateStoreCouponInput,
  type Session,
  type StoreCoupon,
  type productClient,
} from '@bthwani/api-client';
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  EmptyState,
  Field,
  ItemTitle,
  Row,
  SectionTitle,
  SkeletonCard,
  Stack,
  Title,
} from '@bthwani/ui/components';
import { useDesignTheme } from '@bthwani/ui/theme';

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  storeId: number;
  disabled?: boolean;
  active?: boolean;
};

// A command can finish after its view unmounts. Notify only a currently
// mounted view for the same authenticated client, session and Store. That
// view performs its own authorized read; command data never crosses views.
type CouponView = {session: Session; storeId: number; refresh: () => void};
const couponViews = new WeakMap<Props['client'], Set<CouponView>>();
function refreshCouponViews(client: Props['client'], session: Session, storeId: number) {
  for (const view of couponViews.get(client) ?? []) {
    if (view.session === session && view.storeId === storeId) view.refresh();
  }
}

export function CouponsPanel({ client, session, storeId, disabled = false, active = true }: Props) {
  const theme = useDesignTheme();
  const [draftPreview,setDraftPreview]=useState<CreateStoreCouponInput|null>(null);
  const [previewCoupon,setPreviewCoupon]=useState<StoreCoupon|null>(null);
  const [scheduleCoupon,setScheduleCoupon]=useState<StoreCoupon|null>(null);
  const [showCreate,setShowCreate]=useState(false);
  const [couponQuery,setCouponQuery]=useState('');
  const [couponFilter,setCouponFilter]=useState<'all'|'active'|'scheduled'|'stopped'|'expired'>('all');
  const scope = useMemo(() => ({client, session, storeId, active}), [client, session, storeId, active]);
  const scopeRef = useRef<typeof scope | null>(scope);
  scopeRef.current = scope;
  const [data, setData] = useState<{scope: typeof scope; rows: StoreCoupon[]} | null>(null);
  const rows = active && data?.scope === scope ? data.rows : null;
  const [loading, setLoading] = useState(true);
  const readGeneration = useRef(0);
  const pending = useRef<object | null>(null);
  const needsRefresh = useRef(false);
  const [saving, setSaving] = useState(false);
  const blocked = saving || disabled || loading || !rows;
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');

  const [firstOrderOnly,setFirstOrderOnly]=useState(false);
  const [recipientCode,setRecipientCode]=useState('');
  const creationRequest=useRef<{fingerprint:string;id:string}|null>(null);
  const [code, setCode] = useState('');
  const [title, setTitle] = useState('');
  const [discountType, setDiscountType] = useState<'percent_bps' | 'fixed_minor' | 'buy_x_get_y'>('percent_bps');
  const [quantityOffer,setQuantityOffer]=useState({buyQuantity:1,rewardQuantity:1,qualifyingItemIds:[] as number[],rewardItemIds:[] as number[]});
  const [valueInput, setValueInput] = useState('');
  const [currency, setCurrency] = useState('YER');
  const [minSubtotalInput, setMinSubtotalInput] = useState('0');
  const [maxRedemptionsInput, setMaxRedemptionsInput] = useState('');
  const [scheduleOpen,setScheduleOpen]=useState(false);
  const [startDay,setStartDay]=useState(''),[endDay,setEndDay]=useState('');
  const [now,setNow]=useState(Date.now);

  const resetForm = useCallback(() => {
    setFirstOrderOnly(false);
    setDiscountType('percent_bps');
    setQuantityOffer({buyQuantity:1,rewardQuantity:1,qualifyingItemIds:[],rewardItemIds:[]});
    setRecipientCode('');
    creationRequest.current=null;
    setCode('');
    setTitle('');
    setValueInput('');
    setMinSubtotalInput('0');
    setMaxRedemptionsInput('');
    setStartDay('');setEndDay('');setScheduleOpen(false);
  }, []);

  useEffect(() => {
    if (!active) return;
    setNow(Date.now());
    const timer = setInterval(() => setNow(Date.now()), 30_000);
    return () => clearInterval(timer);
  }, [active]);

  const current = useCallback((generation: number) =>
    scope.active && scopeRef.current === scope && readGeneration.current === generation, [scope]);

  const load = useCallback(async () => {
    if (!scope.active || scopeRef.current !== scope) return;
    const generation = ++readGeneration.current;
    setData(null);
    setDraftPreview(null);
    setPreviewCoupon(null);
    setScheduleCoupon(null);
    setLoading(true);
    setError('');
    setNotice('');
    try {
      const data = await client.storeCoupons(session, storeId);
      if (!current(generation)) return;
      setData({scope, rows: data});
    } catch {
      if (!current(generation)) return;
      setError('تعذّر تحميل كوبونات المتجر.');
    } finally {
      if (current(generation)) setLoading(false);
    }
  }, [client, session, storeId, scope, current]);
  useEffect(() => {
    scopeRef.current = scope;
    pending.current = null;
    needsRefresh.current = false;
    setSaving(false);
    setData(null);
    setDraftPreview(null);
    setPreviewCoupon(null);
    setScheduleCoupon(null);
    resetForm();
    setError('');
    setNotice('');
    setLoading(active);
    if (active) void load();
    return () => {
      readGeneration.current++;
      if (scopeRef.current === scope) scopeRef.current = null;
    };
  }, [active, load, scope, resetForm]);

  useEffect(() => {
    if (!active) return;
    const views = couponViews.get(client) ?? new Set<CouponView>();
    couponViews.set(client, views);
    const view = {session, storeId, refresh: () => {
      if (scopeRef.current !== scope) return;
      if (pending.current) needsRefresh.current = true;
      else void load();
    }};
    views.add(view);
    return () => { views.delete(view); };
  }, [active, client, session, storeId, scope, load]);

  function instant(value: string | null | undefined) { return value ? Date.parse(value) : null; }

  type Mutation = {
    action: () => Promise<StoreCoupon>;
    matches: (items: StoreCoupon[]) => boolean;
    success: (item: StoreCoupon) => string;
    recovered: string;
    conflict: string;
    requiresResponse?: boolean;
    onConfirmed?: () => void;
  };

  // Every command is checked by Promotions. A response can be lost after a
  // commit, so use a fresh authorized read before displaying its result.
  async function mutate(command: Mutation): Promise<boolean> {
    if (blocked || !scope.active || scopeRef.current !== scope || pending.current) return false;
    const token = {};
    pending.current = token;
    const generation = ++readGeneration.current;
    setSaving(true);
    setError('');
    setNotice('');
    let failure: unknown;
    let failed = false;
    let result: StoreCoupon | undefined;
    try {
      try {
        result = await command.action();
      } catch (error) {
        failed = true;
        failure = error;
      }
      if (!current(generation)) { refreshCouponViews(client, session, storeId); return false; }
      if (failed && failure instanceof ServiceError && [401, 403, 404].includes(failure.status)) {
        setData(null);
      }
      let items: StoreCoupon[];
      try {
        items = await client.storeCoupons(session, storeId);
      } catch {
        if (current(generation)) {
          setData(null);
          setDraftPreview(null);
          setPreviewCoupon(null);
          setScheduleCoupon(null);
          setError('تعذّر تأكيد التغيير أو تحميل الكوبونات. حدّث القائمة قبل إعادة المحاولة.');
        }
        return false;
      }
      if (!current(generation)) { refreshCouponViews(client, session, storeId); return false; }
      setData({scope, rows: items});
      const matched = command.matches(items);
      if (failed && failure instanceof ServiceError && failure.status < 500) {
        setError(failure.status === 409 ? command.conflict : 'تعذّر تنفيذ التغيير. راجع الحالة الحالية.');
        return false;
      }
      if (failed && command.requiresResponse) {
        setError('تعذّر تأكيد الإنشاء. أعد المحاولة دون تغيير البيانات لاستعادة الطلب نفسه.');
        return false;
      }
      if (!matched) {
        setError('تعذّر تأكيد التغيير. راجع الحالة الحالية قبل إعادة المحاولة.');
        return false;
      }
      if (failed) setNotice(command.recovered);
      else if (result) setNotice(command.success(result));
      command.onConfirmed?.();
      return true;
    } finally {
      if (pending.current === token) {
        pending.current = null;
        if (current(generation)) {
          setSaving(false);
          if (needsRefresh.current) { needsRefresh.current = false; void load(); }
        }
      }
    }
  }

  const parsedValue = parseIntegerInput(valueInput, 1, discountType !== 'fixed_minor' ? 100 : Number.MAX_SAFE_INTEGER);
  const parsedMin = parseIntegerInput(minSubtotalInput || '0', 0, Number.MAX_SAFE_INTEGER);
  const parsedMax = maxRedemptionsInput.trim()
      ? parseIntegerInput(maxRedemptionsInput, 1, 1000000)
      : null;

  const normCurrency = currency.trim().toUpperCase();
  const fixedCurrency = discountType==='fixed_minor' && /^[A-Z]{3}$/.test(normCurrency) ? normCurrency : null;
  async function handleCreate(preview=false) {
    if (blocked || pending.current) return;
    setError('');
    setNotice('');
    const normCode = code.trim().toUpperCase();
    const normTitle = title.trim();
    if (!/^[A-Z0-9_-]{3,32}$/.test(normCode)) {
      setError('أدخل رمز كوبون من 3 إلى 32 حرفًا إنجليزيًا أو رقمًا.');
      return;
    }
    if (!normTitle) {
      setError('أدخل عنوانًا واضحًا للكوبون.');
      return;
    }
    if (parsedValue === null) {
      setError(discountType === 'percent_bps' ? 'أدخل نسبة خصم من 1 إلى 100.' : 'أدخل قيمة خصم صحيحة.');
      return;
    }
    if(discountType==='buy_x_get_y'&&(!quantityOffer.buyQuantity||!quantityOffer.rewardQuantity||
      !quantityOffer.qualifyingItemIds.length||!quantityOffer.rewardItemIds.length)){
      setError('حدد عدد الوحدات وأصناف الشراء والمكافأة.');return;
    }
    if (parsedMin === null) {
      setError('الحد الأدنى للطلب غير صالح.');
      return;
    }
    if (maxRedemptionsInput.trim() && parsedMax === null) {
      setError('الحد الأقصى للاستخدام غير صالح.');
      return;
    }

    if (discountType === 'fixed_minor' && !fixedCurrency) {
      setError('أدخل رمز عملة من 3 أحرف كبيرة مثل YER.');
      return;
    }

    const startsAt=startDay?couponDateInstant(startDay):null;
    const expiresAt=endDay?couponDateInstant(endDay):null;
    if((startDay&&!startsAt)||(endDay&&!expiresAt)||(startsAt&&expiresAt&&startsAt>=expiresAt)||
       (expiresAt&&Date.parse(expiresAt)<=Date.now())){
      setError('راجع تواريخ العرض. يجب أن ينتهي بعد البداية وفي وقت لاحق.');
      return;
    }
    const input:CreateStoreCouponInput={
      code: normCode, title: normTitle, discountType,
      discountValue: discountType !== 'fixed_minor' ? parsedValue * 100 : parsedValue,
      ...(discountType==='buy_x_get_y'?{quantityOffer}:{}),
      currency: discountType === 'fixed_minor' ? normCurrency : null,
      minSubtotalMinor: parsedMin, maxRedemptions: parsedMax, active: true, startsAt, expiresAt, firstOrderOnly,
    };
    const recipient=recipientCode.trim();
    if(recipient&&!/^[a-f0-9]{64}$/.test(recipient)){
      setError('أدخل رمز المستفيد الكامل الذي شاركه العميل.');
      return;
    }
    if (preview) { if(discountType!=='buy_x_get_y')setDraftPreview(input); return; }
    if(recipient){
      if(!supportsMerchantRequestId()){setError('تعذّر إنشاء معرّف آمن للطلب على هذا المتصفح.');return;}
      const fingerprint=JSON.stringify([storeId,input,recipient]);
      if(creationRequest.current?.fingerprint!==fingerprint)
        creationRequest.current={fingerprint,id:merchantRequestId()};
      input.recipientCode=recipient;
      input.requestId=creationRequest.current.id;
    }
    await mutate({
      action: () => client.createStoreCoupon(session, storeId, input),
      requiresResponse: !!recipient,
      matches: items => items.some(c => c.code === input.code && c.title === input.title && c.active &&
        c.discountType === input.discountType && c.discountValue === input.discountValue &&
        c.currency === input.currency && c.minSubtotalMinor === input.minSubtotalMinor &&
        c.maxRedemptions === input.maxRedemptions && c.firstOrderOnly===firstOrderOnly &&
        c.customerBound===!!recipient && instant(c.startsAt) === instant(startsAt) &&
        instant(c.expiresAt) === instant(expiresAt)),
      success: c => `تم إنشاء الكوبون ${c.code} بنجاح.`,
      recovered: `وجدنا الكوبون ${input.code} بالبيانات نفسها. لم نرسل طلب إنشاء آخر.`,
      conflict: recipient?'تعذّر ربط القسيمة. تحقق من رمز الكوبون واطلب رمز مستفيد جديدًا إذا انتهت صلاحيته.':
        'يوجد كوبون بهذا الرمز مسبقًا في هذا المتجر.',
      onConfirmed: resetForm,
    });
  }

  function toggleState(coupon: StoreCoupon) {
    return mutate({
      action: () => client.setStoreCouponState(session, storeId, coupon.id, {
        revision: coupon.revision, active: !coupon.active,
      }),
      matches: items => items.some(c => c.id === coupon.id && c.revision > coupon.revision && c.active === !coupon.active),
      success: c => c.active ? `تم تفعيل الكوبون ${c.code}.` : `تم إيقاف الكوبون ${c.code}.`,
      recovered: 'تمت قراءة حالة الكوبون الحالية. لم نرسل طلب تغيير آخر.',
      conflict: 'تغيّرت حالة الكوبون. تم تحديث القائمة.',
    });
  }

  function saveSchedule(coupon: StoreCoupon, startsAt: string | null, expiresAt: string | null) {
    return mutate({
      action: () => client.setStoreCouponSchedule(session, storeId, coupon.id, {
        revision: coupon.revision, startsAt, expiresAt,
      }),
      matches: items => items.some(c => c.id === coupon.id && c.revision > coupon.revision &&
        instant(c.startsAt) === instant(startsAt) && instant(c.expiresAt) === instant(expiresAt)),
      success: () => 'تم تعديل موعد الكوبون.',
      recovered: 'تمت قراءة موعد الكوبون الحالي. لم نرسل طلب تعديل آخر.',
      conflict: 'تعذّر تعديل الموعد. قد يكون الكوبون استُخدم أو تغيّر. راجع حالته.',
    });
  }

  return (
    <Stack gap="lg" testID="merchant-coupons-panel">
      {rows&&draftPreview?<DraftCouponExperience client={client} session={session} storeId={storeId} coupon={draftPreview} onClose={()=>setDraftPreview(null)}/>:null}
      {rows&&previewCoupon?<CouponExperience client={client} storeId={storeId} coupon={previewCoupon} onClose={()=>setPreviewCoupon(null)}/>:null}
      <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
        <Stack gap="xxs" flex={1}>
          <Title>العروض والكوبونات</Title>
          <Body size="caption" color="muted">إدارة كوبونات الخصم الممولة من المتجر بدون تكديس تلقائي.</Body>
        </Stack>
        <Button compact variant={showCreate?'secondary':'primary'} expanded={showCreate} onPress={()=>setShowCreate(v=>!v)}>
          {showCreate?'إغلاق النموذج':'+ كوبون جديد'}
        </Button>
      </Row>
      {notice ? <Banner tone="success">{notice}</Banner> : null}
      {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}

      {showCreate ? <Card padding="lg" gap="md">
        <SectionTitle>إنشاء كوبون جديد</SectionTitle>
        {rows ? <>
        <Row gap="sm" flexWrap="wrap">
          <Button
            compact
            selected={discountType === 'percent_bps'}
            variant={discountType === 'percent_bps' ? 'tonal' : 'secondary'}
            disabled={blocked}
            onPress={() => setDiscountType('percent_bps')}
          >
            نسبة مئوية (%)
          </Button>
          <Button
            compact
            selected={discountType === 'fixed_minor'}
            variant={discountType === 'fixed_minor' ? 'tonal' : 'secondary'}
            disabled={blocked}
            onPress={() => setDiscountType('fixed_minor')}
          >
            مبلغ ثابت
          </Button>
          <Button compact selected={discountType==='buy_x_get_y'} variant={discountType==='buy_x_get_y'?'tonal':'secondary'}
           disabled={blocked} onPress={()=>setDiscountType('buy_x_get_y')}>اشترِ واحصل على مكافأة</Button>
        </Row>
        <Field label="رمز الكوبون" placeholder="مثال: SAVE10" value={code} onChangeText={setCode} autoCapitalize="characters" maxLength={32} disabled={blocked} />
        <Field label="رمز المستفيد من العميل (اختياري)" value={recipientCode} onChangeText={setRecipientCode}
          autoCapitalize="none" maxLength={64} disabled={blocked}/>
        {recipientCode?<Body color="muted">يُربط الكوبون بهذا العميل وحده ولا يمكن نشره كحملة عامة. الرمز صالح لمدة 15 دقيقة ولمرة واحدة.</Body>:null}
        <Field label="عنوان العرض" placeholder="خصم ترحيبي للعملاء" value={title} onChangeText={setTitle} maxLength={80} disabled={blocked} />
        <Row gap="sm" flexWrap="wrap">
          <Field
            flex={1}
            minWidth={140}
            label={discountType === 'fixed_minor' ? 'قيمة الخصم (بالوحدة الصغرى)' : 'نسبة خصم المكافأة (%)'}
            placeholder={discountType === 'fixed_minor' ? '500' : '100'}
            keyboardType="numeric"
            value={valueInput}
            onChangeText={setValueInput}
            disabled={blocked}
          />
          {discountType === 'fixed_minor' ? (
            <Field flex={1} minWidth={120} label="العملة" placeholder="YER" maxLength={3} value={currency} onChangeText={setCurrency} disabled={blocked} />
          ) : null}
        </Row>
        {discountType==='buy_x_get_y'?<QuantityOfferFields client={client} session={session} storeId={storeId}
         value={quantityOffer} onChange={setQuantityOffer} disabled={blocked}/>:null}
        <Row gap="sm" flexWrap="wrap">
          <Field flex={1} minWidth={140} label="الحد الأدنى للطلب" keyboardType="numeric" value={minSubtotalInput} onChangeText={setMinSubtotalInput} disabled={blocked} />
          <Field flex={1} minWidth={140} label="حد الاستخدام (اختياري)" placeholder="غير محدود" keyboardType="numeric" value={maxRedemptionsInput} onChangeText={setMaxRedemptionsInput} disabled={blocked} />
        </Row>
        {parsedValue!==null&&(fixedCurrency||discountType!=='fixed_minor')&&(!maxRedemptionsInput.trim()||parsedMax!==null)?<Stack gap="xs">
          <Body>يتحمل المتجر {fixedCurrency?formatMoney(parsedValue,fixedCurrency):parsedValue+'٪'} لكل استخدام مؤهل · {parsedMax==null?'الاستخدام غير محدود':`حتى ${parsedMax} استخدام`}</Body>
          <Body color="muted">{couponLimitLabel(parsedValue,fixedCurrency,parsedMax)}</Body>
          {parsedMin!==null&&parsedMin>0?<Body color="muted">الحد الأدنى {fixedCurrency?formatMoney(parsedMin,fixedCurrency):`${parsedMin} وحدة صغرى من عملة الطلب`}</Body>:null}
        </Stack>:null}
        <Button variant={firstOrderOnly?'tonal':'secondary'} selected={firstOrderOnly} disabled={blocked}
          onPress={()=>setFirstOrderOnly(v=>!v)}>{firstOrderOnly?'✓ ':''}أول طلب من المتجر فقط</Button>
        {firstOrderOnly?<Body color="muted">يتحقق النظام من مشتريات العميل لدى هذا المتجر عند التأكيد.</Body>:null}
        <Button variant="ghost" expanded={scheduleOpen} disabled={blocked} onPress={()=>setScheduleOpen(v=>!v)}>جدولة الكوبون اختياريًا</Button>
        {!scheduleOpen&&(startDay||endDay)?<Body size="caption" color="muted">
          {startDay?'البدء '+startDay:'البدء الآن'} · {endDay?'التوقف '+endDay:'دون موعد توقف'} · بتوقيت اليمن
        </Body>:null}
        {scheduleOpen?<Stack gap="sm">
          <Body size="caption" color="muted">التواريخ بتوقيت اليمن. يبدأ ويتوقف العرض عند بداية اليوم المحدد.</Body>
          <Field label="تاريخ بدء الكوبون" placeholder="YYYY-MM-DD" value={startDay} onChangeText={setStartDay} maxLength={10} disabled={blocked}/>
          <Row gap="xs" flexWrap="wrap">
            <Button compact variant="secondary" disabled={blocked} onPress={()=>setStartDay('')}>البدء الآن</Button>
            <Button compact variant="secondary" disabled={blocked} onPress={()=>setStartDay(couponDateAfter(1)??'')}>البدء غدًا</Button>
          </Row>
          <Field label="تاريخ توقف الكوبون" placeholder="YYYY-MM-DD" value={endDay} onChangeText={setEndDay} maxLength={10} disabled={blocked}/>
          <Row gap="xs" flexWrap="wrap">
            <Button compact variant="secondary" disabled={blocked} onPress={()=>setEndDay('')}>دون موعد توقف</Button>
            <Button compact variant="secondary" disabled={blocked||!!startDay&&!couponDateInstant(startDay)} onPress={()=>setEndDay(couponDateAfter(7,startDay||undefined)??'')}>التوقف بعد أسبوع</Button>
          </Row>
        </Stack>:null}
        {discountType!=='buy_x_get_y'?<Button variant="secondary" disabled={blocked} onPress={() => void handleCreate(true)}>معاينة أثر الكوبون</Button>:
         <Body color="muted">يُطبّق الخصم على أرخص وحدات المكافأة المؤهلة بعد احتساب وحدات الشراء. تُعرض النتيجة للعميل قبل التأكيد.</Body>}
        <Button variant="primary" disabled={blocked} onPress={() => void handleCreate()}>
          إنشاء الكوبون
        </Button>
        </> : null}
      </Card> : null}

      <Card padding="lg" gap="md">
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <SectionTitle>كوبونات المتجر</SectionTitle>
          <Button compact variant="ghost" disabled={loading || saving} onPress={() => void load()}>تحديث الكوبونات</Button>
        </Row>
        {loading && !rows ? (
          <Stack gap="sm">
            <Body role="status" color="muted">جارٍ تحميل الكوبونات…</Body>
            <SkeletonCard lines={2} />
          </Stack>
        ) : !rows ? (
          <Body role="status" color="muted">حدّث الكوبونات للتحقق من إمكانية الوصول قبل التعديل.</Body>
        ) : rows.length === 0 ? (
          <EmptyState
            icon={<Feather name="tag" size={24} color={theme.accent} />}
            role="status"
            title="لا توجد كوبونات لهذا المتجر بعد."
            description="أنشئ أول كوبون خصم من النموذج أعلاه."
          />
        ) : (() => {
          const counts={all:rows.length,active:0,scheduled:0,stopped:0,expired:0};
          for(const c of rows)counts[couponScheduleState(c,now)]++;
          const q=couponQuery.trim().toLowerCase();
          const visible=rows.filter(c=>{
            if(couponFilter!=='all'&&couponScheduleState(c,now)!==couponFilter)return false;
            return !q||c.code.toLowerCase().includes(q)||c.title.toLowerCase().includes(q);
          });
          return <Stack gap="md">
            <Field label="البحث في الكوبونات" aria-label="البحث في الكوبونات" placeholder="ابحث برمز أو عنوان الكوبون" value={couponQuery} onChangeText={setCouponQuery}/>
            <Row testID="merchant-coupon-filters" gap="xs" flexWrap="wrap">
              {([['all','الكل'],['active','نشط'],['scheduled','مجدول'],['stopped','متوقف'],['expired','منتهٍ']] as const).map(([key,label])=>
                <Button key={key} compact selected={couponFilter===key} variant={couponFilter===key?'tonal':'secondary'}
                  onPress={()=>setCouponFilter(key)}>{`${label} (${counts[key]})`}</Button>)}
            </Row>
            {visible.length===0?<EmptyState icon={<Feather name="search" size={24} color={theme.accent}/>} role="status"
              title="لا توجد كوبونات مطابقة."
              action={<Button compact variant="ghost" onPress={()=>{setCouponQuery('');setCouponFilter('all')}}>مسح التصفية</Button>}/>:
            visible.map(coupon => (
            <Card key={coupon.id} gap="xs" padding="md" testID={'merchant-coupon-'+coupon.code}>
              <Row alignItems="center" justifyContent="space-between" flexWrap="wrap" gap="sm">
                <Row alignItems="center" gap="xs" flexWrap="wrap">
                  <ItemTitle>{coupon.code}</ItemTitle>
                  <Badge tone={couponScheduleState(coupon,now)==='active'?'success':'neutral'}>
                    {{active:'نشط',stopped:'متوقف',scheduled:'مجدول',expired:'منتهٍ'}[couponScheduleState(coupon,now)]}
                  </Badge>
                  <Badge tone="accent">{discountLabel(coupon)}</Badge>
                </Row>
                {coupon.fundingSource==='merchant'?<Button compact variant={coupon.active ? 'ghost' : 'secondary'} disabled={blocked} onPress={() => void toggleState(coupon)}>
                  {coupon.active ? 'إيقاف' : 'تفعيل'}
                </Button>:null}
              </Row>
              <Body>{coupon.title}</Body>
              {coupon.firstOrderOnly?<Body color="muted">{coupon.fundingSource==='platform'?'أول طلب من المنصة فقط':'أول طلب من المتجر فقط'}</Body>:null}
              {coupon.customerBound?<Body color="muted">مخصص لعميل واحد</Body>:null}
              {coupon.startsAt?<Body size="caption">يبدأ {couponScheduleLabel(coupon.startsAt)}</Body>:null}
              {coupon.expiresAt?<Body size="caption">يتوقف {couponScheduleLabel(coupon.expiresAt)}</Body>:null}
              <Button compact variant="secondary" onPress={()=>setPreviewCoupon(coupon)}>تجربة الكوبون</Button>
              {coupon.fundingSource==='merchant'&&coupon.redeemedCount===0?<Button compact variant="ghost" disabled={blocked}
               onPress={()=>setScheduleCoupon(coupon)}>تعديل الموعد</Button>:null}
              {scheduleCoupon?.id===coupon.id?<CouponScheduleEditor key={coupon.id} coupon={coupon}
               onClose={()=>setScheduleCoupon(null)} onSave={saveSchedule}/>:null}
              <Body size="caption" color="muted">
                {coupon.fundingSource==='platform'?'تمويل المنصة':'تمويل التاجر'} · الاستخدام: {coupon.redeemedCount}
                {coupon.maxRedemptions !== null && coupon.maxRedemptions !== undefined ? ` / ${coupon.maxRedemptions}` : ''}
              </Body>
            </Card>
          ))}
          </Stack>;
        })()}
      </Card>
    </Stack>
  );
}
