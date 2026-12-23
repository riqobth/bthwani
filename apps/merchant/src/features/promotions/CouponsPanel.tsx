import {discountLabel} from './coupon-display';
import {couponDateAfter,couponDateInstant,couponScheduleLabel,couponScheduleState} from './coupon-schedule';
import {DraftCouponExperience} from './DraftCouponExperience';
import {CouponExperience} from './CouponExperience';
import {CouponScheduleEditor} from './CouponScheduleEditor';
import { useCallback, useEffect, useRef, useState } from 'react';
import Feather from '@expo/vector-icons/Feather';
import {
  ServiceError,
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
} from '@bthwani/ui-expo/components';
import { useDesignTheme } from '@bthwani/ui-expo/theme';

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  storeId: number;
  disabled?: boolean;
  active?: boolean;
};

export function CouponsPanel({ client, session, storeId, disabled = false, active = true }: Props) {
  const theme = useDesignTheme();
  const [draftPreview,setDraftPreview]=useState<CreateStoreCouponInput|null>(null);
  const [previewCoupon,setPreviewCoupon]=useState<StoreCoupon|null>(null);
  const [scheduleCoupon,setScheduleCoupon]=useState<StoreCoupon|null>(null);
  const [rows, setRows] = useState<StoreCoupon[] | null>(null);
  const [loading, setLoading] = useState(true);
  const activeRef = useRef(active);
  activeRef.current = active;
  const readGeneration = useRef(0);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');

  const [code, setCode] = useState('');
  const [title, setTitle] = useState('');
  const [discountType, setDiscountType] = useState<'percent_bps' | 'fixed_minor'>('percent_bps');
  const [valueInput, setValueInput] = useState('');
  const [currency, setCurrency] = useState('YER');
  const [minSubtotalInput, setMinSubtotalInput] = useState('0');
  const [maxRedemptionsInput, setMaxRedemptionsInput] = useState('');
  const [scheduleOpen,setScheduleOpen]=useState(false);
  const [startDay,setStartDay]=useState(''),[endDay,setEndDay]=useState('');
  const [now,setNow]=useState(Date.now);

  useEffect(() => {
    if (!active) return;
    setNow(Date.now());
    const timer = setInterval(() => setNow(Date.now()), 30_000);
    return () => clearInterval(timer);
  }, [active]);

  const load = useCallback(async (message = '') => {
    if (!activeRef.current) return;
    const generation = ++readGeneration.current;
    setLoading(true);
    setError('');
    try {
      const data = await client.storeCoupons(session, storeId);
      if (generation !== readGeneration.current || !activeRef.current) return;
      setRows(data);
      setError(message);
    } catch {
      if (generation !== readGeneration.current || !activeRef.current) return;
      setError('تعذّر تحميل كوبونات المتجر.');
    } finally {
      if (generation === readGeneration.current && activeRef.current) setLoading(false);
    }
  }, [client, session, storeId]);

  useEffect(() => {
    if (active) void load();
    return () => { readGeneration.current++; };
  }, [active, load]);

  function resetForm() {
    setCode('');
    setTitle('');
    setValueInput('');
    setMinSubtotalInput('0');
    setMaxRedemptionsInput('');
    setStartDay('');setEndDay('');setScheduleOpen(false);
  }

  async function handleCreate(preview=false) {
    if (saving || disabled) return;
    setError('');
    setNotice('');
    const normCode = code.trim().toUpperCase();
    const normTitle = title.trim();
    const parsedValue = parseIntegerInput(valueInput, 1, discountType === 'percent_bps' ? 100 : Number.MAX_SAFE_INTEGER);
    const parsedMin = parseIntegerInput(minSubtotalInput || '0', 0, Number.MAX_SAFE_INTEGER);
    const parsedMax = maxRedemptionsInput.trim()
      ? parseIntegerInput(maxRedemptionsInput, 1, 1000000)
      : null;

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
    if (parsedMin === null) {
      setError('الحد الأدنى للطلب غير صالح.');
      return;
    }
    if (maxRedemptionsInput.trim() && parsedMax === null) {
      setError('الحد الأقصى للاستخدام غير صالح.');
      return;
    }
    const normCurrency = currency.trim().toUpperCase();
    if (discountType === 'fixed_minor' && !/^[A-Z]{3}$/.test(normCurrency)) {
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

    const generation = readGeneration.current;
    setSaving(true);
    try {
      const input:CreateStoreCouponInput={
        code: normCode, title: normTitle, discountType,
        discountValue: discountType === 'percent_bps' ? parsedValue * 100 : parsedValue,
        currency: discountType === 'fixed_minor' ? normCurrency : null,
        minSubtotalMinor: parsedMin, maxRedemptions: parsedMax, active: true, startsAt, expiresAt,
      };
      if(preview){setDraftPreview(input);return}
      const created = await client.createStoreCoupon(session, storeId, input);
      if (!activeRef.current || generation !== readGeneration.current) return;
      setRows(prev => [created, ...(prev ?? [])]);
      resetForm();
      setNotice(`تم إنشاء الكوبون ${created.code} بنجاح.`);
    } catch (e) {
      if (!activeRef.current || generation !== readGeneration.current) return;
      if (e instanceof ServiceError && e.status === 409) {
        setError('يوجد كوبون بهذا الرمز مسبقًا في هذا المتجر.');
      } else if (!(e instanceof ServiceError) || e.status >= 500) {
        try {
          const current = await client.storeCoupons(session, storeId);
          if (!activeRef.current || generation !== readGeneration.current) return;
          setRows(current);
          const same = current.find(c => c.code === normCode && c.title === normTitle && c.active &&
            c.discountType === discountType && c.discountValue === (discountType === 'percent_bps' ? parsedValue * 100 : parsedValue) &&
            c.currency === (discountType === 'fixed_minor' ? normCurrency : null) &&
            c.minSubtotalMinor === parsedMin && c.maxRedemptions === parsedMax &&
            (c.startsAt ? Date.parse(c.startsAt) : null) === (startsAt ? Date.parse(startsAt) : null) &&
            (c.expiresAt ? Date.parse(c.expiresAt) : null) === (expiresAt ? Date.parse(expiresAt) : null));
          if (same) {
            resetForm();
            setNotice(`وجدنا الكوبون ${same.code} بالبيانات نفسها. لم نرسل طلب إنشاء آخر.`);
          } else {
            setError('تعذّر تأكيد الإنشاء. راجع قائمة الكوبونات قبل إعادة المحاولة.');
          }
        } catch {
          if (activeRef.current && generation === readGeneration.current) setError('تعذّر تأكيد الإنشاء أو تحميل القائمة. حدّث الكوبونات قبل إعادة المحاولة.');
        }
      } else {
        setError('تعذّر إنشاء الكوبون. راجع البيانات وأعد المحاولة.');
      }
    } finally {
      setSaving(false);
    }
  }

  async function toggleState(coupon: StoreCoupon) {
    if (saving || disabled) return;
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const updated = await client.setStoreCouponState(session, storeId, coupon.id, {
        revision: coupon.revision,
        active: !coupon.active,
      });
      setRows(prev => (prev ?? []).map(row => (row.id === updated.id ? updated : row)));
      setNotice(updated.active ? `تم تفعيل الكوبون ${updated.code}.` : `تم إيقاف الكوبون ${updated.code}.`);
    } catch (e) {
      if (e instanceof ServiceError && e.status === 409) {
        await load('تغيّرت حالة الكوبون. تم تحديث القائمة.');
      } else {
        setError('تعذّر تغيير حالة الكوبون.');
      }
    } finally {
      setSaving(false);
    }
  }

  return (
    <Stack gap="lg" testID="merchant-coupons-panel">
      {draftPreview?<DraftCouponExperience client={client} session={session} storeId={storeId} coupon={draftPreview} onClose={()=>setDraftPreview(null)}/>:null}
      {previewCoupon?<CouponExperience client={client} storeId={storeId} coupon={previewCoupon} onClose={()=>setPreviewCoupon(null)}/>:null}
      <Stack gap="xs">
        <Title>العروض والكوبونات</Title>
        <Body color="muted">إدارة كوبونات الخصم الممولة من المتجر بدون تكديس تلقائي.</Body>
      </Stack>

      <Card padding="lg" gap="md">
        <SectionTitle>إنشاء كوبون جديد</SectionTitle>
        <Row gap="sm" flexWrap="wrap">
          <Button
            compact
            selected={discountType === 'percent_bps'}
            variant={discountType === 'percent_bps' ? 'tonal' : 'secondary'}
            disabled={saving || disabled}
            onPress={() => setDiscountType('percent_bps')}
          >
            نسبة مئوية (%)
          </Button>
          <Button
            compact
            selected={discountType === 'fixed_minor'}
            variant={discountType === 'fixed_minor' ? 'tonal' : 'secondary'}
            disabled={saving || disabled}
            onPress={() => setDiscountType('fixed_minor')}
          >
            مبلغ ثابت
          </Button>
        </Row>
        <Field label="رمز الكوبون" placeholder="مثال: SAVE10" value={code} onChangeText={setCode} autoCapitalize="characters" maxLength={32} disabled={saving || disabled} />
        <Field label="عنوان العرض" placeholder="خصم ترحيبي للعملاء" value={title} onChangeText={setTitle} maxLength={80} disabled={saving || disabled} />
        <Row gap="sm" flexWrap="wrap">
          <Field
            flex={1}
            minWidth={140}
            label={discountType === 'percent_bps' ? 'نسبة الخصم (%)' : 'قيمة الخصم (بالوحدة الصغرى)'}
            placeholder={discountType === 'percent_bps' ? '10' : '500'}
            keyboardType="numeric"
            value={valueInput}
            onChangeText={setValueInput}
            disabled={saving || disabled}
          />
          {discountType === 'fixed_minor' ? (
            <Field flex={1} minWidth={120} label="العملة" placeholder="YER" maxLength={3} value={currency} onChangeText={setCurrency} disabled={saving || disabled} />
          ) : null}
        </Row>
        <Row gap="sm" flexWrap="wrap">
          <Field flex={1} minWidth={140} label="الحد الأدنى للطلب" keyboardType="numeric" value={minSubtotalInput} onChangeText={setMinSubtotalInput} disabled={saving || disabled} />
          <Field flex={1} minWidth={140} label="حد الاستخدام (اختياري)" placeholder="غير محدود" keyboardType="numeric" value={maxRedemptionsInput} onChangeText={setMaxRedemptionsInput} disabled={saving || disabled} />
        </Row>
        <Button variant="ghost" expanded={scheduleOpen} disabled={saving||disabled} onPress={()=>setScheduleOpen(v=>!v)}>جدولة الكوبون اختياريًا</Button>
        {!scheduleOpen&&(startDay||endDay)?<Body size="caption" color="muted">
          {startDay?'البدء '+startDay:'البدء الآن'} · {endDay?'التوقف '+endDay:'دون موعد توقف'} · بتوقيت اليمن
        </Body>:null}
        {scheduleOpen?<Stack gap="sm">
          <Body size="caption" color="muted">التواريخ بتوقيت اليمن. يبدأ ويتوقف العرض عند بداية اليوم المحدد.</Body>
          <Field label="تاريخ بدء الكوبون" placeholder="YYYY-MM-DD" value={startDay} onChangeText={setStartDay} maxLength={10} disabled={saving||disabled}/>
          <Row gap="xs" flexWrap="wrap">
            <Button compact variant="secondary" disabled={saving||disabled} onPress={()=>setStartDay('')}>البدء الآن</Button>
            <Button compact variant="secondary" disabled={saving||disabled} onPress={()=>setStartDay(couponDateAfter(1)??'')}>البدء غدًا</Button>
          </Row>
          <Field label="تاريخ توقف الكوبون" placeholder="YYYY-MM-DD" value={endDay} onChangeText={setEndDay} maxLength={10} disabled={saving||disabled}/>
          <Row gap="xs" flexWrap="wrap">
            <Button compact variant="secondary" disabled={saving||disabled} onPress={()=>setEndDay('')}>دون موعد توقف</Button>
            <Button compact variant="secondary" disabled={saving||disabled||!!startDay&&!couponDateInstant(startDay)} onPress={()=>setEndDay(couponDateAfter(7,startDay||undefined)??'')}>التوقف بعد أسبوع</Button>
          </Row>
        </Stack>:null}
        <Button variant="secondary" disabled={saving || disabled} onPress={() => void handleCreate(true)}>معاينة أثر الكوبون</Button>
        <Button variant="primary" disabled={saving || disabled} onPress={() => void handleCreate()}>
          إنشاء الكوبون
        </Button>
        {notice ? <Banner tone="success">{notice}</Banner> : null}
        {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
      </Card>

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
        ) : !rows || rows.length === 0 ? (
          <EmptyState
            icon={<Feather name="tag" size={24} color={theme.accent} />}
            role="status"
            title="لا توجد كوبونات لهذا المتجر بعد."
            description="أنشئ أول كوبون خصم من النموذج أعلاه."
          />
        ) : (
          rows.map(coupon => (
            <Card key={coupon.id} gap="xs" padding="md" testID={'merchant-coupon-'+coupon.code}>
              <Row alignItems="center" justifyContent="space-between" flexWrap="wrap" gap="sm">
                <Row alignItems="center" gap="xs" flexWrap="wrap">
                  <ItemTitle>{coupon.code}</ItemTitle>
                  <Badge tone={couponScheduleState(coupon,now)==='active'?'success':'neutral'}>
                    {{active:'نشط',stopped:'متوقف',scheduled:'مجدول',expired:'منتهٍ'}[couponScheduleState(coupon,now)]}
                  </Badge>
                  <Badge tone="accent">{discountLabel(coupon)}</Badge>
                </Row>
                <Button compact variant={coupon.active ? 'ghost' : 'secondary'} disabled={saving || disabled} onPress={() => void toggleState(coupon)}>
                  {coupon.active ? 'إيقاف' : 'تفعيل'}
                </Button>
              </Row>
              <Body>{coupon.title}</Body>
              {coupon.startsAt?<Body size="caption">يبدأ {couponScheduleLabel(coupon.startsAt)}</Body>:null}
              {coupon.expiresAt?<Body size="caption">يتوقف {couponScheduleLabel(coupon.expiresAt)}</Body>:null}
              <Button compact variant="secondary" onPress={()=>setPreviewCoupon(coupon)}>تجربة الكوبون</Button>
              {coupon.redeemedCount===0?<Button compact variant="ghost" disabled={saving||disabled}
               onPress={()=>setScheduleCoupon(coupon)}>تعديل الموعد</Button>:null}
              {scheduleCoupon?.id===coupon.id?<CouponScheduleEditor key={coupon.id} client={client} session={session}
               storeId={storeId} coupon={coupon} onClose={()=>setScheduleCoupon(null)}
               onUpdate={updated=>{setRows(prev=>(prev??[]).map(row=>row.id===updated.id?updated:row))}}/>:null}
              <Body size="caption" color="muted">
                تمويل التاجر · الاستخدام: {coupon.redeemedCount}
                {coupon.maxRedemptions !== null && coupon.maxRedemptions !== undefined ? ` / ${coupon.maxRedemptions}` : ''}
              </Body>
            </Card>
          ))
        )}
      </Card>
    </Stack>
  );
}
