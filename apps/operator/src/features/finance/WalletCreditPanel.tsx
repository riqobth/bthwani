import { useEffect, useMemo, useRef, useState } from 'react';
import { Alert, Button, Card, Descriptions, Form, Input, Space, Typography } from 'antd';
import {
  formatMoney,ServiceError,
  parseIntegerInput,
  type LedgerEntrySummary,
  type Session,
  type productClient,
} from '@bthwani/api-client';

type OperatorClient = ReturnType<typeof productClient>;

interface WalletCreditPanelProps {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

type CreditMarker = { requestId: string; digest: string };
const uuidV4=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
function readMarker(key:string):CreditMarker|null {
  const raw = sessionStorage.getItem(key);
  if (!raw) return null;
  const value: unknown = JSON.parse(raw);
  if (!value || typeof value !== 'object' || !('requestId' in value) || !('digest' in value) ||
      typeof value.requestId !== 'string' || !uuidV4.test(value.requestId) ||
      typeof value.digest !== 'string' || !/^[0-9a-f]{64}$/.test(value.digest)) throw new Error('invalid credit marker');
  return {requestId:value.requestId,digest:value.digest};
}
async function intentDigest(personId:number,amountMinor:number,code:string){
  const bytes = await crypto.subtle.digest('SHA-256',new TextEncoder().encode(JSON.stringify([personId,amountMinor,code])));
  return Array.from(new Uint8Array(bytes),b=>b.toString(16).padStart(2,'0')).join('');
}

export function WalletCreditPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: WalletCreditPanelProps) {
  const [personInput, setPersonInput] = useState('');
  const [amountInput, setAmountInput] = useState('');
  const [currency, setCurrency] = useState('YER');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [receipt, setReceipt] = useState<LedgerEntrySummary | null>(null);
  const scopedSession = useMemo<Session>(()=>session.mode==='browser'?{mode:'browser'}:session,[session]);
  const [storageKey,setStorageKey]=useState<string>();
  const [pending,setPending]=useState(false);
  const [recover,setRecover]=useState(0);
  const inFlight=useRef(false);

  // biome-ignore lint/correctness/useExhaustiveDependencies: an explicit retry must recheck the account and retained marker.
  useEffect(()=>{
    let current=true;
    setStorageKey(undefined);setPending(false);
    async function load(){
      try {
        await client.me(scopedSession);
        if(!current)return;
        const scope=client.context(scopedSession);
        if(!scope||!crypto.subtle||typeof crypto.randomUUID!=='function')throw new Error('credit scope unavailable');
        const key='bthwani:operator-credit:v1:'+scope;
        setPending(readMarker(key)!==null);
        setStorageKey(key);
        setError(null);
      }catch(err){
        if(!current)return;
        if(err instanceof ServiceError&&err.status===401){onUnauthorized();return}
        if(err instanceof ServiceError&&err.status===403){onForbidden();return}
        setError('تعذّر التحقق من الحساب أو استعادة محاولة الشحن. لم يُرسل أي شحن.');
      }
    }
    void load();
    return ()=>{current=false};
  },[client,scopedSession,recover,onUnauthorized,onForbidden]);


  function clearMarker(key:string){
    try { sessionStorage.removeItem(key);setPending(false); }
    catch { setError('تعذّر إزالة المحاولة المحفوظة. لا تبدأ شحنًا آخر قبل التحقق.'); }
  }

  async function handleSubmit() {
    if (!storageKey || busy || inFlight.current) return;
    const normalizedCurrency = currency.trim().toUpperCase();
    const personId = parseIntegerInput(personInput, 1, Number.MAX_SAFE_INTEGER);
    const amountMinor = parseIntegerInput(amountInput, 1, Number.MAX_SAFE_INTEGER);
    if (
      personId === null ||
      amountMinor === null ||
      !/^[A-Z]{3}$/.test(normalizedCurrency)
    ) {
      setError('أدخل رقم شخص ومبلغًا صحيحين ورمز عملة من 3 أحرف.');
      return;
    }

    inFlight.current=true;
    setBusy(true); setError(null); setReceipt(null);
    let submitted=false;
    try {
      const digest = await intentDigest(personId,amountMinor,normalizedCurrency);
      const previous = readMarker(storageKey);
      if(previous && previous.digest!==digest){
        setError('هناك شحن غير مؤكّد. أدخل نفس رقم الشخص والمبلغ والعملة قبل بدء شحن آخر.');
        return;
      }
      const intent=previous??{requestId:crypto.randomUUID(),digest};
      if(!previous)sessionStorage.setItem(storageKey,JSON.stringify(intent));
      setPending(true);
      submitted=true;
      const saved = await client.creditCustomerWallet(scopedSession, {
        requestId:intent.requestId,personId,amountMinor,currency:normalizedCurrency,
      });
      setReceipt(saved);
      clearMarker(storageKey);
    } catch (err) {
      if(!submitted){
        setError('تعذّر حفظ محاولة الشحن في هذه الجلسة. لم يُرسل أي شحن.');
        return;
      }
      if (err instanceof ServiceError) {
        if (err.status === 401) {
          onUnauthorized();
          return;
        }
        if (err.status === 403) {
          onForbidden();
          return;
        }
        if (err.status === 404) {
          setError('الشخص غير موجود.');
          clearMarker(storageKey);
          return;
        }
        if (err.status === 409) {
          setError('تعارض مع طلب سابق بنفس المعرّف.');
          return;
        }
        if (err.status === 400) {
          setError('بيانات الشحن غير صالحة.');
          clearMarker(storageKey);
          return;
        }
      }
      setError('تعذر الوصول للخدمة، يمكنك إعادة المحاولة بأمان بنفس الطلب.');
    } finally {
      inFlight.current=false;setBusy(false);
    }
  }

  return (
    <div className="operator-wallet-layout">
      <Card title="بيانات شحن محفظة العميل">
        <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
          {error ? <Alert type="error" showIcon title={error} /> : null}
          {pending?<Alert type="warning" showIcon title="محاولة شحن غير مؤكدة. أعد إدخال بياناتها الأصلية بعد التحديث."/>:null}
          {!storageKey&&error?<Button onClick={()=>setRecover(n=>n+1)}>إعادة التحقق من الحساب</Button>:null}
          <Typography.Text type="secondary">تحقق من رقم الشخص والمبلغ والعملة قبل تسجيل الشحن.</Typography.Text>
          <Form layout="vertical" onFinish={() => void handleSubmit()}>
            <Form.Item label="رقم الشخص" htmlFor="wallet-person-id" required>
              <Input
                id="wallet-person-id"
                inputMode="numeric"
                dir="ltr"
                value={personInput}
                onChange={(event) => setPersonInput(event.target.value)}
                disabled={busy}
                style={{ width: '100%' }}
              />
            </Form.Item>
            <Form.Item label="المبلغ بالوحدة الصغرى" htmlFor="wallet-amount-minor" required>
              <Input
                id="wallet-amount-minor"
                inputMode="numeric"
                dir="ltr"
                value={amountInput}
                onChange={(event) => setAmountInput(event.target.value)}
                disabled={busy}
                style={{ width: '100%' }}
              />
            </Form.Item>
            <Form.Item label="العملة" htmlFor="wallet-currency" required>
              <Input
                id="wallet-currency"
                dir="ltr"
                maxLength={3}
                value={currency}
                onChange={(e) => setCurrency(e.target.value)}
                disabled={busy}
              />
            </Form.Item>
            {parseIntegerInput(amountInput,1,Number.MAX_SAFE_INTEGER)!==null?<Typography.Text>المبلغ المعروض: {formatMoney(parseIntegerInput(amountInput,1,Number.MAX_SAFE_INTEGER)!,currency.trim().toUpperCase())}</Typography.Text>:null}
            <Button type="primary" htmlType="submit" loading={busy} disabled={!storageKey}>
              شحن المحفظة
            </Button>
          </Form>
        </Space>
      </Card>
      <Card title="قبل الشحن" className="operator-wallet-help">
       <Typography.Paragraph>أدخل المبلغ بالوحدة الصغرى للعملة المحددة. عند عدم تأكيد العملية، أعد المحاولة بالبيانات الأصلية.</Typography.Paragraph>
      </Card>
      {receipt ? (
        <Card size="small">
          <Alert
            type="success"
            showIcon
            title={`تم شحن المحفظة بنجاح (قيد رقم ${receipt.entryId}).`}
            style={{ marginBottom: 12 }}
          />
          <Descriptions column={1} size="small" bordered>
            <Descriptions.Item label="رقم القيد">{receipt.entryId}</Descriptions.Item>
            <Descriptions.Item label="رقم الشخص">{receipt.referenceId}</Descriptions.Item>
            <Descriptions.Item label="المبلغ">{formatMoney(receipt.amountMinor,receipt.currency)}</Descriptions.Item>
            <Descriptions.Item label="العملة">{receipt.currency}</Descriptions.Item>
          </Descriptions>
        </Card>
      ) : null}
    </div>
  );
}
