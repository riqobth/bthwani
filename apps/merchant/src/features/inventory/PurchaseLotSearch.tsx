import type { CatalogItem, PurchaseLot } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Field, ItemTitle, Row, Stack } from '@bthwani/ui-expo/components';
import { useRef, useState } from 'react';

export function PurchaseLotSearch({ items, search, onStock, disabled }: {
  items: CatalogItem[];
  search: (code: string, before?: string) => Promise<PurchaseLot[]>;
  onStock: (id: number) => void;
  disabled: boolean;
}) {
  const [code, setCode] = useState('');
  const [searched, setSearched] = useState('');
  const [rows, setRows] = useState<PurchaseLot[] | null>(null);
  const [hasMore, setHasMore] = useState(false);
  const [error, setError] = useState(false);
  const [busy, setBusy] = useState(false);
  const lock = useRef(false);
  const valid = !!code && code.trim() === code && Array.from(code).length <= 80 &&
    Array.from(code).every(char => char.charCodeAt(0) >= 32 && char.charCodeAt(0) !== 127);

  async function load(before?: string) {
    if (lock.current || !valid || disabled) return;
    lock.current = true;
    setBusy(true);
    setError(false);
    try {
      const page = await search(code, before);
      if (before && rows && page.some(row => rows.some(old => old.requestId === row.requestId))) {
        throw new Error('Repeated receipt');
      }
      setRows(before && rows ? [...rows, ...page] : page);
      setHasMore(page.length === 100);
      setSearched(code);
    } catch {
      setError(true);
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }

  return <Card gap="sm" padding="md">
    <ItemTitle>البحث عن استلامات دفعة</ItemTitle>
    <Body color="muted">ابحث برمز الدفعة المطابق في هذا المتجر. الكميات المعروضة تخص الاستلامات السابقة.</Body>
    <Field label="رمز الدفعة" value={code} maxLength={80} disabled={busy || disabled}
      onChangeText={value => { setCode(value); setRows(null); setHasMore(false); setSearched(''); setError(false); }} />
    <Button disabled={!valid || busy || disabled} onPress={() => void load()}>بحث الدفعة</Button>
    {error ? <Banner tone="warning" role="alert">تعذّر تحميل الاستلامات. أعد البحث.</Banner> : null}
    {rows?.length === 0 ? <Body role="status">لا توجد استلامات مطابقة.</Body> : null}
    {rows?.map(row => {
      const item = items.find(item => item.id === row.itemId);
      return <Stack key={row.requestId} gap="xs" padding="sm" radius="card" background="surface">
        <ItemTitle>{item?.title ?? `الصنف رقم ${row.itemId}`}</ItemTitle>
        <Body>مرجع الاستلام · {row.reference} · الكمية {row.quantity}</Body>
        <Body color="muted">تاريخ الاستلام · {new Intl.DateTimeFormat('ar', {
          timeZone: 'Asia/Aden', dateStyle: 'medium',
        }).format(new Date(row.recordedAt))}</Body>
        <Body color="muted">الصلاحية · {row.expiresOn ?? 'غير مسجلة'}</Body>
        {item ? <Button variant="ghost" disabled={disabled || busy} onPress={() => onStock(item.id)}>عرض مخزون الصنف</Button> : null}
      </Stack>;
    })}
    {rows && rows.length > 0 && hasMore ? <Row>
      <Button variant="secondary" disabled={busy || disabled || searched !== code}
        onPress={() => { const last = rows.at(-1); if (last) void load(last.requestId); }}>تحميل استلامات أقدم</Button>
    </Row> : null}
  </Card>;
}
