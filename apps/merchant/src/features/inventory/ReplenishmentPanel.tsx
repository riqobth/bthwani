import type { ReplenishmentEvidence } from '@bthwani/api-client';
import { Banner, Body, Button, Field, Stack } from '@bthwani/ui-expo/components';
import { useEffect, useRef, useState } from 'react';
import { replenishmentEstimate } from './replenishment';

export function ReplenishmentPanel({
  storeId,
  itemId,
  stockId,
  read,
  onUse,
  canUse,
  disabled,
}: {
  storeId: number;
  itemId: number;
  stockId: string;
  read: (id: number) => Promise<ReplenishmentEvidence>;
  onUse: (quantity: string, evidence: ReplenishmentEvidence) => void;
  canUse: boolean;
  disabled: boolean;
}) {
  const [evidence, setEvidence] = useState<ReplenishmentEvidence | null>(null);
  const [loading, setLoading] = useState(false),
    [failed, setFailed] = useState(false);
  const [lead, setLead] = useState(''),
    [coverage, setCoverage] = useState('7'),
    [incoming, setIncoming] = useState('');
  const [changed, setChanged] = useState(false);
  const generation = useRef(0);
  useEffect(
    () => () => {
      generation.current++;
    },
    [],
  );
  async function load() {
    const current = ++generation.current;
    setLoading(true);
    setFailed(false);
    setChanged(false);
    setEvidence(null);
    try {
      const data = await read(itemId);
      if (data.storeId !== storeId || data.itemId !== itemId || data.stockId !== stockId)
        throw new Error('Stock changed');
      if (current === generation.current) {
        setEvidence(data);
        setIncoming('');
      }
    } catch {
      if (current === generation.current) setFailed(true);
    } finally {
      if (current === generation.current) setLoading(false);
    }
  }
  const estimate = evidence ? replenishmentEstimate(evidence, lead, coverage, incoming) : null;
  async function applySuggestion() {
    if (
      !evidence ||
      estimate?.kind !== 'estimate' ||
      !estimate.canPrefill ||
      !canUse ||
      disabled ||
      loading
    )
      return;
    const current = ++generation.current;
    setLoading(true);
    setFailed(false);
    setChanged(false);
    try {
      const fresh = await read(itemId);
      if (current !== generation.current) return;
      if (fresh.storeId !== storeId || fresh.itemId !== itemId || fresh.stockId !== stockId)
        throw new Error('Stock changed');
      const keys = [
        'storeId',
        'itemId',
        'stockId',
        'unit',
        'historyDays',
        'unitEpoch',
        'available',
        'consumed',
        'incoming',
        'unverifiedOrders',
      ] as const;
      if (keys.some((key) => fresh[key] !== evidence[key])) {
        setEvidence(fresh);
        setIncoming('');
        setChanged(true);
        return;
      }
      onUse(String(estimate.suggested), fresh);
    } catch {
      if (current === generation.current) {
        setEvidence(null);
        setFailed(true);
      }
    } finally {
      if (current === generation.current) setLoading(false);
    }
  }
  return (
    <Stack gap="sm">
      <Body emphasis="strong">اقتراح إعادة الطلب</Body>
      <Body>تقدير للمراجعة من الاستهلاك والمخزون المتاح. لا ينشئ أمر شراء تلقائيًا.</Body>
      <Button variant="secondary" disabled={disabled || loading} onPress={() => void load()}>
        {evidence ? 'تحديث التقدير' : 'عرض تقدير إعادة الطلب'}
      </Button>
      {loading ? <Body role="status">جارٍ تحميل بيانات التقدير.</Body> : null}
      {changed ? (
        <Banner tone="warning" role="status">
          تغيرت بيانات المخزون أو الشراء. راجع التقدير المحدث.
        </Banner>
      ) : null}
      {failed ? (
        <Banner tone="warning" role="alert">
          تعذر تحميل بيانات التقدير. أعد المحاولة.
        </Banner>
      ) : null}
      {evidence ? (
        <>
          <Body>
            المتاح للبيع في المواقع النشطة · {evidence.available} {evidence.unit}
          </Body>
          <Body>
            الاستهلاك المسجل · {evidence.consumed} {evidence.unit} خلال {evidence.historyDays} يومًا
            مكتملًا
          </Body>
          <Body size="caption">
            يشمل الاستهلاك التاريخي جميع المواقع، بما فيها الفروع المعطلة لاحقًا.
          </Body>
          <Body>
            المتبقي من الشراء · {evidence.incoming} {evidence.unit}
          </Body>
          {evidence.unverifiedOrders !== '0' ? (
            <Banner tone="warning">
              توجد أوامر قديمة أو بوحدات مختلفة تحتاج إلى مراجعة يدوية · {evidence.unverifiedOrders}
            </Banner>
          ) : null}
          {evidence.historyDays < 28 ? (
            <Banner tone="warning">
              سجل الاستهلاك المتاح أقل من 28 يومًا وقد يكون التقدير محدودًا.
            </Banner>
          ) : null}
          {evidence.consumed === '0' ? <Body>لا يوجد استهلاك مسجل في الفترة المعروضة.</Body> : null}
          {evidence.historyDays > 0 ? (
            <>
              <Body>
                أدخل مدة التوريد وأيام التغطية المطلوبة. لا تتضمن أوامر الشراء موعد وصول مؤكدًا.
              </Body>
              <Body>مدة التوريد بالأيام</Body>
              <Field
                aria-label="مدة التوريد بالأيام"
                keyboardType="numeric"
                value={lead}
                disabled={disabled || loading}
                onChangeText={setLead}
              />
              <Body>أيام التغطية</Body>
              <Field
                aria-label="أيام التغطية"
                keyboardType="numeric"
                value={coverage}
                disabled={disabled || loading}
                onChangeText={setCoverage}
              />
              <Body>الوارد المتوقع خلال الفترة، أدخل صفرًا إن لم تتوقع وصولًا</Body>
              <Field
                aria-label="الوارد المتوقع خلال الفترة"
                keyboardType="numeric"
                value={incoming}
                disabled={disabled || loading}
                onChangeText={setIncoming}
              />
              {estimate?.kind === 'invalid' && lead && incoming ? (
                <Body>
                  أدخل مدة من 0 إلى 365 يومًا وتغطية من 1 إلى 365 وكمية وارد لا تتجاوز المتبقي.
                </Body>
              ) : null}
              {estimate?.kind === 'estimate' ? (
                <>
                  <Body>
                    الطلب المقدر · {String(estimate.demand)} {evidence.unit}
                  </Body>
                  <Body emphasis="strong">
                    الكمية المقترحة · {String(estimate.suggested)} {evidence.unit}
                  </Body>
                  {estimate.suggested > 2147483647n ? (
                    <Body>الكمية تتجاوز حد أمر الشراء الواحد.</Body>
                  ) : null}
                  <Button
                    disabled={disabled || loading || !canUse || !estimate.canPrefill}
                    onPress={() => void applySuggestion()}
                  >
                    استخدام الكمية في أمر شراء
                  </Button>
                </>
              ) : null}
            </>
          ) : (
            <Body>لا يتوفر يوم كامل من السجل بعد. أدخل كمية الشراء يدويًا عند الحاجة.</Body>
          )}
        </>
      ) : null}
    </Stack>
  );
}
