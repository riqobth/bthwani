import { useCallback, useEffect, useRef, useState } from "react";
import { Platform, Share, Text } from "react-native";
import { useDesignTheme } from "@bthwani/ui/theme";
import type { productClient, Session, StaffRole } from "@bthwani/api-client";
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
import { useStaffCommand, type StaffCommand } from "./staff-command";

type Client = ReturnType<typeof productClient>;
type Invitation = Awaited<ReturnType<Client["myStoreInvitations"]>>[number];
const labels: Record<StaffRole, string> = {
  manager: "مدير متجر",
  orders: "إدارة الطلبات",
  catalog: "إدارة المنتجات",
};

export function StoreInvitationInbox({
  client,
  session,
  disabled,
  onChanged,
}: {
  client: Client;
  session: Session;
  disabled: boolean;
  onChanged: () => void;
}) {
  const theme = useDesignTheme();
  const [copyStatus, setCopyStatus] = useState("");
  const [code, setCode] = useState("");
  const [codeError, setCodeError] = useState(false);
  const codeGeneration = useRef(0);
  const loadCode = useCallback(async () => {
    const n = ++codeGeneration.current;
    setCode("");
    setCodeError(false);
    try {
      const result = await client.myStaffInvitationCode(session);
      if (n === codeGeneration.current) setCode(result.code);
    } catch {
      if (n === codeGeneration.current) setCodeError(true);
    }
  }, [client, session]);
  async function shareCode() {
    if (!code) return;
    try {
      if (Platform.OS === "web") {
        await navigator.clipboard.writeText(code);
        setCopyStatus("تم نسخ رمز الدعوة.");
      } else {
        await Share.share({ message: code });
        setCopyStatus("");
      }
    } catch {
      setCopyStatus("يمكنك تحديد رمز الدعوة ونسخه يدويًا.");
    }
  }
  const [rows, setRows] = useState<Invitation[] | null>(null);
  const [error, setError] = useState("");
  const [review, setReview] = useState<{ id: string; accept: boolean } | null>(
    null,
  );
  const [open, setOpen] = useState(false);
  const generation = useRef(0);
  const load = useCallback(async () => {
    const n = ++generation.current;
    setError("");
    setReview(null);
    try {
      const result = await client.myStoreInvitations(session);
      if (n === generation.current) setRows(result);
    } catch {
      if (n === generation.current) {
        setRows(null);
        setError("تعذّر تحميل دعوات المتاجر.");
      }
    }
  }, [client, session]);
  useEffect(() => {
    void load();
    return () => {
      generation.current++;
    };
  }, [load]);
  async function send(command: StaffCommand) {
    if (command.kind !== "decide") throw Error("Invalid command");
    await client.decideStoreInvitation(session, command.invitationId, {
      requestId: command.requestId,
      expectedRevision: command.expectedRevision,
      accept: command.accept,
    });
  }
  const command = useStaffCommand(
    client.context(session),
    "inbox",
    send,
    async () => {
      await load();
      onChanged();
    },
  );
  const pending = rows?.filter((row) => row.status === "pending") ?? [];
  const showCode = open || pending.length > 0 || !!command.pending || !!error;
  useEffect(() => {
    if (showCode) void loadCode();
    else {
      codeGeneration.current++;
      setCode("");
    }
    return () => {
      codeGeneration.current++;
    };
  }, [showCode, loadCode]);
  return (
    <Stack gap="sm" testID="merchant-invitation-inbox">
      <Button
        variant="secondary"
        expanded={open || pending.length > 0 || !!command.pending}
        disabled={disabled}
        onPress={() => setOpen((v) => !v)}
      >
        {"دعوات المتاجر" + (pending.length ? " · " + pending.length : "")}
      </Button>
      {open || pending.length > 0 || !!command.pending || !!error ? (
        <Card padding="md" gap="sm">
          <SectionTitle>دعوات المتاجر</SectionTitle>
          <Body color="muted">
            شارك رمز الدعوة الخاص بك مع مالك المتجر الذي تريد العمل معه.
          </Body>
          {code ? (
            <>
              <Text selectable style={{ color: theme.text }}>
                {code}
              </Text>
              <Button variant="secondary" onPress={() => void shareCode()}>
                {Platform.OS === "web" ? "نسخ رمز الدعوة" : "مشاركة رمز الدعوة"}
              </Button>
            </>
          ) : codeError ? (
            <Button variant="secondary" onPress={() => void loadCode()}>
              إعادة تحميل رمز الدعوة
            </Button>
          ) : (
            <Body role="status">جارٍ تحميل رمز الدعوة…</Body>
          )}
          {copyStatus ? <Body role="status">{copyStatus}</Body> : null}
          {error ? (
            <Banner tone="warning" role="alert">
              {error}
            </Banner>
          ) : null}
          {command.message ? (
            <Banner tone="info" role="status">
              {command.message}
            </Banner>
          ) : null}
          {command.pending === "unavailable" ? (
            <Banner tone="warning" role="alert">
              تعذّر فتح سجل المحاولات.
            </Banner>
          ) : command.pending ? (
            <Stack gap="xs">
              <Body role="alert">توجد محاولة لم تتأكد نتيجتها.</Body>
              <Button
                disabled={disabled || command.busy}
                onPress={() =>
                  void command.execute(command.pending as StaffCommand)
                }
              >
                إعادة تأكيد المحاولة نفسها
              </Button>
            </Stack>
          ) : null}
          {!rows ? (
            <Body role="status" color="muted">
              الدعوات غير متاحة حاليًا.
            </Body>
          ) : !pending.length ? (
            <Body color="muted">لا توجد دعوات بانتظار القبول.</Body>
          ) : (
            pending.map((row) => (
              <Card key={row.id} padding="md" gap="sm">
                <Row gap="sm" flexWrap="wrap">
                  <Body emphasis="strong">{"متجر #" + row.storeId}</Body>
                  <Badge tone="accent">{labels[row.role]}</Badge>
                </Row>
                <Body>
                  {"تنتهي الدعوة · " +
                    new Date(row.invitationExpiresAt).toLocaleString("ar")}
                </Body>
                <Body color="muted">
                  {"مدة الصلاحية بعد القبول · " +
                    (row.accessSeconds / 60).toLocaleString("ar") +
                    " دقيقة"}
                </Body>
                {review && review.id === row.id ? (
                  <Stack gap="xs">
                    <Body role="alert">
                      {review.accept
                        ? "تأكيد قبول الصلاحية المحددة لهذا المتجر؟"
                        : "تأكيد رفض الدعوة؟"}
                    </Body>
                    <Button
                      disabled={disabled || command.busy || !command.available}
                      onPress={() =>
                        void command.execute({
                          kind: "decide",
                          requestId: command.createId(),
                          invitationId: row.id,
                          expectedRevision: row.revision,
                          accept: review.accept,
                        })
                      }
                    >
                      تأكيد القرار
                    </Button>
                    <Button variant="ghost" onPress={() => setReview(null)}>
                      إلغاء
                    </Button>
                  </Stack>
                ) : (
                  <Row gap="sm" flexWrap="wrap">
                    <Button
                      disabled={disabled || !command.available}
                      onPress={() => setReview({ id: row.id, accept: true })}
                    >
                      قبول الدعوة
                    </Button>
                    <Button
                      variant="secondary"
                      disabled={disabled || !command.available}
                      onPress={() => setReview({ id: row.id, accept: false })}
                    >
                      رفض الدعوة
                    </Button>
                  </Row>
                )}
              </Card>
            ))
          )}
          <Button
            variant="ghost"
            disabled={disabled || command.busy}
            onPress={() => void load()}
          >
            تحديث الدعوات
          </Button>
        </Card>
      ) : null}
    </Stack>
  );
}
