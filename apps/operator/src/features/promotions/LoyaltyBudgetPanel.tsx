import { useRef, useState } from "react";
import {
  Alert,
  Button,
  Card,
  Descriptions,
  Divider,
  Input,
  InputNumber,
  Select,
  Space,
  Tag,
  Typography,
} from "antd";
import {
  ServiceError,
  formatMoney,
  type CampaignBudgetResult,
  type FundingParty,
  type LoyaltyAccount,
  type LoyaltyMutationResult,
  type LoyaltyProgramScope,
  type ProductClient,
  type Session,
} from "@bthwani/api-client";
import { OperatorIcon } from "../../ui/OperatorIcon";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";

type Props = {
  client: ProductClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

const scopeOptions: { value: LoyaltyProgramScope; label: string }[] = [
  { value: "platform", label: "المنصة (platform)" },
  { value: "store", label: "متجر محدد (store)" },
];

const fundingOptions: { value: FundingParty; label: string }[] = [
  { value: "platform", label: "تمويل المنصة" },
  { value: "store", label: "تمويل المتجر" },
  { value: "shared", label: "تمويل مشترك" },
];

const fundingLabels: Record<FundingParty, string> = {
  platform: "المنصة",
  store: "المتجر",
  shared: "مشترك",
};

function newRequestId() {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID().toLowerCase();
  }
  return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (c) => {
    const r = Math.floor(Math.random() * 16);
    return (c === "x" ? r : (r & 0x3) | 0x8).toString(16);
  });
}

function errorMessage(err: unknown, notFoundText: string, conflictText: string) {
  if (err instanceof ServiceError) {
    if (err.status === 400) return "تحقق من صحة المدخلات (النطاق، المعرّفات، والقيم الصحيحة).";
    if (err.status === 403) return "لا تتوفر صلاحية لتنفيذ هذه العملية.";
    if (err.status === 404) return notFoundText;
    if (err.status === 409) return conflictText;
  }
  return "تعذر إتمام الطلب حاليًا. أعد المحاولة.";
}

