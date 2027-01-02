import { useEffect, useRef, useState } from "react";
import type { productClient, Session, StaffRole } from "@bthwani/api-client";
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  Field,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
import { useStaffCommand, type StaffCommand } from "./staff-command";
import { validStaffInvitationToken } from "./staff-invitation-token";

type Client = ReturnType<typeof productClient>;
type Preview = Awaited<ReturnType<Client["previewStoreInvitation"]>>;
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
  const [open, setOpen] = useState(false);
  const [token, setToken] = useState("");
  const [preview, setPreview] = useState<Preview | null>(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);
  const generation = useRef(0);
  useEffect(
    () => () => {
      generation.current++;
    },
    [],
  );
  const normalized = token.trim();
  async function inspect() {
    if (!validStaffInvitationToken(normalized)) return;
    const n = ++generation.current;
    setLoading(true);
    setError("");
    setPreview(null);
    try {
      const result = await client.previewStoreInvitation(session, normalized);
      if (n === generation.current) setPreview(result);
    } catch {
      if (n === generation.current)
        setError("تعذّرت مراجعة الدعوة. تحقق من الرمز أو اطلب دعوة جديدة.");
    } finally {
      if (n === generation.current) setLoading(false);
    }
  }
  async function send(command: StaffCommand) {
    if (command.kind !== "claim" || !validStaffInvitationToken(normalized))
      throw Error("Invalid command");
    await client.claimStoreInvitation(session, {
      requestId: command.requestId,
      token: normalized,
      expectedRevision: command.expectedRevision,
      accept: command.accept,
    });
    setToken("");
    setPreview(null);
    setError("");
  }
  const command = useStaffCommand(
    client.context(session),
    "inbox",
    send,
    async () => {
      onChanged();
    },
  );
  const pending = command.pending;
  function changeToken(value: string) {
    generation.current++;
    setLoading(false);
    setToken(value);
    setPreview(null);
    setError("");
  }
  function decide(accept: boolean) {
    if (!preview || !validStaffInvitationToken(normalized)) return;
    void command.execute({
      kind: "claim",
      requestId: command.createId(),
      expectedRevision: preview.revision,
      accept,
    });
  }
  const hasPendingCommand = !!pending && pending !== "unavailable";
  return (
    <Stack gap="sm" width={open || hasPendingCommand ? "100%" : undefined} testID="merchant-invitation-inbox">
      <Stack alignSelf="flex-start">
      <Button
        compact
        variant="tonal"
        expanded={open || hasPendingCommand}
        disabled={disabled}
        onPress={() => {
          if (open && !hasPendingCommand) {
            changeToken("");
          }
          setOpen((v) => !v);
        }}
      >
        دعوات المتاجر
      </Button>
      </Stack>
      {open || hasPendingCommand ? (
        <Card padding="md" gap="sm">
          <SectionTitle>مراجعة دعوة متجر</SectionTitle>
          <Body color="muted">
            أدخل الرمز الخاص الذي أرسله مالك المتجر. راجع المتجر والدور قبل
            اتخاذ القرار.
          </Body>
          <Field
            label="رمز الدعوة"
            value={token}
            secureTextEntry
            autoCapitalize="none"
            autoCorrect={false}
            disabled={disabled || command.busy}
            onChangeText={changeToken}
          />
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
          {pending === "unavailable" ? (
            <Banner tone="warning" role="alert">
              تعذّر فتح سجل المحاولات لهذا الحساب.
            </Banner>
          ) : pending ? (
            <Stack gap="xs">
              <Body role="alert">
                لم تتأكد نتيجة القرار. أدخل الرمز نفسه لإعادة تأكيد المحاولة.
              </Body>
              <Button
                disabled={
                  disabled ||
                  command.busy ||
                  !validStaffInvitationToken(normalized)
                }
                onPress={() => void command.execute(pending)}
              >
                إعادة تأكيد المحاولة نفسها
              </Button>
            </Stack>
          ) : (
            <>
              <Button
                variant="secondary"
                disabled={
                  disabled ||
                  command.busy ||
                  loading ||
                  !validStaffInvitationToken(normalized)
                }
                onPress={() => void inspect()}
              >
                {loading ? "جارٍ مراجعة الدعوة" : "مراجعة الدعوة"}
              </Button>
              {preview ? (
                <Card padding="md" gap="sm">
                  <Row gap="sm" flexWrap="wrap">
                    <Body emphasis="strong">{preview.storeName}</Body>
                    <Badge tone="accent">{labels[preview.role]}</Badge>
                  </Row>
                  <Body>
                    {"تنتهي الدعوة · " +
                      new Date(preview.invitationExpiresAt).toLocaleString(
                        "ar",
                      )}
                  </Body>
                  <Body color="muted">
                    {"مدة الصلاحية بعد القبول · " +
                      (preview.accessSeconds / 60).toLocaleString("ar") +
                      " دقيقة"}
                  </Body>
                  <Row gap="sm" flexWrap="wrap">
                    <Button
                      disabled={disabled || command.busy || !command.available}
                      onPress={() => decide(true)}
                    >
                      قبول الدعوة
                    </Button>
                    <Button
                      variant="secondary"
                      disabled={disabled || command.busy || !command.available}
                      onPress={() => decide(false)}
                    >
                      رفض الدعوة
                    </Button>
                  </Row>
                </Card>
              ) : null}
            </>
          )}
        </Card>
      ) : null}
    </Stack>
  );
}
