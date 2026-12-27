import {
  Alert,
  Button,
  Card,
  Form,
  Input,
  Space,
  Spin,
  Typography,
} from "antd";
import { layout, spacing } from "@bthwani/design-tokens";
import { useAccountRecovery } from "@bthwani/experience/account-recovery";

export function isOperatorRecoveryPage() {
  return (
    window.location.pathname === "/recovery" ||
    window.location.pathname === "/settings"
  );
}
export function OperatorAccountRecovery() {
  const {
    isSettings,
    flow,
    settings,
    email,
    setEmail,
    code,
    setCode,
    password,
    setPassword,
    confirm,
    setConfirm,
    busy,
    message,
    done,
    pendingLogout,
    uncertain,
    send,
    verify,
    retryLogout,
    save,
  } = useAccountRecovery();
  return (
    <div
      style={{
        minHeight: "100vh",
        display: "grid",
        placeItems: "center",
        padding: spacing.lg,
      }}
    >
      <Card style={{ width: "100%", maxWidth: layout.workspace.authWidth }}>
        <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
          <Typography.Title level={3}>
            {isSettings ? "تعيين كلمة مرور جديدة" : "استعادة الحساب"}
          </Typography.Title>
          {message ? <Alert type="warning" showIcon title={message} /> : null}
          {busy ? <Spin /> : null}
          {!busy && !isSettings && flow?.state === "choose_method" ? (
            <Form layout="vertical" onFinish={() => void send()}>
              <Form.Item label="البريد الإلكتروني" htmlFor="recovery-email">
                <Input
                  id="recovery-email"
                  type="email"
                  autoComplete="email"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                />
              </Form.Item>
              <Button type="primary" htmlType="submit" disabled={!email.trim()}>
                إرسال رمز الاستعادة
              </Button>
            </Form>
          ) : null}
          {!busy && !isSettings && flow?.state === "sent_email" ? (
            <Form layout="vertical" onFinish={() => void verify()}>
              <Typography.Paragraph>
                إذا كان البريد مرتبطًا بحساب، سيصلك رمز الاستعادة.
              </Typography.Paragraph>
              <Alert
                type="warning"
                showIcon
                title="عند التحقق من الرمز ستنتهي الجلسات الأخرى فورًا، حتى لو لم تُكمل تغيير كلمة المرور."
              />
              <Form.Item label="رمز الاستعادة" htmlFor="recovery-code">
                <Input
                  id="recovery-code"
                  inputMode="numeric"
                  autoComplete="one-time-code"
                  value={code}
                  onChange={(e) => setCode(e.target.value)}
                />
              </Form.Item>
              <Button
                type="primary"
                htmlType="submit"
                disabled={!/^\d{6,12}$/.test(code)}
              >
                التحقق من الرمز
              </Button>
            </Form>
          ) : null}
          {!busy && isSettings && settings && !done ? (
            <Form layout="vertical" onFinish={() => void save()}>
              <Typography.Paragraph>
                الحساب الجاري استعادته
              </Typography.Paragraph>
              <Typography.Text>{settings.email}</Typography.Text>
              <Form.Item
                label="كلمة المرور الجديدة"
                htmlFor="recovery-password"
              >
                <Input.Password
                  id="recovery-password"
                  autoComplete="new-password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                />
              </Form.Item>
              <Form.Item
                label="تأكيد كلمة المرور"
                htmlFor="recovery-confirm"
                validateStatus={
                  confirm && confirm !== password ? "error" : undefined
                }
              >
                <Input.Password
                  id="recovery-confirm"
                  autoComplete="new-password"
                  value={confirm}
                  onChange={(e) => setConfirm(e.target.value)}
                />
              </Form.Item>
              <Button
                type="primary"
                htmlType="submit"
                disabled={!password || password !== confirm}
              >
                حفظ كلمة المرور
              </Button>
            </Form>
          ) : null}
          {done ? (
            <Alert
              type={uncertain ? "warning" : "success"}
              title={
                uncertain
                  ? "لم يتأكد تغيير كلمة المرور. جرّب تسجيل الدخول للتحقق."
                  : "تم تغيير كلمة المرور. سجّل الدخول بكلمة المرور الجديدة."
              }
            />
          ) : null}
          {pendingLogout && !busy ? (
            <Button type="primary" onClick={() => void retryLogout()}>
              إعادة إنهاء جلسة الاستعادة
            </Button>
          ) : null}
          {!pendingLogout ? (
            <Button
              disabled={busy}
              onClick={() => window.location.assign(done ? "/" : "/recovery")}
            >
              {done ? "متابعة" : "البدء من جديد"}
            </Button>
          ) : null}
          {!done && !pendingLogout ? (
            <Button
              type="link"
              disabled={busy}
              onClick={() => window.location.assign("/")}
            >
              العودة إلى التطبيق
            </Button>
          ) : null}
        </Space>
      </Card>
    </div>
  );
}