export function LoyaltyBudgetPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: Props) {
  const { handle: handleScopedError } = useOperatorScopedAccess(
    client,
    session,
    onUnauthorized,
    onForbidden,
  );

  // Loyalty account lookup state
  const [scope, setScope] = useState<LoyaltyProgramScope>("platform");
  const [personId, setPersonId] = useState<number | null>(7101);
  const [storeId, setStoreId] = useState<number | null>(null);
  const [account, setAccount] = useState<LoyaltyAccount | null>(null);
  const [lookupLoading, setLookupLoading] = useState(false);
  const [lookupError, setLookupError] = useState<string | null>(null);

  // Loyalty mutation state (earn / reverse)
  const [loyaltyMode, setLoyaltyMode] = useState<"earn" | "reverse">("earn");
  const [pointsValue, setPointsValue] = useState<number | null>(50);
  const [loyaltyFunding, setLoyaltyFunding] = useState<FundingParty>("platform");
  const [loyaltyOrderId, setLoyaltyOrderId] = useState<number | null>(null);
  const [loyaltyResult, setLoyaltyResult] = useState<LoyaltyMutationResult | null>(null);
  const [loyaltyLoading, setLoyaltyLoading] = useState(false);
  const [loyaltyError, setLoyaltyError] = useState<string | null>(null);
  const loyaltyReqRef = useRef<{ signature: string; id: string } | null>(null);

  // Campaign budget state (reserve / release)
  const [budgetAction, setBudgetAction] = useState<"reserve" | "release">("reserve");
  const [campaignKey, setCampaignKey] = useState("demo-seasonal-2026");
  const [budgetOrderId, setBudgetOrderId] = useState<number | null>(1);
  const [amountMinor, setAmountMinor] = useState<number | null>(1000);
  const [budgetFunding, setBudgetFunding] = useState<FundingParty>("platform");
  const [budgetResult, setBudgetResult] = useState<CampaignBudgetResult | null>(null);
  const [budgetLoading, setBudgetLoading] = useState(false);
  const [budgetError, setBudgetError] = useState<string | null>(null);
  const budgetReqRef = useRef<{ signature: string; id: string } | null>(null);

  function getStableRequestId(
    ref: { current: { signature: string; id: string } | null },
    signature: string,
  ) {
    if (ref.current?.signature === signature) return ref.current.id;
    const id = newRequestId();
    ref.current = { signature, id };
    return id;
  }

  async function lookupAccount() {
    setLookupError(null);
    if (!personId || !Number.isSafeInteger(personId) || personId < 1) {
      setLookupError("أدخل معرّف شخص صحيحًا.");
      return;
    }
    if (scope === "store" && (!storeId || !Number.isSafeInteger(storeId) || storeId < 1)) {
      setLookupError("معرّف المتجر مطلوب عند اختيار نطاق المتجر.");
      return;
    }
    setLookupLoading(true);
    try {
      const data = await client.readLoyaltyAccount(session, {
        programScope: scope,
        personId,
        ...(scope === "store" && storeId ? { storeId } : {}),
      });
      setAccount(data);
    } catch (err) {
      setAccount(null);
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        handleScopedError(err);
      }
      setLookupError(
        errorMessage(
          err,
          "لا يوجد حساب نقاط ولاء مسجل لهذا الشخص في هذا النطاق.",
          "تعارض أثناء قراءة حساب نقاط الولاء.",
        ),
      );
    } finally {
      setLookupLoading(false);
    }
  }

  async function submitLoyaltyMutation() {
    setLoyaltyError(null);
    setLoyaltyResult(null);
    if (!personId || !Number.isSafeInteger(personId) || personId < 1) {
      setLoyaltyError("أدخل معرّف شخص صحيحًا.");
      return;
    }
    if (scope === "store" && (!storeId || !Number.isSafeInteger(storeId) || storeId < 1)) {
      setLoyaltyError("معرّف المتجر مطلوب عند اختيار نطاق المتجر.");
      return;
    }
    if (
      pointsValue === null ||
      !Number.isSafeInteger(pointsValue) ||
      pointsValue === 0 ||
      (loyaltyMode === "earn" && pointsValue < 1)
    ) {
      setLoyaltyError(
        loyaltyMode === "earn"
          ? "أدخل عدد نقاط صحيحًا موجبًا لإضافة الرصيد."
          : "أدخل فرق نقاط صحيحًا غير صفري للعكس.",
      );
      return;
    }

    const sig = JSON.stringify([
      loyaltyMode,
      scope,
      scope === "store" ? storeId : null,
      personId,
      pointsValue,
      loyaltyFunding,
      loyaltyOrderId,
    ]);
    const requestId = getStableRequestId(loyaltyReqRef, sig);

    setLoyaltyLoading(true);
    try {
      const base = {
        requestId,
        programScope: scope,
        ...(scope === "store" && storeId ? { storeId } : {}),
        personId,
        fundingParty: loyaltyFunding,
        ...(loyaltyOrderId && loyaltyOrderId > 0 ? { orderId: loyaltyOrderId } : {}),
      };
      const result =
        loyaltyMode === "earn"
          ? await client.earnLoyaltyPoints(session, { ...base, points: pointsValue })
          : await client.reverseLoyaltyPoints(session, { ...base, pointsDelta: pointsValue });
      loyaltyReqRef.current = null;
      setLoyaltyResult(result);
      setAccount(result.account);
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        handleScopedError(err);
      }
      setLoyaltyError(
        errorMessage(
          err,
          "الحساب غير موجود لتنفيذ العكس في هذا النطاق.",
          "الرصيد غير كافٍ أو يوجد تعارض مع معرّف الطلب.",
        ),
      );
    } finally {
      setLoyaltyLoading(false);
    }
  }

  async function submitBudgetMutation() {
    setBudgetError(null);
    setBudgetResult(null);
    const trimmedKey = campaignKey.trim();
    if (!trimmedKey || trimmedKey.length > 128) {
      setBudgetError("أدخل مفتاح حملة صالحًا (1 إلى 128 حرفًا).");
      return;
    }
    if (!budgetOrderId || !Number.isSafeInteger(budgetOrderId) || budgetOrderId < 1) {
      setBudgetError("أدخل معرّف طلب صحيحًا.");
      return;
    }
    if (!amountMinor || !Number.isSafeInteger(amountMinor) || amountMinor < 1) {
      setBudgetError("أدخل مبلغًا صحيحًا موجبًا بالوحدة الصغرى.");
      return;
    }

    const sig = JSON.stringify([budgetAction, trimmedKey, budgetOrderId, amountMinor, budgetFunding]);
    const requestId = getStableRequestId(budgetReqRef, sig);

    setBudgetLoading(true);
    try {
      const payload = {
        requestId,
        campaignKey: trimmedKey,
        orderId: budgetOrderId,
        amountMinor,
        fundingParty: budgetFunding,
      };
      const result =
        budgetAction === "reserve"
          ? await client.reserveCampaignBudget(session, payload)
          : await client.releaseCampaignBudget(session, payload);
      budgetReqRef.current = null;
      setBudgetResult(result);
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        handleScopedError(err);
      }
      setBudgetError(
        errorMessage(
          err,
          "لم يتم العثور على مخصص ميزانية لهذه الحملة.",
          "تجاوز حد الميزانية المتاحة للحملة أو تعارض مع معرّف الطلب.",
        ),
      );
    } finally {
      setBudgetLoading(false);
    }
  }

  const remainingMinor = budgetResult
    ? budgetResult.pool.budgetLimitMinor - budgetResult.pool.reservedMinor
    : null;

  return (
    <Card title="نقاط الولاء وسقوف ميزانية الحملات">
      <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
        <Alert
          type="info"
          showIcon
          title="نقاط الولاء أعداد صحيحة منفصلة عن الرصيد النقدي. تتم حماية ميزانية الحملات بحجز وتحرير مقيدين لمنع التجاوز."
        />

        <Typography.Title level={5} style={{ margin: 0 }}>
          استعلام وتعديل نقاط الولاء
        </Typography.Title>
        <Space wrap align="end">
          <div>
            <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
              نطاق البرنامج
            </Typography.Text>
            <Select
              aria-label="نطاق البرنامج"
              value={scope}
              options={scopeOptions}
              style={{ width: 200 }}
              onChange={(next) => {
                setScope(next);
                setAccount(null);
                setLookupError(null);
              }}
            />
          </div>
          <div>
            <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
              معرّف الشخص
            </Typography.Text>
            <InputNumber
              aria-label="معرّف الشخص"
              min={1}
              precision={0}
              value={personId}
              style={{ width: 150 }}
              onChange={(v) => setPersonId(typeof v === "number" ? v : null)}
            />
          </div>
          {scope === "store" ? (
            <div>
              <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
                معرّف المتجر
              </Typography.Text>
              <InputNumber
                aria-label="معرّف المتجر"
                min={1}
                precision={0}
                value={storeId}
                style={{ width: 150 }}
                onChange={(v) => setStoreId(typeof v === "number" ? v : null)}
              />
            </div>
          ) : null}
          <Button
            icon={<OperatorIcon name="refresh" size={16} />}
            loading={lookupLoading}
            onClick={() => void lookupAccount()}
          >
            استعلام عن رصيد النقاط
          </Button>
        </Space>

        {lookupError ? <Alert type="warning" showIcon title={lookupError} /> : null}

        {account ? (
          <Descriptions bordered size="small" column={2}>
            <Descriptions.Item label="الرصيد الحالي">
              <Typography.Text strong>{account.pointsBalance} نقطة</Typography.Text>{" "}
              <Tag color="processing">منفصلة عن النقد</Tag>
            </Descriptions.Item>
            <Descriptions.Item label="المراجعة">#{account.revision}</Descriptions.Item>
            <Descriptions.Item label="النطاق">
              {account.programScope === "platform" ? "المنصة" : `المتجر #${account.storeId}`}
            </Descriptions.Item>
            <Descriptions.Item label="معرّف الحساب">#{account.id}</Descriptions.Item>
          </Descriptions>
        ) : null}

        <Space wrap align="end">
          <div>
            <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
              نوع الحركة
            </Typography.Text>
            <Select
              aria-label="نوع حركة النقاط"
              value={loyaltyMode}
              options={[
                { value: "earn", label: "إضافة نقاط (earn)" },
                { value: "reverse", label: "عكس نقاط (reverse)" },
              ]}
              style={{ width: 190 }}
              onChange={(v) => setLoyaltyMode(v)}
            />
          </div>
          <div>
            <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
              {loyaltyMode === "earn" ? "عدد النقاط" : "فرق النقاط (+/-)"}
            </Typography.Text>
            <InputNumber
              aria-label="عدد النقاط"
              precision={0}
              min={loyaltyMode === "earn" ? 1 : undefined}
              value={pointsValue}
              style={{ width: 140 }}
              onChange={(v) => setPointsValue(typeof v === "number" ? v : null)}
            />
          </div>
          <div>
            <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
              جهة التمويل
            </Typography.Text>
            <Select
              aria-label="جهة تمويل النقاط"
              value={loyaltyFunding}
              options={fundingOptions}
              style={{ width: 150 }}
              onChange={(v) => setLoyaltyFunding(v)}
            />
          </div>
          <div>
            <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
              معرّف الطلب (اختياري)
            </Typography.Text>
            <InputNumber
              aria-label="معرّف الطلب للنقاط"
              min={1}
              precision={0}
              value={loyaltyOrderId}
              style={{ width: 150 }}
              onChange={(v) => setLoyaltyOrderId(typeof v === "number" ? v : null)}
            />
          </div>
          <Button
            type="primary"
            loading={loyaltyLoading}
            onClick={() => void submitLoyaltyMutation()}
          >
            {loyaltyMode === "earn" ? "تنفيذ الإضافة" : "تنفيذ العكس"}
          </Button>
        </Space>

        {loyaltyError ? <Alert type="error" showIcon title={loyaltyError} /> : null}

        {loyaltyResult ? (
          <Alert
            type="success"
            showIcon
            title={`تمت الحركة بنجاح — الرصيد الجديد: ${loyaltyResult.account.pointsBalance} نقطة (مراجعة #${loyaltyResult.account.revision})`}
            description={
              loyaltyResult.replayed
                ? "تمت إعادة عرض نتيجة طلب سابق بنفس المعرّف دون تكرار القيد."
                : `تم تسجيل القيد #${loyaltyResult.entry.id} (${loyaltyResult.entry.pointsDelta > 0 ? `+${loyaltyResult.entry.pointsDelta}` : loyaltyResult.entry.pointsDelta} نقطة) بتمويل ${fundingLabels[loyaltyResult.entry.fundingParty]}.`
            }
          />
        ) : null}

        <Divider style={{ margin: "8px 0" }} />

        <Typography.Title level={5} style={{ margin: 0 }}>
          حجز وتحرير ميزانية الحملة
        </Typography.Title>
        <Space wrap align="end">
          <div>
            <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
              الإجراء
            </Typography.Text>
            <Select
              aria-label="إجراء الميزانية"
              value={budgetAction}
              options={[
                { value: "reserve", label: "حجز ميزانية (reserve)" },
                { value: "release", label: "تحرير ميزانية (release)" },
              ]}
              style={{ width: 190 }}
              onChange={(v) => setBudgetAction(v)}
            />
          </div>
          <div>
            <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
              مفتاح الحملة
            </Typography.Text>
            <Input
              aria-label="مفتاح الحملة"
              value={campaignKey}
              style={{ width: 210 }}
              onChange={(e) => setCampaignKey(e.target.value)}
            />
          </div>
          <div>
            <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
              معرّف الطلب
            </Typography.Text>
            <InputNumber
              aria-label="معرّف الطلب للميزانية"
              min={1}
              precision={0}
              value={budgetOrderId}
              style={{ width: 130 }}
              onChange={(v) => setBudgetOrderId(typeof v === "number" ? v : null)}
            />
          </div>
          <div>
            <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
              المبلغ (وحدة صغرى)
            </Typography.Text>
            <InputNumber
              aria-label="مبلغ الميزانية بالوحدة الصغرى"
              min={1}
              precision={0}
              value={amountMinor}
              style={{ width: 150 }}
              onChange={(v) => setAmountMinor(typeof v === "number" ? v : null)}
            />
          </div>
          <div>
            <Typography.Text type="secondary" style={{ display: "block", marginBottom: 4 }}>
              جهة التمويل
            </Typography.Text>
            <Select
              aria-label="جهة تمويل الحملة"
              value={budgetFunding}
              options={fundingOptions}
              style={{ width: 150 }}
              onChange={(v) => setBudgetFunding(v)}
            />
          </div>
          <Button
            type="primary"
            loading={budgetLoading}
            onClick={() => void submitBudgetMutation()}
          >
            {budgetAction === "reserve" ? "حجز المبلغ" : "تحرير المبلغ"}
          </Button>
        </Space>

        {budgetError ? <Alert type="error" showIcon title={budgetError} /> : null}

        {budgetResult && remainingMinor !== null ? (
          <Descriptions bordered size="small" column={2}>
            <Descriptions.Item label="الحملة">
              <Typography.Text strong>{budgetResult.pool.campaignKey}</Typography.Text>{" "}
              {budgetResult.replayed ? <Tag color="warning">طلب معاد</Tag> : <Tag color="success">جديد</Tag>}
            </Descriptions.Item>
            <Descriptions.Item label="المراجعة">#{budgetResult.pool.revision}</Descriptions.Item>
            <Descriptions.Item label="السقف الكلي">
              {formatMoney(budgetResult.pool.budgetLimitMinor, budgetResult.pool.currency)}
            </Descriptions.Item>
            <Descriptions.Item label="المحجوز">
              {formatMoney(budgetResult.pool.reservedMinor, budgetResult.pool.currency)}
            </Descriptions.Item>
            <Descriptions.Item label="المتبقي المتاح">
              <Typography.Text strong type={remainingMinor === 0 ? "danger" : "success"}>
                {formatMoney(remainingMinor, budgetResult.pool.currency)}
              </Typography.Text>
            </Descriptions.Item>
            <Descriptions.Item label="جهة التمويل">
              {fundingLabels[budgetResult.pool.fundingParty]}
            </Descriptions.Item>
          </Descriptions>
        ) : null}
      </Space>
    </Card>
  );
}
