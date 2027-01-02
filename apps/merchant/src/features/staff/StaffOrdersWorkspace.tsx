import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Platform } from "react-native";
import {
  formatMoney,
  parseIntegerInput,
  ServiceError,
  type Order,
  type OrderPageFilter,
  type productClient,
  type Session,
} from "@bthwani/api-client";
import {
  Banner,
  Body,
  Button,
  Card,
  Field,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
import { OrderSafetyGate } from "@bthwani/ui/order-safety";
import {
  createCommandSlot,
  nativeCommandEnvironment,
} from "../../commands/command-slot";
import {
  nativeCommandStorage,
  webCommandStorage,
} from "../../commands/command-storage";
import {
  merchantRequestId,
  supportsMerchantRequestId,
} from "../../commands/request-id";
import { CancellationReview } from "../orders/CancellationReview";
import {
  observedOrderOutcome,
  validStaffOrderCommand,
  type StaffOrderAction,
  type StaffOrderCommand,
} from "./staff-order-command";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  storeId: number;
  onDenied: () => void;
};
const statuses: Record<Order["status"], string> = {
  pending: "بانتظار القبول",
  accepted: "مقبول",
  ready: "جاهز",
  completed: "مكتمل",
  cancelled: "ملغى",
  rejected: "مرفوض",
};
export function StaffOrdersWorkspace(props: Props) {
  return (
    <Orders
      key={props.client.context(props.session) + ":" + props.storeId}
      {...props}
    />
  );
}
function Orders({ client, session, storeId, onDenied }: Props) {
  const [rows, setRows] = useState<Order[] | null>(null);
  const [filter, setFilter] = useState<OrderPageFilter>("pending");
  const [before, setBefore] = useState<number | undefined>();
  const [history, setHistory] = useState<(number | undefined)[]>([]);
  const [more, setMore] = useState(false);
  const [selected, setSelected] = useState<Order | null>(null);
  const [lookup, setLookup] = useState("");
  const [message, setMessage] = useState("");
  const generation = useRef(0);
  const load = useCallback(async () => {
    const n = ++generation.current;
    setRows(null);
    setMessage("");
    try {
      const page = await client.storeOrderPage(
        session,
        storeId,
        filter,
        before,
      );
      if (n === generation.current) {
        setRows(page.items);
        setMore(page.more);
      }
    } catch (error) {
      if (n !== generation.current) return;
      if (error instanceof ServiceError && [401, 403, 404].includes(error.status))
        onDenied();
      else setMessage("تعذّر تحميل الطلبات.");
    }
  }, [client, session, storeId, filter, before, onDenied]);
  useEffect(() => {
    void load();
    return () => {
      generation.current++;
    };
  }, [load]);
  async function find(
    id: number | null = parseIntegerInput(lookup, 1, Number.MAX_SAFE_INTEGER),
  ) {
    if (id === null) return;
    const n = ++generation.current;
    setMessage("");
    try {
      const order = await client.storeOrderByID(session, storeId, id);
      if (n !== generation.current) return;
      if (order) setSelected(order);
      else setMessage("لا يوجد طلب بهذا الرقم في المتجر.");
    } catch {
      if (n === generation.current) setMessage("تعذّر التحقق من الطلب.");
    }
  }
  function changeFilter(next: OrderPageFilter) {
    setFilter(next);
    setBefore(undefined);
    setHistory([]);
    setSelected(null);
  }
  return (
    <Stack gap="md" testID="staff-orders-workspace">
      <SectionTitle>طلبات المتجر</SectionTitle>
      {message ? (
        <Banner tone="warning" role="status">
          {message}
        </Banner>
      ) : null}
      {selected ? (
        <OrderEditor
          key={selected.id}
          client={client}
          session={session}
          storeId={storeId}
          order={selected}
          onClose={() => {
            setSelected(null);
            void load();
          }}
          onChange={setSelected}
        />
      ) : (
        <>
          <Row gap="xs" flexWrap="wrap">
            {(
              [
                ["pending", "بانتظار القبول"],
                ["active", "قيد التنفيذ"],
                ["all", "الكل"],
                ["past", "السابق"],
              ] as const
            ).map(([id, label]) => (
              <Button
                key={id}
                compact
                selected={filter === id}
                variant={filter === id ? "tonal" : "secondary"}
                onPress={() => changeFilter(id)}
              >
                {label}
              </Button>
            ))}
          </Row>
          <Field
            label="رقم الطلب"
            value={lookup}
            keyboardType="numeric"
            onChangeText={setLookup}
          />
          <Button
            variant="secondary"
            disabled={
              parseIntegerInput(lookup, 1, Number.MAX_SAFE_INTEGER) === null
            }
            onPress={() => void find()}
          >
            البحث برقم الطلب
          </Button>
          {rows ? (
            rows.length ? (
              rows.map((order) => (
                <Card key={order.id} padding="md" gap="sm">
                  <Body emphasis="strong">
                    {"طلب #" + order.id + " · " + statuses[order.status]}
                  </Body>
                  <Body>{formatMoney(order.totalMinor, order.currency)}</Body>
                  <Button
                    variant="secondary"
                    onPress={() => void find(order.id)}
                  >
                    عرض الطلب
                  </Button>
                </Card>
              ))
            ) : (
              <Body role="status">لا توجد طلبات في هذه القائمة.</Body>
            )
          ) : (
            <Body role="status">قائمة الطلبات غير متاحة حاليًا.</Body>
          )}
          <Row gap="sm">
            <Button
              disabled={!history.length}
              variant="secondary"
              onPress={() => {
                setBefore(history.at(-1));
                setHistory((h) => h.slice(0, -1));
              }}
            >
              الصفحة الأحدث
            </Button>
            <Button
              disabled={!more || !rows?.length}
              onPress={() => {
                const last = rows?.at(-1);
                if (last) {
                  setHistory((h) => [...h, before]);
                  setBefore(last.id);
                }
              }}
            >
              طلبات أقدم
            </Button>
          </Row>
        </>
      )}
      {!selected ? (
        <Button compact variant="secondary" onPress={() => void load()}>
          تحديث الطلبات
        </Button>
      ) : null}
      <Button compact variant="secondary" onPress={onDenied}>
        تحديث صلاحيات المتاجر
      </Button>
    </Stack>
  );
}

