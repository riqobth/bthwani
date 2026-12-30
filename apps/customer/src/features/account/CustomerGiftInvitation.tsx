import { useState } from "react";
import { uuid } from "expo";
import { Platform, Share } from "react-native";
import {
  ServiceError,
  type ProductClient,
  type Session,
} from "@bthwani/api-client";
import {
  Body,
  Button,
  Field,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";

type Client = Pick<
  ProductClient,
  | "issueGiftCreditInvitation"
  | "claimGiftCreditInvitation"
  | "verificationStart"
  | "verificationSend"
  | "verificationComplete"
>;

function AccountVerification({
  client,
  session,
  onVerified,
}: {
  client: Client;
  session: Session;
  onVerified: () => void;
}) {
  const [email, setEmail] = useState("");
  const [code, setCode] = useState("");
  const [flow, setFlow] =
    useState<Awaited<ReturnType<Client["verificationStart"]>>>();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function send() {
    if (busy || !email.trim()) return;
    setBusy(true);
    setError("");
    try {
      const start = await client.verificationStart(session);
      setFlow(await client.verificationSend(session, start, email.trim()));
      setCode("");
    } catch {
      setError("تعذّر إرسال رمز التحقق. تحقق من البريد وأعد المحاولة.");
    } finally {
      setBusy(false);
    }
  }
  async function verify() {
    if (!flow || busy || !/^\d{6,12}$/.test(code)) return;
    setBusy(true);
    setError("");
    try {
      await client.verificationComplete(session, flow, code);
      onVerified();
    } catch {
      setError("تعذّر التحقق من الرمز. أعد المحاولة أو اطلب رمزًا جديدًا.");
    } finally {
      setBusy(false);
      setCode("");
    }
  }
  return (
    <Stack gap="sm">
      <Body>تحقق من بريد حسابك لإكمال المطالبة بالهدية.</Body>
      <Field
        label="بريد الحساب"
        value={email}
        autoCapitalize="none"
        autoCorrect={false}
        onChangeText={setEmail}
      />
      <Button
        variant="secondary"
        disabled={busy || !email.trim()}
        onPress={() => void send()}
      >
        {flow ? "إرسال رمز جديد" : "إرسال رمز التحقق"}
      </Button>
      {flow ? (
        <>
          <Field
            label="رمز التحقق"
            value={code}
            keyboardType="number-pad"
            onChangeText={setCode}
          />
          <Button
            variant="primary"
            disabled={busy || !/^\d{6,12}$/.test(code)}
            onPress={() => void verify()}
          >
            تحقق من الحساب
          </Button>
        </>
      ) : null}
      {error ? (
        <Body role="alert" color="danger">
          {error}
        </Body>
      ) : null}
    </Stack>
  );
}

export function GiftInvitationShare({
  client,
  session,
  giftId,
  disabled,
}: {
  client: Client;
  session: Session;
  giftId: number;
  disabled: boolean;
}) {
  const [token, setToken] = useState<string>();
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState("");
  async function issue() {
    if (busy) return;
    setBusy(true);
    setStatus("");
    setToken(undefined);
    try {
      const result = await client.issueGiftCreditInvitation(
        session,
        giftId,
        uuid.v4(),
      );
      if (result) setToken(result);
      else setStatus("لم يظهر رمز الدعوة. أنشئ دعوة جديدة لإبطال السابقة.");
    } catch {
      setStatus("تعذّر تأكيد الدعوة. أنشئ دعوة جديدة لإبطال السابقة.");
    } finally {
      setBusy(false);
    }
  }
  async function share() {
    if (!token) return;
    const message =
      "سجّل حسابك في بثواني، ثم افتح أرصدة الهدايا وألصق رمز الدعوة التالي للمطالبة بها: " +
      token;
    try {
      if (Platform.OS === "web") {
        await navigator.clipboard.writeText(message);
        setStatus("تم نسخ الدعوة.");
      } else {
        await Share.share({ message });
      }
    } catch {
      setStatus("يمكنك تحديد رمز الدعوة ونسخه يدويًا.");
    }
  }
  return (
    <Stack gap="sm">
      <Body color="muted">
        أرسل دعوة للمستلم ليسجّل حسابه. تجديد الدعوة يبطل الرمز السابق. لن يُخصم
        أي مبلغ قبل تأكيدك.
      </Body>
      <Button
        variant="secondary"
        disabled={disabled || busy}
        onPress={() => void issue()}
      >
        {token ? "تجديد الدعوة" : "إنشاء أو تجديد دعوة المستلم"}
      </Button>
      {token ? (
        <>
          <Field label="رمز دعوة المستلم" value={token} readOnly />
          <Button
            variant="secondary"
            disabled={disabled}
            onPress={() => void share()}
          >
            {Platform.OS === "web" ? "نسخ الدعوة" : "مشاركة الدعوة"}
          </Button>
        </>
      ) : null}
      {status ? <Body role="status">{status}</Body> : null}
    </Stack>
  );
}

export function GiftInvitationClaim({
  client,
  session,
  disabled,
}: {
  client: Client;
  session: Session;
  disabled: boolean;
}) {
  const [token, setToken] = useState("");
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState("");
  const [needsVerification, setNeedsVerification] = useState(false);
  async function claim() {
    if (busy || !/^[A-Za-z0-9_-]{43}$/.test(token.trim())) return;
    setBusy(true);
    setStatus("");
    try {
      await client.claimGiftCreditInvitation(session, token.trim());
      setToken("");
      setStatus("تم ربط الدعوة بحسابك. ينتظر الرصيد تأكيد المشتري.");
    } catch (error) {
      if (error instanceof ServiceError && error.status === 403)
        setNeedsVerification(true);
      setStatus("تعذّرت المطالبة بالدعوة. تحقق من الرمز أو أعد المحاولة.");
    } finally {
      setBusy(false);
    }
  }
  return (
    <Stack
      background="surface"
      borderWidth={1}
      borderColor="border"
      radius="card"
      padding="lg"
      gap="sm"
    >
      <SectionTitle>دعوة رصيد هدية</SectionTitle>
      <Body color="muted">بعد تسجيل حسابك، ألصق الرمز الذي أرسله المشتري.</Body>
      <Field
        label="رمز دعوة الهدية"
        value={token}
        disabled={disabled || busy}
        autoCapitalize="none"
        autoCorrect={false}
        onChangeText={(value) => {
          setToken(value);
          setStatus("");
        }}
      />
      <Button
        variant="secondary"
        disabled={disabled || busy || !/^[A-Za-z0-9_-]{43}$/.test(token.trim())}
        onPress={() => void claim()}
      >
        المطالبة بالهدية
      </Button>
      {status ? <Body role="status">{status}</Body> : null}
      {needsVerification ? (
        <AccountVerification
          client={client}
          session={session}
          onVerified={() => {
            setNeedsVerification(false);
            setStatus("تم التحقق من الحساب. يمكنك المطالبة بالهدية الآن.");
          }}
        />
      ) : null}
    </Stack>
  );
}
