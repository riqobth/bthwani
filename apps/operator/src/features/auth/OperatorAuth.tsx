import { layout,spacing } from '@bthwani/design-tokens';
import { useState } from 'react';
import { Alert, Button, Card, Form, Input, Space, Typography } from 'antd';
import { ServiceError, type productClient } from '@bthwani/api-client';

type OperatorClient = ReturnType<typeof productClient>;

interface OperatorAuthProps {
  client: OperatorClient;
  onAuthenticated: () => Promise<void>;
}

export function OperatorAuth({ client, onAuthenticated }: OperatorAuthProps) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function handleSubmit() {
    if (busy) return;
    setBusy(true);
    setError(null);
    try {
      await client.login(email.trim(), password);
      await onAuthenticated();
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 400 || err.status === 401)) {
        setError('بيانات الدخول غير صحيحة.');
      } else {
        setError('تعذر تسجيل الدخول حاليًا، يرجى إعادة المحاولة.');
      }
    } finally {
      setBusy(false);
    }
  }

  return (
    <div
      style={{
        minHeight: '100vh',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        padding: spacing.lg,
      }}
    >
      <Card style={{ width: '100%', maxWidth: layout.workspace.authWidth }}>
        <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
          <div>
            <Typography.Title level={3} style={{ marginBottom: spacing.xs }}>
              لوحة المشغل — بثواني
            </Typography.Title>
            <Typography.Text type="secondary">
              سجّل الدخول بحساب مشغل نشط لمراجعة المتاجر ومطابقة شحن المحافظ.
            </Typography.Text>
          </div>
          {error ? <Alert type="error" showIcon title={error} /> : null}
          <Form layout="vertical" onFinish={handleSubmit}>
            <Form.Item label="البريد الإلكتروني" htmlFor="operator-email" required>
              <Input
                id="operator-email"
                dir="ltr"
                type="email"
                autoComplete="email"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                disabled={busy}
              />
            </Form.Item>
            <Form.Item label="كلمة المرور" htmlFor="operator-password" required>
              <Input.Password
                id="operator-password"
                dir="ltr"
                autoComplete="current-password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                disabled={busy}
              />
            </Form.Item>
            <Button type="primary" htmlType="submit" loading={busy} block>
              دخول
            </Button>
          </Form>
          <Button type="link" onClick={()=>window.location.assign('/recovery')}>نسيت كلمة المرور</Button>
        </Space>
      </Card>
    </div>
  );
}