function OrderEditor({
  client,
  session,
  storeId,
  order,
  onClose,
  onChange,
}: Omit<Props, "onDenied"> & {
  order: Order;
  onClose: () => void;
  onChange: (order: Order) => void;
}) {
  const scope = client.context(session);
  const slot = useMemo(() => {
    if (!scope || !/^[a-f0-9]{64}$/.test(scope)) return null;
    try {
      const native = Platform.OS !== "web";
      return createCommandSlot<StaffOrderCommand>({
        prefix: "bthwani.merchant.staff-order.v1.",
        scope,
        entityKey: storeId + "." + order.id,
        storage: native ? nativeCommandStorage : webCommandStorage,
        environment: native
          ? nativeCommandEnvironment(
              process.env.EXPO_PUBLIC_API_URL ?? "",
              process.env.EXPO_PUBLIC_IDENTITY_URL ?? "",
            )
          : undefined,
        validate: validStaffOrderCommand,
        requestId: (c) => c.requestId,
      });
    } catch {
      return null;
    }
  }, [scope, storeId, order.id]);
  const [pending, setPending] = useState<
    StaffOrderCommand | "unavailable" | null
  >(() => (slot ? slot.read() : "unavailable"));
  const [review, setReview] = useState<StaffOrderAction | null>(null);
  const [message, setMessage] = useState("");
  const [busy, setBusy] = useState(false);
  const running = useRef(false);
  async function check(command: StaffOrderCommand) {
    const current = await client.storeOrderByID(session, storeId, order.id);
    if (!current) {
      setMessage("لم يعد الطلب متاحًا للتحقق.");
      return;
    }
    onChange(current);
    if (current.revision === command.revision) {
      setMessage("لم تتغير النسخة. أعد تأكيد المحاولة نفسها عند الحاجة.");
      return;
    }
    slot?.remove(command.requestId);
    setPending(null);
    setReview(null);
    setMessage(
      observedOrderOutcome(current.status, command.action)
        ? "تطابق حالة الطلب الحالية الإجراء المطلوب."
        : "تغيّرت حالة الطلب. راجعها قبل أي إجراء جديد.",
    );
  }
  async function execute(command: StaffOrderCommand) {
    if (running.current || !slot) return;
    const saved = slot.read();
    if (
      saved === "unavailable" ||
      (saved && saved.requestId !== command.requestId) ||
      (!saved && !slot.write(command))
    ) {
      setMessage("تعذّر حفظ محاولة آمنة. لم يُرسل الإجراء.");
      return;
    }
    running.current = true;
    setBusy(true);
    setPending(command);
    setReview(null);
    setMessage("");
    try {
      const current = await client.transitionStoreOrder(
        session,
        storeId,
        order.id,
        { action: command.action, revision: command.revision },
      );
      slot.remove(command.requestId);
      setPending(null);
      onChange(current);
      setMessage("تم تأكيد تحديث الطلب.");
    } catch {
      setMessage("لم تتأكد نتيجة الإجراء. تحقق من حالة الطلب الحالية.");
      try {
        await check(command);
      } catch {}
    } finally {
      running.current = false;
      setBusy(false);
    }
  }
  async function verify(command: StaffOrderCommand) {
    if (running.current) return;
    running.current = true;
    setBusy(true);
    try {
      await check(command);
    } catch {
      setMessage("تعذّر التحقق. احتفظنا بالمحاولة نفسها.");
    } finally {
      running.current = false;
      setBusy(false);
    }
  }
  function prepare(action: StaffOrderAction) {
    if (pending || busy || !slot || !supportsMerchantRequestId()) return;
    setReview(action);
    setMessage("");
  }
  const confirm = (action: StaffOrderAction) =>
    void execute({
      requestId: merchantRequestId(),
      action,
      revision: order.revision,
    });
  const allowed = !!slot && supportsMerchantRequestId() && !busy && !pending;
  return (
    <Card padding="md" gap="md" testID="staff-order-editor">
      <SectionTitle>
        {"طلب #" + order.id + " · " + statuses[order.status]}
      </SectionTitle>
      <Body>{formatMoney(order.totalMinor, order.currency)}</Body>
      {["pending", "accepted", "ready"].includes(order.status) ? (
        <>
          {order.handoverMethod === "delivery" && order.deliveryDestination ? (
            <Body>
              التوصيل · {order.deliveryDestination.cityName} ·{" "}
              {order.deliveryDestination.serviceAreaName} ·{" "}
              {order.deliveryDestination.recipientName} ·{" "}
              {order.deliveryDestination.address}
            </Body>
          ) : order.handoverMethod === "pickup" ? (
            <Body>
              الاستلام · {order.pickupLocation?.name ?? "موقع الاستلام"}
            </Body>
          ) : null}
          {order.status === "pending" && order.acceptanceReady !== true ? (
            <Body color="muted">
              لا يمكن قبول الطلب حاليًا. حدّث الطلب للتحقق من الدفع والمخزون.
            </Body>
          ) : null}
        </>
      ) : null}
      {order.items.map((line) => (
        <Stack key={line.itemId} gap="xs">
          <Body>{line.title + " · " + line.quantity + " × " + line.unit}</Body>
          {line.preparationNote ? (
            <Body color="muted">
              {"ملاحظة تحضير الصنف · " + line.preparationNote}
            </Body>
          ) : null}
        </Stack>
      ))}
      {message ? (
        <Banner tone="info" role="status">
          {message}
        </Banner>
      ) : null}
      {pending === "unavailable" ? (
        <Banner tone="warning" role="alert">
          تعذّر فتح سجل المحاولات.
        </Banner>
      ) : pending ? (
        <Stack gap="sm">
          <Body role="alert">يوجد إجراء لم تتأكد نتيجته.</Body>
          <Button disabled={busy} onPress={() => void verify(pending)}>
            التحقق من حالة الطلب
          </Button>
          <OrderSafetyGate
            client={client}
            session={session}
            id={order.id}
            revision={order.revision}
            whenHeld={
              pending.action === "reject" && order.revision === pending.revision ? (
                <CancellationReview
                  client={client}
                  session={session}
                  storeId={storeId}
                  order={order}
                  busy={busy}
                  onBack={onClose}
                  onConfirm={() => void execute(pending)}
                />
              ) : null
            }
          >
            {pending.action !== "reject" ? (
              <Button
                disabled={busy || order.revision !== pending.revision}
                onPress={() => void execute(pending)}
              >
                إعادة تأكيد الإجراء نفسه
              </Button>
            ) : order.revision === pending.revision ? (
              <CancellationReview
                client={client}
                session={session}
                storeId={storeId}
                order={order}
                busy={busy}
                onBack={onClose}
                onConfirm={() => void execute(pending)}
              />
            ) : null}
          </OrderSafetyGate>
        </Stack>
      ) : (
        <OrderSafetyGate
          client={client}
          session={session}
          id={order.id}
          revision={order.revision}
          enabled={["pending", "accepted", "ready"].includes(order.status)}
          whenHeld={
            order.status === "pending" ? (
              review === "reject" ? (
                <CancellationReview
                  client={client}
                  session={session}
                  storeId={storeId}
                  order={order}
                  busy={busy}
                  onBack={() => setReview(null)}
                  onConfirm={() => confirm("reject")}
                />
              ) : (
                <Button disabled={!allowed} onPress={() => prepare("reject")}>
                  مراجعة رفض الطلب
                </Button>
              )
            ) : null
          }
        >
          {review === "reject" ? (
            <CancellationReview
              client={client}
              session={session}
              storeId={storeId}
              order={order}
              busy={busy}
              onBack={() => setReview(null)}
              onConfirm={() => confirm("reject")}
            />
          ) : review ? (
            <Stack gap="sm">
              <Body role="alert">
                {review === "complete"
                  ? "أؤكد أن الطلب سُلّم للعميل."
                  : review === "mark_ready"
                    ? "أؤكد أن الطلب جاهز للتسليم."
                    : "تأكيد قبول الطلب؟"}
              </Body>
              <Button disabled={!allowed} onPress={() => confirm(review)}>
                تأكيد الإجراء
              </Button>
              <Button compact variant="secondary" onPress={() => setReview(null)}>
                إلغاء
              </Button>
            </Stack>
          ) : (
            <Row gap="sm" flexWrap="wrap">
              {order.status === "pending" ? (
                <>
                  <Button
                    disabled={!allowed || order.acceptanceReady !== true}
                    onPress={() => prepare("accept")}
                  >
                    قبول الطلب
                  </Button>
                  <Button
                    variant="danger"
                    disabled={!allowed}
                    onPress={() => prepare("reject")}
                  >
                    رفض الطلب
                  </Button>
                </>
              ) : null}
              {order.status === "accepted" ? (
                <Button
                  disabled={!allowed}
                  onPress={() => prepare("mark_ready")}
                >
                  تجهيز الطلب
                </Button>
              ) : null}
              {order.status === "ready" &&
              order.handoverMethod === "pickup" &&
              !order.deliveryStatus ? (
                <Button disabled={!allowed} onPress={() => prepare("complete")}>
                  إكمال طلب الاستلام
                </Button>
              ) : null}
            </Row>
          )}
        </OrderSafetyGate>
      )}
      <Button compact variant="secondary" disabled={busy} onPress={onClose}>
        العودة للطلبات
      </Button>
    </Card>
  );
}
