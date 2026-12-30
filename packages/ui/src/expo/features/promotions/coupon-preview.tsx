import { useEffect, useMemo, useRef, useState } from 'react';
import {
  formatMoney,
  type CouponValidationResult,
  type productClient,
  type Session,
} from '@bthwani/api-client';
import { Banner, Body, Button, Field, Row, Stack } from '../../components/primitives';

const reasonMessages: Record<string, string> = {
  not_found: 'رمز الكوبون غير موجود لهذا المتجر.',
  inactive: 'هذا الكوبون متوقف حاليًا.',
  not_started: 'لم يبدأ وقت استخدام هذا الكوبون بعد.',
  expired: 'انتهت صلاحية هذا الكوبون.',
  limit_reached: 'تم بلوغ الحد الأقصى لاستخدام هذا الكوبون.',
  currency_mismatch: 'عملة الكوبون لا تطابق عملة السلة.',
  min_subtotal_not_met: 'قيمة السلة أقل من الحد الأدنى المطلوب للكوبون.',
  public_automatic: 'تُطبّق أفضل حملة عامة تلقائيًا عند توفرها.',
  campaign_unavailable: 'الحملة المرتبطة بهذا الرمز غير متاحة حاليًا.',
  campaign_budget_exhausted: 'بلغت الحملة حد ميزانيتها لهذا الطلب.',
  store_unavailable: 'المتجر غير متاح حاليًا للتحقق من الكوبون.',
  quantity_not_met:'لم تتحقق كميات الشراء والمكافأة المطلوبة.',
  item_context_required:'أضف الأصناف المطلوبة إلى السلة للتحقق.',
  invalid_subtotal: 'تعذّر التحقق من قيمة السلة.',
};

export type AppliedCouponPreview = {
  code: string;
  title: string;
  discountMinor: number;
  finalSubtotalMinor: number;
  quantityFingerprint?:string;
  quantityAllocations?:CouponValidationResult['quantityAllocations'];
};

type Props = {
  api: ReturnType<typeof productClient>;
  storeId: number;
  subtotalMinor: number;
  currency: string;
  disabled?: boolean;
  initialCode?: string;
  simulation?: boolean;
  items?:{itemId:number;quantity:number}[];
  itemNames?:Record<number,string>;
  session?:Session;
  onApplied?: (coupon: AppliedCouponPreview | null) => void;
};

export function CouponPreview({ api, storeId, subtotalMinor, currency, disabled = false, session, onApplied, items, itemNames, initialCode = '', simulation = false }: Props) {
  const [code, setCode] = useState(initialCode);
  const generation = useRef(0);
  useEffect(() => () => { generation.current++; }, []);
  const itemKey=JSON.stringify(items??[]);
  const scope = useMemo(() => ({ api, storeId, subtotalMinor, currency, session, itemKey }), [api, storeId, subtotalMinor, currency, session, itemKey]);
  const [preview, setPreview] = useState<(
    | { status: 'checking' }
    | { status: 'ready'; result: CouponValidationResult }
    | { status: 'failed' }
  ) & { scope: typeof scope } | null>(null);
  const current = preview?.scope === scope ? preview : null;
  const checking = current?.status === 'checking';
  const result = current?.status === 'ready' ? current.result : null;

  async function verify() {
    const trimmed = code.trim();
    if (!trimmed || checking || disabled) return;
    const request = ++generation.current;
    const pending = { status: 'checking', scope } as const;
    setPreview(pending);
    try {
      const result = await api.validateStoreCoupon(storeId, {
        code: trimmed,
        subtotalMinor,
        currency,
        ...(items?.length?{items}:{}),
      },session);
      if (request !== generation.current) return;
      setPreview(previous => previous === pending ? { status: 'ready', scope, result } : previous);
      if (result.valid && result.code) {
        onApplied?.({
          code: result.code,
          title: result.title ?? result.code,
          discountMinor: result.discountMinor,
          finalSubtotalMinor: result.finalSubtotalMinor,
          quantityFingerprint:result.quantityFingerprint,quantityAllocations:result.quantityAllocations,
        });
      } else {
        onApplied?.(null);
      }
    } catch {
      if (request !== generation.current) return;
      setPreview(previous => previous === pending ? { status: 'failed', scope } : previous);
      onApplied?.(null);
    }
  }

  return (
    <Stack gap="xs" testID="cart-coupon-preview">
      <Body emphasis="strong">لديك رمز كوبون؟</Body>
      <Row gap="xs" alignItems="center" flexWrap="wrap">
        <Field
          flex={1}
          minWidth={140}
          aria-label="رمز الكوبون"
          placeholder="مثال: SAVE10"
          autoCapitalize="characters"
          maxLength={32}
          value={code}
          disabled={disabled || checking}
          onChangeText={value => {
            generation.current++;
            setCode(value);
            setPreview(null);
            onApplied?.(null);
          }}
        />
        <Button
          compact
          variant="secondary"
          disabled={disabled || checking || !code.trim()}
          onPress={() => void verify()}
        >
          {checking ? 'جارٍ التحقق…' : 'تحقق من الكوبون'}
        </Button>
      </Row>
      {current?.status === 'failed' ? <Banner tone="warning" role="alert">تعذّر التحقق من الكوبون الآن. أعد المحاولة.</Banner> : null}
      {result?.valid ? (
        <Banner tone="success" role="status">
          <Stack gap="xs">
            <Body emphasis="strong" color="success">
              {`كوبون صالح: ${result.title ?? result.code ?? ''}`}
            </Body>
            {result.quantityAllocations?.filter(a=>a.rewardQuantity>0).map(a=><Body key={a.itemId} color="muted">
             {itemNames?.[a.itemId]??`صنف ${a.itemId}`} · مكافأة {a.rewardQuantity} · {formatMoney(a.discountMinor,currency)}</Body>)}
            {result.quantityFingerprint?<Body size="caption" color="muted">عند الإرجاع الجزئي تُحتسب وحدات المكافأة أولًا وفق الخصم المعتمد.</Body>:null}
            {result.firstOrderOnly?<Body color="muted">لأول طلب من المتجر فقط.</Body>:null}
            {result.customerBound?<Body color="muted">هذه القسيمة مخصصة لحسابك.</Body>:null}
            <Body color="success">
              {`الخصم التقديري: \u2066${formatMoney(result.discountMinor, currency)}\u2069 · بعد الخصم: \u2066${formatMoney(result.finalSubtotalMinor, currency)}\u2069`}
            </Body>
            <Body size="caption" color="muted">
              {simulation?'تقدير لسلة تجريبية. لم يُستخدم الكوبون.':'ممولة من التاجر · سيُطبَّق الخصم تلقائيًا عند تأكيد الطلب'}.
            </Body>
          </Stack>
        </Banner>
      ) : result && !result.valid ? (
        <Banner tone="warning" role="alert">
          {reasonMessages[result.reason ?? ''] ?? 'رمز الكوبون غير صالح لهذه السلة.'}
        </Banner>
      ) : null}
    </Stack>
  );
}
