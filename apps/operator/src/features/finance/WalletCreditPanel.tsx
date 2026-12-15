import { useRef, useState } from 'react';
import { Alert, Button, Card, Descriptions, Form, Input, Space } from 'antd';
import {
  ServiceError,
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
  const intentRef = useRef<{ key: string; requestId: string } | null>(null);

  async function handleSubmit() {
    if (busy) return;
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
