import { useCallback, useEffect, useRef, useState } from "react";
import {
  parseIntegerInput,
  type productClient,
  type Session,
  type StaffRole,
} from "@bthwani/api-client";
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
  Title,
} from "@bthwani/ui/components";
import { useStaffCommand, type StaffCommand } from "./staff-command";

type Client = ReturnType<typeof productClient>;
type Invitation = Awaited<ReturnType<Client["staffInvitations"]>>[number];
const labels: Record<StaffRole, string> = {
  manager: "مدير متجر",
  orders: "إدارة الطلبات",
  catalog: "إدارة المنتجات",
};
const statuses: Record<Invitation["status"], string> = {
  pending: "بانتظار القبول",
  accepted: "مقبولة",
  declined: "مرفوضة",
  revoked: "مسحوبة",
  expired: "منتهية",
};
const date = (value: string) => new Date(value).toLocaleString("ar");

export function StoreStaffPanel({
  client,
  session,
  storeId,
  disabled = false,
  active = true,
}: {
  client: Client;
  session: Session;
  storeId: number;
  disabled?: boolean;
  active?: boolean;
}) {
  return (
    <StaffEditor
      key={client.context(session) + ":" + storeId}
      {...{ client, session, storeId, disabled, active }}
    />
  );
}
function StaffEditor({
  client,
  session,
  storeId,
  disabled,
  active,
}: {
  client: Client;
  session: Session;
  storeId: number;
  disabled: boolean;
  active: boolean;
}) {
  const [rows, setRows] = useState<Invitation[] | null>(null);
  const [policy, setPolicy] = useState<Awaited<
    ReturnType<Client["storeStaffInvitationPolicy"]>
  > | null>(null);
  const [error, setError] = useState("");
  const [person, setPerson] = useState("");
  const [role, setRole] = useState<StaffRole>("manager");
  const [inviteMinutes, setInviteMinutes] = useState("60");
  const [accessMinutes, setAccessMinutes] = useState("1440");
  const [revoke, setRevoke] = useState<string | null>(null);
  const generation = useRef(0);
  const load = useCallback(async () => {
    const n = ++generation.current;
    setRows(null);
    setPolicy(null);
    setError("");
    setRevoke(null);
    try {
      const [invitations, rules] = await Promise.all([
        client.staffInvitations(session, storeId),
        client.storeStaffInvitationPolicy(session, storeId),
      ]);
      if (n !== generation.current) return;
      setRows(invitations);
      setPolicy(rules);
      if (rules.roles[0])
        setRole(rules.roles.includes("manager") ? "manager" : rules.roles[0]);
      setInviteMinutes(
        String(
          Math.max(
            1,
            Math.min(60, Math.floor(rules.maximumInvitationSeconds / 60)),
          ),
        ),
      );
      setAccessMinutes(
        String(
          Math.max(
            1,
            Math.min(1440, Math.floor(rules.maximumAccessSeconds / 60)),
          ),
        ),
      );
    } catch {
      if (n === generation.current)
        setError("تعذّر تحميل دعوات الموظفين أو سياسة التفويض.");
    }
  }, [client, session, storeId]);
  useEffect(() => {
    if (active) void load();
    return () => {
      generation.current++;
    };
  }, [active, load]);
  async function send(command: StaffCommand) {
    if (command.kind === "invite") {
      await client.inviteStoreStaff(session, storeId, {
        requestId: command.requestId,
        recipientCode: command.recipientCode,
        role: command.role,
        invitationSeconds: command.invitationSeconds,
        accessSeconds: command.accessSeconds,
      });
      setPerson("");
    } else if (command.kind === "revoke") {
      await client.revokeStoreInvitation(
        session,
        storeId,
        command.invitationId,
        {
          requestId: command.requestId,
          expectedRevision: command.expectedRevision,
        },
      );
    } else throw Error("Invalid command");
  }
  const command = useStaffCommand(client.context(session), storeId, send, load);
  const recipientCode = person.trim().toLowerCase();
  const validRecipient =
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(
      recipientCode,
    );
  const inviteMins = parseIntegerInput(inviteMinutes, 1, 43200);
  const accessMins = parseIntegerInput(accessMinutes, 1, 525600);
  const locked =
    disabled || command.busy || !command.available || !rows || !policy;
  const pending = command.pending;
  if (!active) return null;
  return (
    <Stack gap="lg" testID="merchant-staff-panel">
      <Title>موظفو المتجر</Title>
      <Body color="muted">
        أرسل دعوة محددة المدة والدور. تبدأ صلاحية الموظف بعد قبولها من حسابه.
      </Body>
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
        <Stack gap="sm">
          <Body role="alert">توجد محاولة لم تتأكد نتيجتها.</Body>
          <Button
            disabled={disabled || command.busy}
            onPress={() => void command.execute(pending)}
          >
            إعادة تأكيد المحاولة نفسها
          </Button>
        </Stack>
      ) : null}
      <Card padding="lg" gap="md">
        <SectionTitle>دعوة موظف</SectionTitle>
        {policy && policy.version > 0 ? (
          <>
            <Body color="muted">
              الحد الأقصى للدعوة ·{" "}
              {Math.floor(policy.maximumInvitationSeconds / 60)} دقيقة
            </Body>
            <Body color="muted">
              الحد الأقصى للصلاحية ·{" "}
              {Math.floor(policy.maximumAccessSeconds / 60)} دقيقة
            </Body>
            <Field
              label="رمز دعوة الموظف"
              value={person}
              autoCapitalize="none"
              autoCorrect={false}
              disabled={locked}
              onChangeText={setPerson}
            />
            <Row gap="xs" flexWrap="wrap">
              {policy.roles.map((option) => (
                <Button
                  key={option}
                  compact
                  selected={role === option}
                  variant={role === option ? "tonal" : "secondary"}
                  disabled={locked}
                  onPress={() => setRole(option)}
                >
                  {labels[option]}
                </Button>
              ))}
            </Row>
            <Field
              label="مدة صلاحية الدعوة بالدقائق"
              value={inviteMinutes}
              keyboardType="number-pad"
              disabled={locked}
              onChangeText={setInviteMinutes}
            />
            <Field
              label="مدة صلاحية الموظف بالدقائق"
              value={accessMinutes}
              keyboardType="number-pad"
              disabled={locked}
              onChangeText={setAccessMinutes}
            />
            <Button
              variant="primary"
              disabled={
                locked ||
                !validRecipient ||
                inviteMins === null ||
                accessMins === null ||
                !policy.roles.includes(role) ||
                inviteMins * 60 > policy.maximumInvitationSeconds ||
                accessMins * 60 > policy.maximumAccessSeconds
              }
              onPress={() => {
                if (
                  validRecipient &&
                  inviteMins !== null &&
                  accessMins !== null
                )
                  void command.execute({
                    kind: "invite",
                    requestId: command.createId(),
                    recipientCode,
                    role,
                    invitationSeconds: inviteMins * 60,
                    accessSeconds: accessMins * 60,
                  });
              }}
            >
              إرسال الدعوة
            </Button>
          </>
        ) : (
          <Body role="status" color="muted">
            سياسة الدعوات غير متاحة.
          </Body>
        )}
      </Card>
      <Card padding="lg" gap="md">
        <Row alignItems="center" justifyContent="space-between" flexWrap="wrap">
          <SectionTitle>الدعوات والصلاحيات</SectionTitle>
          <Button
            variant="ghost"
            disabled={command.busy || disabled}
            onPress={() => void load()}
          >
            تحديث الدعوات
          </Button>
        </Row>
        {!rows ? (
          <Body role="status" color="muted">
            قائمة الدعوات غير متاحة حاليًا.
          </Body>
        ) : !rows.length ? (
          <Body color="muted">لا توجد دعوات لهذا المتجر.</Body>
        ) : (
          rows.map((row) => (
            <Card key={row.id} padding="md" gap="sm">
              <Row gap="sm" flexWrap="wrap">
                <Body emphasis="strong">{"موظف #" + row.personId}</Body>
                <Badge tone="accent">{labels[row.role]}</Badge>
                <Badge tone={row.status === "accepted" ? "success" : "neutral"}>
                  {statuses[row.status]}
                </Badge>
              </Row>
              <Body color="muted">
                {"تنتهي الدعوة · " + date(row.invitationExpiresAt)}
              </Body>
              {row.accessExpiresAt ? (
                <Body color="muted">
                  {"تنتهي الصلاحية · " + date(row.accessExpiresAt)}
                </Body>
              ) : null}
              {["pending", "accepted"].includes(row.status) ? (
                revoke === row.id ? (
                  <Stack gap="xs">
                    <Body role="alert">
                      تأكيد سحب الدعوة والصلاحية المرتبطة بها؟
                    </Body>
                    <Button
                      variant="danger"
                      disabled={locked}
                      onPress={() => {
                        setRevoke(null);
                        void command.execute({
                          kind: "revoke",
                          requestId: command.createId(),
                          invitationId: row.id,
                          expectedRevision: row.revision,
                        });
                      }}
                    >
                      تأكيد السحب
                    </Button>
                    <Button variant="ghost" onPress={() => setRevoke(null)}>
                      إلغاء
                    </Button>
                  </Stack>
                ) : (
                  <Button
                    variant="ghost"
                    disabled={locked}
                    onPress={() => setRevoke(row.id)}
                  >
                    سحب الدعوة والصلاحية
                  </Button>
                )
              ) : null}
            </Card>
          ))
        )}
      </Card>
    </Stack>
  );
}
