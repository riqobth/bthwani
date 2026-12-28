import { useState } from "react";
import { Linking, Platform, ScrollView } from "react-native";
import { useAccountRecovery } from "../../../shared/identity/use-account-recovery";
import { Body, Button, Field, Stack, Title } from "../../components/primitives";
import { accountRecoveryUrl } from "./recovery-url";

export function isAccountRecoveryPage() {
  return (
    Platform.OS === "web" &&
    typeof window !== "undefined" &&
    (window.location.pathname === "/recovery" ||
      window.location.pathname === "/settings")
  );
}
export function RecoveryEntry() {
  const [error, setError] = useState("");
  async function open() {
    setError("");
    if (Platform.OS === "web") {
      window.location.assign("/recovery");
      return;
    }
    // This URL is supplied by the deployment, never by a user or a deep link.
    try {
      const url = accountRecoveryUrl(
        process.env.EXPO_PUBLIC_ACCOUNT_RECOVERY_URL ?? "",
      );
      if (!url) throw new Error();
      await Linking.openURL(url);
    } catch {
      setError(
        "تعذّر فتح صفحة الاستعادة. استخدم متصفحًا موثوقًا لفتح موقع بثواني.",
      );
    }
  }
  return (
    <Stack gap="sm">
      <Button variant="ghost" onPress={() => void open()}>
        نسيت كلمة المرور
      </Button>
      {error ? <Body role="alert">{error}</Body> : null}
    </Stack>
  );
}

export function AccountRecovery() {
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
    <ScrollView
      keyboardShouldPersistTaps="handled"
      contentContainerStyle={{
        flexGrow: 1,
        justifyContent: "center",
        padding: 24,
      }}
    >
      <Stack
        width="100%"
        maxWidth={480}
        alignSelf="center"
        gap="md"
        padding="lg"
        background="surface"
        radius="card"
      >
        <Title>{isSettings ? "تعيين كلمة مرور جديدة" : "استعادة الحساب"}</Title>
        {message ? <Body role="alert">{message}</Body> : null}
        {busy ? <Body role="status">جارٍ التحقق…</Body> : null}
        {!busy && !isSettings && flow?.state === "choose_method" ? (
          <>
            <Field
              label="البريد الإلكتروني"
              keyboardType="email-address"
              autoCapitalize="none"
              autoComplete="email"
              value={email}
              onChangeText={setEmail}
            />
            <Button
              variant="primary"
              disabled={!email.trim()}
              onPress={() => void send()}
            >
              إرسال رمز الاستعادة
            </Button>
          </>
        ) : null}
        {!busy && !isSettings && flow?.state === "sent_email" ? (
          <>
            <Body>إذا كان البريد مرتبطًا بحساب، سيصلك رمز الاستعادة.</Body>
            <Body color="warning" role="alert">
              عند التحقق من الرمز ستنتهي الجلسات الأخرى فورًا، حتى لو لم تُكمل
              تغيير كلمة المرور.
            </Body>
            <Field
              label="رمز الاستعادة"
              keyboardType="number-pad"
              value={code}
              onChangeText={setCode}
            />
            <Button
              variant="primary"
              disabled={!/^\d{6,12}$/.test(code)}
              onPress={() => void verify()}
            >
              التحقق من الرمز
            </Button>
          </>
        ) : null}
        {!busy && isSettings && settings && !done ? (
          <>
            <Body>الحساب الجاري استعادته</Body>
            <Body>{settings.email}</Body>
            <Field
              label="كلمة المرور الجديدة"
              secureTextEntry
              autoComplete="new-password"
              value={password}
              onChangeText={setPassword}
            />
            <Field
              label="تأكيد كلمة المرور"
              secureTextEntry
              autoComplete="new-password"
              value={confirm}
              onChangeText={setConfirm}
              error={
                confirm && confirm !== password
                  ? "كلمتا المرور غير متطابقتين."
                  : undefined
              }
            />
            <Button
              variant="primary"
              disabled={!password || password !== confirm}
              onPress={() => void save()}
            >
              حفظ كلمة المرور
            </Button>
          </>
        ) : null}
        {done ? (
          <Body role="status">
            {uncertain
              ? "لم يتأكد تغيير كلمة المرور. جرّب تسجيل الدخول للتحقق."
              : "تم تغيير كلمة المرور. سجّل الدخول بكلمة المرور الجديدة."}
          </Body>
        ) : null}
        {pendingLogout && !busy ? (
          <Button variant="primary" onPress={() => void retryLogout()}>
            إعادة إنهاء جلسة الاستعادة
          </Button>
        ) : null}
        {!pendingLogout ? (
          <Button
            variant="ghost"
            disabled={busy}
            onPress={() => window.location.assign(done ? "/" : "/recovery")}
          >
            {done ? "متابعة" : "البدء من جديد"}
          </Button>
        ) : null}
        {!done && !pendingLogout ? (
          <Button
            variant="ghost"
            disabled={busy}
            onPress={() => window.location.assign("/")}
          >
            العودة إلى التطبيق
          </Button>
        ) : null}
      </Stack>
    </ScrollView>
  );
}
