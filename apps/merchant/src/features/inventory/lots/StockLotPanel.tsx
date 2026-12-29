import { parseIntegerInput, ServiceError, validUnsafeLotStop, type UnsafeLotStopInput, type StockLotAdjustmentInput, type StockLotBalance } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Field, Row, Stack } from '@bthwani/ui/components';
import { useRef, useState } from 'react';
import { merchantRequestId, supportsMerchantRequestId } from '../../../commands/request-id';
import type { PurchaseActions, StockLocationActions } from '../contracts';

import { CommandStorageError } from '../../../commands/command-slot';

const reasons = {
  expired: 'انتهاء الصلاحية',
  damaged: 'تالف',
  count_difference: 'فرق الجرد',
} as const;
type Reason = StockLotAdjustmentInput['reason'];

export function StockLotPanel({ itemId, root, actions, locations, busy }: {
  itemId: number; root: string;
  actions: Pick<PurchaseActions,'lotBalances'|'unsafeRecovery'|'stopUnsafe'> & Partial<Pick<PurchaseActions,'lotRecovery'|'adjustLot'>>;
  locations?: StockLocationActions; busy: boolean;
}) {
  const [open, setOpen] = useState(false);
  const [rows, setRows] = useState<StockLotBalance[] | null>(null);
  const [branches, setBranches] = useState<Record<string, string>>({});
  const [more, setMore] = useState(false);
  const [selected, setSelected] = useState<StockLotBalance>();
  const [quantity, setQuantity] = useState('1');
  const [reason, setReason] = useState<Reason>('damaged');
  const [review, setReview] = useState(false);
  const [running, setRunning] = useState(false);
  const [message, setMessage] = useState('');
  const [stopLot,setStopLot]=useState<StockLotBalance>();
  const [stopReason,setStopReason]=useState('');
  const [stopReview,setStopReview]=useState(false);
  const lock = useRef(false);
  const recovery = actions.lotRecovery?.(itemId, root)??null;
  const pending = typeof recovery === 'object' ? recovery : null;
  const stopRecovery=actions.unsafeRecovery(itemId,root);
  const stopPending=typeof stopRecovery==='object'?stopRecovery:null;
  const amount = parseIntegerInput(quantity, 1, 2147483647);
  const blocked = busy || running;

  async function load(before?: string) {
    if (lock.current || busy) return;
    lock.current = true;
    setRunning(true);
    setMessage('');
    try {
      const page = await actions.lotBalances(itemId, before);
      if (before && rows && page.some(v => rows.some(old => old.id === v.id))) throw new Error('Repeated balance');
      setRows(before && rows ? [...rows, ...page] : page);
      setMore(page.length === 100);
      if (!before) {
        setSelected(undefined);
        setReview(false);
        if(locations)void locations.read(itemId).then(value => {
          setBranches(Object.fromEntries(value.branches.map(b => [b.id, b.name])));
        }, () => {});
      }
    } catch { setMessage('تعذّر تحميل أرصدة الدفعات. أعد المحاولة.'); }
    finally { lock.current = false; setRunning(false); }
  }
  async function submit() {
    if (lock.current || busy || recovery === 'unavailable' || !actions.adjustLot) return;
    const input = pending ?? (selected && review && amount && amount <= selected.quantity ? {
      requestId: merchantRequestId(), stockId: selected.stockId, lotId: selected.lotId,
      expectedQuantity: selected.quantity, quantity: amount, reason,
    } : null);
    if (!input) return;
    lock.current = true;
    setRunning(true);
    setMessage('');
    setReview(false);
    try {
      await actions.adjustLot(itemId, root, input);
      setSelected(undefined);
      setRows(null);
      setMore(false);
      setMessage('سُجّل خفض رصيد الدفعة. حدّث الأرصدة للاطلاع على النتيجة.');
    } catch (error) {
      setMessage(error instanceof CommandStorageError ? 'تعذّر حفظ مرجع العملية. لم تُرسل.' :
        error instanceof ServiceError && [400, 409].includes(error.status) ?
          'تغيّر الرصيد أو لم يُقبل الطلب. حدّث الأرصدة وراجعها.' :
          'النتيجة غير مؤكدة. أعد التحقق من العملية نفسها.');
    } finally { lock.current = false; setRunning(false); }
  }
  async function submitStop() {
    if(lock.current||busy||stopRecovery==='unavailable')return;
    const input:UnsafeLotStopInput|null=stopPending??(stopLot&&stopReview?{
      requestId:merchantRequestId(),lotId:stopLot.lotId,reason:stopReason.trim()
    }:null);
    if(!validUnsafeLotStop(input))return;
    lock.current=true;setRunning(true);setMessage('');
    try{
      await actions.stopUnsafe(itemId,root,input);
      setStopLot(undefined);setStopReview(false);setStopReason('');setRows(null);setMore(false);
      setMessage('تأكد إيقاف بيع الدفعة في جميع المواقع. حدّث الأرصدة لعرض الحالة.');
    }catch(error){
      setMessage(error instanceof CommandStorageError?'تعذّر حفظ مرجع العملية. لم تُرسل.':
        error instanceof ServiceError&&[400,409].includes(error.status)?
          'تعذّر إيقاف الدفعة. حدّث الأرصدة وراجع الحالة.':'النتيجة غير مؤكدة. أعد التحقق من العملية نفسها.');
    }finally{lock.current=false;setRunning(false)}
  }
  return <Card gap="sm" padding="md" testID="stock-lot-panel">
    <Button variant="secondary" expanded={open} disabled={blocked} onPress={() => setOpen(v => !v)}>
      أرصدة الدفعات المسجلة
    </Button>
    {open ? <Stack gap="sm">
      <Body color="muted">الأرصدة المتاحة للدفعات المسجلة بعد تفعيل التتبع. المخزون السابق غير منسوب لدفعات.</Body>
      {message ? <Banner tone="info" role="status">{message}</Banner> : null}
      {recovery === 'unavailable' ? <Banner tone="warning">تعذّر التحقق من عملية تعديل معلقة.</Banner> : null}
      {stopRecovery==='unavailable'?<Banner tone="warning">تعذّر التحقق من عملية إيقاف معلقة.</Banner>:null}
      {stopPending?<Button disabled={blocked} onPress={()=>void submitStop()}>إعادة التحقق من إيقاف البيع</Button>:null}
      {pending ? <Button disabled={blocked} onPress={() => void submit()}>إعادة التحقق من تعديل الدفعة</Button> : null}
      <Button variant="ghost" disabled={blocked || !!pending} onPress={() => void load()}>تحديث أرصدة الدفعات</Button>
      {rows?.length === 0 ? <Body role="status">لا توجد أرصدة دفعات مسجلة.</Body> : null}
      {rows?.map(row => <Stack key={row.id} testID={`stock-lot-row-${row.id}`} gap="xs" padding="sm" radius="card" background="surface">
        <Body emphasis="strong">{row.code} · {row.quantity} {row.unit}</Body>
        <Body color="muted">{row.branchId ? branches[row.branchId] ?? 'رصيد فرع' : 'الرصيد المركزي'} · {row.expiresOn ?? 'دون تاريخ صلاحية'}</Body>
        {row.stopped?<Body color="warning">بيع الدفعة موقوف في جميع المواقع</Body>:null}
        {actions.adjustLot?<Button compact variant="ghost" disabled={blocked || recovery !== null || row.quantity===0 || stopRecovery!==null}
          onPress={() => { setSelected(row); setQuantity('1'); setReason('damaged'); setReview(false); }}>
          تسجيل خفض الدفعة
        </Button>:null}
        {!row.stopped?<Button compact variant="secondary" disabled={blocked||recovery!==null||stopRecovery!==null}
          onPress={()=>{setStopLot(row);setStopReason('');setStopReview(false);setSelected(undefined)}}>
          إيقاف بيع دفعة غير آمنة
        </Button>:null}
      </Stack>)}
      {more && rows?.length ? <Button variant="secondary" disabled={blocked || !!pending}
        onPress={() => void load(rows.at(-1)?.id)}>تحميل المزيد</Button> : null}
      {selected && !pending ? <Stack gap="sm">
        <Body>خفض {selected.code} · المتاح {selected.quantity} {selected.unit}</Body>
        <Field label="الكمية المخفضة" keyboardType="numeric" value={quantity} disabled={blocked}
          onChangeText={v => { setQuantity(v); setReview(false); }} />
        <Row gap="xs" flexWrap="wrap">
          {(Object.keys(reasons) as Reason[]).map(r => <Button key={r} compact
            variant={reason === r ? 'tonal' : 'ghost'} disabled={blocked}
            onPress={() => { setReason(r); setReview(false); }}>{reasons[r]}</Button>)}
        </Row>
        {review ? <Body>تأكيد خفض {amount} {selected.unit} من {selected.code} · {reasons[reason]}؟</Body> : null}
        <Button disabled={blocked || !amount || amount > selected.quantity || !supportsMerchantRequestId()}
          onPress={() => review ? void submit() : setReview(true)}>
          {review ? 'تأكيد خفض الدفعة' : 'مراجعة خفض الدفعة'}
        </Button>
        <Button variant="ghost" disabled={blocked} onPress={() => { setSelected(undefined); setReview(false); }}>إلغاء</Button>
      </Stack> : null}
      {stopLot&&!stopPending?<Stack gap="sm">
        <Body>إيقاف بيع {stopLot.code} في جميع المواقع بشكل دائم. يبقى المخزون الفعلي مسجلًا.</Body>
        <Field label="سبب تأكيد عدم سلامة الدفعة" value={stopReason} maxLength={240} disabled={blocked}
          onChangeText={v=>{setStopReason(v);setStopReview(false)}}/>
        {stopReview?<Body role="alert">هل تؤكد إيقاف بيع الدفعة بسبب {stopReason.trim()}؟</Body>:null}
        <Button disabled={blocked||!stopReason.trim()||!supportsMerchantRequestId()}
          onPress={()=>stopReview?void submitStop():setStopReview(true)}>
          {stopReview?'تأكيد إيقاف البيع':'مراجعة إيقاف البيع'}
        </Button>
        <Button variant="ghost" disabled={blocked} onPress={()=>{setStopLot(undefined);setStopReview(false)}}>إلغاء</Button>
      </Stack>:null}
    </Stack> : null}
  </Card>;
}
