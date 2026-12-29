import type { ReplenishmentEvidence } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Field } from '@bthwani/ui/components';
import { useEffect, useRef, useState } from 'react';
import { replenishmentEstimate } from './replenishment';

export function ReplenishmentPanel({
  storeId, itemId, stockId, read, disabled,
}: {
  storeId: number;
  itemId: number;
  stockId: string;
  read: (id: number) => Promise<ReplenishmentEvidence>;
  disabled: boolean;
}) {
  const [evidence, setEvidence] = useState<ReplenishmentEvidence | null>(null);
  const [loading, setLoading] = useState(false);
  const [failed, setFailed] = useState(false);
  const [lead, setLead] = useState('');
  const [coverage, setCoverage] = useState('7');
  const generation = useRef(0);
  useEffect(() => () => { generation.current++; }, []);
  async function load() {
    const current = ++generation.current;
    setLoading(true);
    setFailed(false);
    setEvidence(null);
    try {
      const data = await read(itemId);
      if (data.storeId !== storeId || data.itemId !== itemId || data.stockId !== stockId)
        throw new Error('Stock changed');
      if (current === generation.current) setEvidence(data);
    } catch {
      if (current === generation.current) setFailed(true);
    } finally {
      if (current === generation.current) setLoading(false);
    }
  }
  const estimate = evidence ? replenishmentEstimate(evidence, lead, coverage) : null;
  return <Card gap="sm" padding="md" testID="stock-advice">
    <Body emphasis="strong">تقدير احتياج المخزون</Body>
    <Body>تقدير للمراجعة فقط. يسجّل التاجر الاستلام الفعلي عند وصوله.</Body>
    <Button variant="secondary" disabled={disabled || loading} onPress={() => void load()}>
      {evidence ? 'تحديث التقدير' : 'عرض تقدير المخزون'}
    </Button>
    {loading ? <Body role="status">جارٍ تحميل بيانات المخزون.</Body> : null}
    {failed ? <Banner tone="warning" role="alert">تعذر تحميل بيانات التقدير. أعد المحاولة.</Banner> : null}
    {evidence ? <>
      <Body>المتاح للبيع في المواقع النشطة · {evidence.available} {evidence.unit}</Body>
      <Body>النقل الداخلي المؤكد الجاري للمواقع النشطة · {evidence.confirmedTransfers} {evidence.unit}</Body>
      <Body>الاستهلاك المسجل · {evidence.consumed} {evidence.unit} خلال {evidence.historyDays} يومًا مكتملًا</Body>
      <Body size="caption">يشمل الاستهلاك التاريخي جميع المواقع، بما فيها الفروع المعطلة لاحقًا. تُستبعد الدفعات المنتهية وغير الآمنة من المتاح والنقل المؤكد.</Body>
      {evidence.historyDays < 28 ? <Banner tone="warning">سجل الملاحظة أقل من 28 يومًا وقد يكون التقدير محدودًا.</Banner> : null}
      {evidence.historyDays === 0 ? <Body>لا يتوفر يوم كامل من السجل بعد.</Body> : <>
        <Field label="مدة التوريد بالأيام" keyboardType="numeric" value={lead} disabled={disabled} onChangeText={setLead}/>
        <Field label="أيام التغطية" keyboardType="numeric" value={coverage} disabled={disabled} onChangeText={setCoverage}/>
        {estimate?.kind === 'invalid' && lead ? <Body>أدخل مدة من 0 إلى 365 يومًا وتغطية من 1 إلى 365.</Body> : null}
        {estimate?.kind === 'estimate' ? <>
          <Body>الطلب المقدر · {String(estimate.demand)} {evidence.unit}</Body>
          <Body emphasis="strong">الكمية المقترحة · {String(estimate.suggested)} {evidence.unit}</Body>
        </> : null}
      </>}
    </> : null}
  </Card>;
}
