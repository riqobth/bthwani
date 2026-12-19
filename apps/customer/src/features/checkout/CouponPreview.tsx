import { useEffect, useState } from 'react';
import {
  formatMoney,
  type CouponValidationResult,
  type productClient,
} from '@bthwani/api-client';
import { Banner, Body, Button, Field, Row, Stack } from '@bthwani/ui-expo/components';

const reasonMessages: Record<string, string> = {
  not_found: 'رمز الكوبون غير موجود لهذا المتجر.',
  inactive: 'هذا الكوبون متوقف حاليًا.',
  not_started: 'لم يبدأ وقت استخدام هذا الكوبون بعد.',
  expired: 'انتهت صلاحية هذا الكوبون.',
  limit_reached: 'تم بلوغ الحد الأقصى لاستخدام هذا الكوبون.',
  currency_mismatch: 'عملة الكوبون لا تطابق عملة السلة.',
  min_subtotal_not_met: 'قيمة السلة أقل من الحد الأدنى المطلوب للكوبون.',
  store_unavailable: 'المتجر غير متاح حاليًا للتحقق من الكوبون.',
  invalid_subtotal: 'تعذّر التحقق من قيمة السلة.',
};

type Props = {
  api: ReturnType<typeof productClient>;
  storeId: number;
  subtotalMinor: number;
  currency: string;
  disabled?: boolean;
};

export function CouponPreview({ api, storeId, subtotalMinor, currency, disabled = false }: Props) {
  const [code, setCode] = useState('');
  const [checking, setChecking] = useState(false);
  const [result, setResult] = useState<CouponValidationResult | null>(null);
  const [error, setError] = useState('');

  // Clear stale preview whenever cart scope or total changes.
  // biome-ignore lint/correctness/useExhaustiveDependencies: reset preview on cart scope change.
  useEffect(() => {
    setResult(null);
    setError('');
  }, [storeId, subtotalMinor, currency]);

  async function verify() {
    const trimmed = code.trim();
    if (!trimmed || checking || disabled) return;
    setChecking(true);
    setError('');
    setResult(null);
    try {
      const data = await api.validateStoreCoupon(storeId, {
        code: trimmed,
        subtotalMinor,
        currency,
      });
      setResult(data);
    } catch {
      setError('تعذّر التحقق من الكوبون الآن. أعد المحاولة.');
    } finally {
      setChecking(false);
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
            setCode(value);
            if (result) setResult(null);
            if (error) setError('');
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
      {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
      {result && result.valid ? (
        <Banner tone="success" role="status">
          <Stack gap="xs">
            <Body emphasis="strong" color="success">
              {`كوبون صالح: ${result.title ?? result.code ?? ''}`}
            </Body>
            <Body color="success">
              {`الخصم التقديري: \u2066${formatMoney(result.discountMinor, currency)}\u2069 · بعد الخصم: \u2066${formatMoney(result.finalSubtotalMinor, currency)}\u2069`}
            </Body>
            <Body size="caption" color="muted">
              ممولة من التاجر · معاينة فقط ولا يُخصم تلقائيًا عند تأكيد الطلب بعد.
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
