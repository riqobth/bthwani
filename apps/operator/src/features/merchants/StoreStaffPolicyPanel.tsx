import { useCallback, useEffect, useRef, useState } from "react";
import {
  Alert,
  Button,
  Card,
  Checkbox,
  Form,
  Input,
  Modal,
  Space,
  Tag,
  Typography,
} from "antd";
import {
  parseIntegerInput,
  ServiceError,
  type productClient,
  type Session,
} from "@bthwani/api-client";
import { OperatorWriteScope } from "../session/OperatorWriteScope";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";

type Role = "manager" | "orders" | "catalog";
type Policy = {
  version: number;
  roles: Role[];
  maximumInvitationSeconds: number;
  maximumAccessSeconds: number;
};
type Command = Omit<Policy, "version"> & {
  requestId: string;
  expectedVersion: number;
};
type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  active: boolean;
  onUnauthorized: () => void;
  onForbidden: () => void;
};
const roles: Role[] = ["manager", "orders", "catalog"];
const labels: Record<Role, string> = {
  manager: "مدير المتجر",
  orders: "إدارة الطلبات",
  catalog: "إدارة المنتجات",
};
const limits = { invitation: 2592000, access: 31536000 };
function validCommand(value: unknown): value is Command {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const c = value as Command;
  return (
    Object.keys(c).length === 5 &&
    typeof c.requestId === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(
      c.requestId,
    ) &&
    c.requestId !== "00000000-0000-0000-0000-000000000000" &&
    Number.isSafeInteger(c.expectedVersion) &&
    c.expectedVersion >= 0 &&
    Array.isArray(c.roles) &&
    c.roles.length <= 3 &&
    new Set(c.roles).size === c.roles.length &&
    c.roles.every((r) => roles.includes(r)) &&
    (c.roles.length === 0
      ? c.maximumInvitationSeconds === 0 && c.maximumAccessSeconds === 0
      : Number.isSafeInteger(c.maximumInvitationSeconds) &&
        c.maximumInvitationSeconds >= 60 &&
        c.maximumInvitationSeconds <= limits.invitation &&
        Number.isSafeInteger(c.maximumAccessSeconds) &&
        c.maximumAccessSeconds >= 60 &&
        c.maximumAccessSeconds <= limits.access)
  );
}
function key(scope: string) {
  return `bthwani.store-staff-policy.v1.${scope}`;
}
function pending(scope: string): Command | null {
  const raw = localStorage.getItem(key(scope));
  if (raw === null) return null;
  const value: unknown = JSON.parse(raw);
  if (!validCommand(value)) throw new Error("Invalid checkpoint");
  return value;
}
export function StoreStaffPolicySummary({ policy }: { policy: Policy }) {
  return (
    <Space orientation="vertical" size="small">
      <Typography.Text>
        الإصدار {policy.version} ·{" "}
        {policy.roles.length
          ? policy.roles.map((r) => labels[r]).join("، ")
          : "الدعوات متوقفة"}
      </Typography.Text>
      {policy.roles.length ? (
        <Typography.Text type="secondary">
          أقصى مدة للدعوة {policy.maximumInvitationSeconds} ثانية · أقصى مدة
          للوصول {policy.maximumAccessSeconds} ثانية
        </Typography.Text>
      ) : null}
    </Space>
  );
}
export function StoreStaffPolicyPanel(props: Props) {
  return (
    <OperatorWriteScope {...props}>
      {(scope) => <Workspace key={scope} {...props} scope={scope} />}
    </OperatorWriteScope>
  );
}
function Workspace({
  client,
  session,
  scope,
  onUnauthorized,
  onForbidden,
}: Props & { scope: string }) {
  const { handle } = useOperatorScopedAccess(
    client,
    session,
    onUnauthorized,
    onForbidden,
  );
  const [policy, setPolicy] = useState<Policy>(),
    [saved, setSaved] = useState<Command | null>(null);
  const [draft, setDraft] = useState<{
    roles: Role[];
    invitation: string;
    access: string;
    base: number;
  }>();
  const [review, setReview] = useState<Command | null>(null),
    [busy, setBusy] = useState(false);
  const [error, setError] = useState(""),
    [notice, setNotice] = useState("");
  const generation = useRef(0),
    live = useRef(true),
    writing = useRef(false);
  const load = useCallback(async () => {
    const token = ++generation.current;
    setError("");
    setPolicy(undefined);
    try {
      const checkpoint = pending(scope),
        p = await client.operatorStoreStaffPolicy(session);
      if (live.current && token === generation.current) {
        setSaved(checkpoint);
        setPolicy(p);
      }
    } catch (e) {
      if (!live.current || token !== generation.current) return;
      setSaved(null);
      setDraft(undefined);
      setReview(null);
      if (!handle(e)) setError("تعذّر تحميل السياسة أو طلب الاعتماد المحفوظ.");
    }
  }, [client, session, scope, handle]);
  useEffect(() => {
    live.current = true;
    void load();
    const refresh = () => {
      if (!writing.current) void load();
    };
    const storage = (e: StorageEvent) => {
      if (e.key === null || e.key === key(scope)) refresh();
    };
    window.addEventListener("focus", refresh);
    window.addEventListener("storage", storage);
    return () => {
      live.current = false;
      generation.current++;
      window.removeEventListener("focus", refresh);
      window.removeEventListener("storage", storage);
    };
  }, [load, scope]);
  function edit() {
    if (!policy) return;
    setDraft({
      roles: policy.roles,
      invitation: policy.maximumInvitationSeconds
        ? String(policy.maximumInvitationSeconds)
        : "",
      access: policy.maximumAccessSeconds
        ? String(policy.maximumAccessSeconds)
        : "",
      base: policy.version,
    });
    setError("");
    setNotice("");
  }
  function prepare() {
    if (!draft || !policy || saved || draft.base !== policy.version) return;
    try {
      const c: Command = {
        requestId: crypto.randomUUID(),
        expectedVersion: draft.base,
        roles: draft.roles,
        maximumInvitationSeconds: draft.roles.length
          ? (parseIntegerInput(draft.invitation, 60, limits.invitation) ?? 0)
          : 0,
        maximumAccessSeconds: draft.roles.length
          ? (parseIntegerInput(draft.access, 60, limits.access) ?? 0)
          : 0,
      };
      if (!validCommand(c)) {
        setError("راجع الأدوار والمدد ضمن الحدود المعروضة.");
        return;
      }
      setError("");
      setReview(c);
    } catch {
      setError("تعذّر إنشاء طلب اعتماد آمن.");
    }
  }
  async function publish(c: Command) {
    if (writing.current) return;
    writing.current = true;
    generation.current++;
    setBusy(true);
    setError("");
    setNotice("");
    let sent = false;
    try {
      const previous = pending(scope);
      if (previous && JSON.stringify(previous) !== JSON.stringify(c))
        throw new Error("Unresolved request");
      const raw = JSON.stringify(c);
      localStorage.setItem(key(scope), raw);
      if (localStorage.getItem(key(scope)) !== raw)
        throw new Error("Checkpoint unavailable");
      setSaved(c);
      sent = true;
      const result = await client.publishOperatorStoreStaffPolicy(session, c);
      if (
        result.version <= c.expectedVersion ||
        result.maximumInvitationSeconds !== c.maximumInvitationSeconds ||
        result.maximumAccessSeconds !== c.maximumAccessSeconds ||
        [...result.roles].sort().join() !== [...c.roles].sort().join()
      )
        throw new Error("Invalid receipt");
      if (localStorage.getItem(key(scope)) !== raw)
        throw new Error("Checkpoint changed");
      localStorage.removeItem(key(scope));
      if (!live.current) return;
      setSaved(null);
      setDraft(undefined);
      setReview(null);
      setNotice(`اعتُمد إصدار السياسة ${result.version}.`);
      await load();
    } catch (e) {
      if (!live.current) return;
      setReview(null);
      if (sent && e instanceof ServiceError && [400, 409].includes(e.status)) {
        try {
          if (localStorage.getItem(key(scope)) === JSON.stringify(c))
            localStorage.removeItem(key(scope));
        } catch {
          setError("تعذّر تنظيف الطلب المحفوظ.");
          return;
        }
        setSaved(null);
        setDraft(undefined);
        setNotice("لم يُقبل الطلب. راجع الإصدار الحالي.");
        await load();
      } else if (!handle(e))
        setError(
          sent
            ? "لم تتأكد نتيجة الاعتماد. راجع الطلب المحفوظ وأعد تأكيده."
            : "تعذّر حفظ طلب الاعتماد. لم يُرسل الطلب.",
        );
    } finally {
      writing.current = false;
      if (live.current) setBusy(false);
    }
  }
  return (
    <Card title="سياسة دعوات موظفي المتاجر" extra={<Tag>المتاجر</Tag>}>
      <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
        <Typography.Paragraph>
          تحدد السياسة الأدوار المسموحة وأقصى مدة للدعوة والوصول. يختار مالك
          المتجر مدة ضمن الحدود، ويقبل الموظف الدعوة من حسابه.
        </Typography.Paragraph>
        {error ? <Alert type="warning" title={error} /> : null}
        {notice ? <Alert type="info" title={notice} /> : null}
        {policy ? (
          <StoreStaffPolicySummary policy={policy} />
        ) : !error ? (
          <Typography.Text role="status">جارٍ تحميل السياسة…</Typography.Text>
        ) : null}
        {saved ? (
          <Alert
            type="warning"
            title="طلب اعتماد لم تتأكد نتيجته"
            action={
              <Button disabled={busy} onClick={() => setReview(saved)}>
                مراجعة الطلب المحفوظ
              </Button>
            }
          />
        ) : null}
        {!draft ? (
          <Button
            type="primary"
            disabled={!policy || busy || !!saved}
            onClick={edit}
          >
            إنشاء إصدار سياسة
          </Button>
        ) : (
          <Form layout="vertical" onFinish={prepare}>
            {draft.base !== policy?.version ? (
              <Alert
                type="warning"
                title="تغيّر الإصدار الحالي. ألغِ المسودة وراجع السياسة."
              />
            ) : null}
            <Form.Item label="الأدوار المسموحة">
              <Checkbox.Group
                aria-label="الأدوار المسموحة"
                value={draft.roles}
                disabled={busy || !!saved}
                options={roles.map((r) => ({ label: labels[r], value: r }))}
                onChange={(values) =>
                  setDraft({
                    ...draft,
                    roles: roles.filter((r) => values.includes(r)),
                  })
                }
              />
            </Form.Item>
            {draft.roles.length ? (
              <>
                <Form.Item
                  label="أقصى مدة للدعوة بالثواني (60–2592000)"
                  htmlFor="staff-invitation-seconds"
                >
                  <Input
                    id="staff-invitation-seconds"
                    inputMode="numeric"
                    value={draft.invitation}
                    disabled={busy || !!saved}
                    onChange={(e) =>
                      setDraft({ ...draft, invitation: e.target.value })
                    }
                  />
                </Form.Item>
                <Form.Item
                  label="أقصى مدة للوصول بالثواني (60–31536000)"
                  htmlFor="staff-access-seconds"
                >
                  <Input
                    id="staff-access-seconds"
                    inputMode="numeric"
                    value={draft.access}
                    disabled={busy || !!saved}
                    onChange={(e) =>
                      setDraft({ ...draft, access: e.target.value })
                    }
                  />
                </Form.Item>
              </>
            ) : (
              <Typography.Text type="secondary">
                إزالة جميع الأدوار توقف إصدار دعوات جديدة.
              </Typography.Text>
            )}
            <Space>
              <Button
                type="primary"
                htmlType="submit"
                disabled={!policy || busy || !!saved}
              >
                مراجعة الاعتماد
              </Button>
              <Button disabled={busy} onClick={() => setDraft(undefined)}>
                إلغاء المسودة
              </Button>
            </Space>
          </Form>
        )}
        <Button disabled={busy} onClick={() => void load()}>
          تحديث السياسة
        </Button>
      </Space>
      <Modal
        open={!!review}
        title="مراجعة سياسة دعوات الموظفين"
        onCancel={() => {
          if (!busy) setReview(null);
        }}
        footer={
          <Space>
            <Button disabled={busy} onClick={() => setReview(null)}>
              رجوع
            </Button>
            <Button
              type="primary"
              loading={busy}
              onClick={() => {
                if (review) void publish(review);
              }}
            >
              تأكيد الاعتماد
            </Button>
          </Space>
        }
      >
        {review ? (
          <StoreStaffPolicySummary
            policy={{ ...review, version: review.expectedVersion }}
          />
        ) : null}
      </Modal>
    </Card>
  );
}
