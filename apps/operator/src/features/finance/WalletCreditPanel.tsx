import { useRef, useState } from 'react';
import { Alert, Button, Card, Descriptions, Form, Input, InputNumber, Space } from 'antd';
import {
  ServiceError,
  type LedgerEntrySummary,
  type Session,
  type productClient,
} from '../../../../../packages/api-client/src';

type OperatorClient = ReturnType<typeof productClient>;

interface WalletCreditPanelProps {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

export function WalletCreditPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: WalletCreditPanelProps) {
  const [personId, setPersonId] = useState<number | null>(null);
  const [amountMinor, setAmountMinor] = useState<number | null>(null);
  const [currency, setCurrency] = useState('YER');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [receipt, setReceipt] = useState<LedgerEntrySummary | null>(null);
  const intentRef = useRef<{ key: string; requestId: string } | null>(null);

  async function handleSubmit() {
    if (busy) return;
    const normalizedCurrency = currency.trim().toUpperCase();
    if (
      personId === null ||
      !Number.isSafeInteger(personId) ||
      personId < 1 ||
      amountMinor === null ||
      !Number.isSafeInteger(amountMinor) ||
      amountMinor < 1 ||
      !/^[A-Z]{3}$/.test(normalizedCurrency)
    ) {
      setError('أدخل رقم شخص ومبلغًا صحيحين ورمز عملة من 3 أحرف.');
      return;
    }

    const intentKey = `${personId}:${amountMinor}:${normalizedCurrency}`;
    if (!intentRef.current || intentRef.current.key !== intentKey) {
      intentRef.current = { key: intentKey, requestId: crypto.randomUUID() };
    }

    setBusy(true);
    setError(null);
    try {
      const saved = await client.creditCustomerWallet(session, {
        requestId: intentRef.current.requestId,
        personId,
        amountMinor,
        currency: normalizedCurrency,
      });
      intentRef.current = null;
      setReceipt(saved);
    } catch (err) {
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
          return;
        }
        if (err.status === 409) {
          setError('تعارض مع طلب سابق بنفس المعرّف.');
          return;
        }
        if (err.status === 400) {
          setError('بيانات الشحن غير صالحة.');
          return;
        }
      }
      setError('تعذر الوصول للخدمة، يمكنك إعادة المحاولة بأمان بنفس الطلب.');
    } finally {
      setBusy(false);
    }
  }

  return (
    <Space direction="vertical" size="middle" style={{ width: '100%', maxWidth: 520 }}>
      <Card title="شحن محفظة عميل">
        <Space direction="vertical" size="middle" style={{ width: '100%' }}>
          {error ? <Alert type="error" showIcon title={error} /> : null}
          <Form layout="vertical" onFinish={() => void handleSubmit()}>
            <Form.Item label="رقم الشخص" htmlFor="wallet-person-id" required>
              <InputNumber
                id="wallet-person-id"
                min={1}
                max={9007199254740991}
                precision={0}
                value={personId}
                onChange={(val) => setPersonId(typeof val === 'number' ? val : null)}
                disabled={busy}
                style={{ width: '100%' }}
              />
            </Form.Item>
            <Form.Item label="المبلغ بالوحدة الصغرى" htmlFor="wallet-amount-minor" required>
              <InputNumber
                id="wallet-amount-minor"
                min={1}
                max={9007199254740991}
                precision={0}
                value={amountMinor}
                onChange={(val) => setAmountMinor(typeof val === 'number' ? val : null)}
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
            <Button type="primary" htmlType="submit" loading={busy}>
              شحن المحفظة
            </Button>
          </Form>
        </Space>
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
            <Descriptions.Item label="المبلغ">{receipt.amountMinor}</Descriptions.Item>
            <Descriptions.Item label="العملة">{receipt.currency}</Descriptions.Item>
          </Descriptions>
        </Card>
      ) : null}
    </Space>
  );
}
