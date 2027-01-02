import { useCallback, useEffect, useRef, useState } from "react";
import { Platform, Share, Text } from "react-native";
import { useDesignTheme } from "@bthwani/ui/theme";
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
  pending: "بانتظار أول دخول وقبول الدعوة",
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
  const [showInvite, setShowInvite] = useState(false);
  const theme = useDesignTheme();
  const [secret, setSecret] = useState<{
    id: string;
    token: string | null;
  } | null>(null);
  const [shareStatus, setShareStatus] = useState("");
  async function shareInvitation() {
    if (!secret?.token) return;
    try {
      if (Platform.OS === "web") {
        await navigator.clipboard.writeText(secret.token);
        setShareStatus("تم نسخ رمز الدعوة.");
      } else {
        await Share.share({ message: secret.token });
      }
    } catch {
      setShareStatus("يمكنك تحديد الرمز ونسخه يدويًا.");
    }
  }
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
    if (!active) {
      setSecret(null);
      setShareStatus("");
    }
  }, [active]);
  useEffect(() => {
    if (active) void load();
    return () => {
      generation.current++;
    };
  }, [active, load]);
  async function send(command: StaffCommand) {
    if (command.kind === "invite") {
      const result = await client.inviteStoreStaff(session, storeId, {
        requestId: command.requestId,
        role: command.role,
        invitationSeconds: command.invitationSeconds,
        accessSeconds: command.accessSeconds,
      });
      setSecret({ id: result.invitation.id, token: result.token });
      setShareStatus("");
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
      setSecret(null);
      setShareStatus("");
    } else throw Error("Invalid command");
  }
  const command = useStaffCommand(client.context(session), storeId, send, load);
  const inviteMins = parseIntegerInput(inviteMinutes, 1, 43200);
  const accessMins = parseIntegerInput(accessMinutes, 1, 525600);
  const locked =
    disabled || command.busy || !command.available || !rows || !policy;
  const pending = command.pending;
  if (!active) return null;
  return (
    <Stack gap="lg" testID="merchant-staff-panel">
      <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
        <Stack gap="xxs" flex={1}>
          <Title>موظفو المتجر</Title>
          <Body size="caption" color="muted">
            أرسل دعوة محددة المدة والدور. تبدأ صلاحية الموظف بعد قبولها من حسابه.
          </Body>
        </Stack>
        <Button compact variant={showInvite ? "secondary" : "primary"} expanded={showInvite} onPress={() => setShowInvite((v) => !v)}>
          {showInvite ? "إغلاق النموذج" : "+ دعوة موظف"}
        </Button>
      </Row>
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
      {showInvite ? <Card padding="lg" gap="md">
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
            <Body color="muted">
              أنشئ رمزًا لمرة واحدة وأرسله للموظف عبر قناة خاصة موثوقة. يستطيع
              الموظف التسجيل ثم مراجعة الدعوة وقبولها.
            </Body>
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
                inviteMins === null ||
                accessMins === null ||
                !policy.roles.includes(role) ||
                inviteMins * 60 > policy.maximumInvitationSeconds ||
                accessMins * 60 > policy.maximumAccessSeconds
              }
              onPress={() => {
                if (inviteMins !== null && accessMins !== null)
                  void command.execute({
                    kind: "invite",
                    requestId: command.createId(),
                    role,
                    invitationSeconds: inviteMins * 60,
                    accessSeconds: accessMins * 60,
                  });
              }}
            >
              إنشاء رمز الدعوة
            </Button>
          </>
        ) : (
          <Body role="status" color="muted">
            سياسة الدعوات غير متاحة.
          </Body>
        )}
      </Card> : null}
      {secret ? (
        <Card padding="lg" gap="md">
          <SectionTitle>رمز الدعوة</SectionTitle>
          {secret.token ? (
            <>
              <Body color="muted">
                شارك الرمز بشكل خاص مع الموظف المقصود. يستطيع حامل الرمز طلب
                قبول الدعوة.
              </Body>
              <Text
                selectable
                style={{ color: theme.text }}
              >
                {secret.token}
              </Text>
              <Button
                variant="secondary"
                onPress={() => void shareInvitation()}
              >
                {Platform.OS === "web" ? "نسخ الرمز" : "مشاركة الرمز"}
              </Button>
              {shareStatus ? <Body role="status">{shareStatus}</Body> : null}
            </>
          ) : (
            <Banner tone="warning" role="alert">
              أُنشئت الدعوة، لكن الرمز لم يعد متاحًا. اسحب الدعوة وأنشئ دعوة جديدة
              لمشاركة رمزها.
            </Banner>
          )}
          <Button
            variant="ghost"
            onPress={() => {
              setSecret(null);
              setShareStatus("");
            }}
          >
            إخفاء الرمز
          </Button>
        </Card>
      ) : null}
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
            <Card key={row.id} testID={"staff-invitation-" + row.id} padding="md" gap="sm">
              <Row gap="sm" flexWrap="wrap">
                <Body emphasis="strong">
                  {row.personId
                    ? "موظف #" + row.personId
                    : "دعوة لم تُربط بحساب بعد"}
                </Body>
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
