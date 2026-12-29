import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Platform } from "react-native";
import {
  formatMoney,
  parseIntegerInput,
  ServiceError,
  type CatalogItem,
  type productClient,
  type Session,
  type UpdateCatalogItemInput,
} from "@bthwani/api-client";
import {
  Banner,
  Body,
  Button,
  Card,
  Field,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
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
import {
  observedCatalogOutcome,
  validStaffCatalogCommand,
  type StaffCatalogCommand,
} from "./staff-catalog-command";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  storeId: number;
  onDenied: () => void;
};
export function StaffCatalogWorkspace(props: Props) {
  return (
    <Catalog
      key={props.client.context(props.session) + ":" + props.storeId}
      {...props}
    />
  );
}
function Catalog({ client, session, storeId, onDenied }: Props) {
  const [rows, setRows] = useState<CatalogItem[] | null>(null);
  const [selected, setSelected] = useState<number | null>(null);
  const [query, setQuery] = useState("");
  const [message, setMessage] = useState("");
  const generation = useRef(0);
  const load = useCallback(async () => {
    const n = ++generation.current;
    try {
      const current = await client.items(session, storeId);
      if (n === generation.current) setRows(current);
    } catch (error) {
      if (n !== generation.current) return;
      setRows(null);
      if (error instanceof ServiceError && [401, 403, 404].includes(error.status)) {
        onDenied();
      } else {
        setMessage("تعذّر تحميل عروض المتجر.");
      }
    }
  }, [client, session, storeId, onDenied]);
  useEffect(() => {
    void load();
    return () => {
      generation.current++;
    };
  }, [load]);
  const item = rows?.find((row) => row.id === selected);
  const q = query.trim().toLocaleLowerCase("ar");
  const visible =
    rows?.filter((row) => row.title.toLocaleLowerCase("ar").includes(q)) ?? [];
  return (
    <Stack gap="md" testID="staff-catalog-workspace">
      <SectionTitle>عروض المتجر</SectionTitle>
      {message ? (
        <Banner tone="warning" role="status">
          {message}
        </Banner>
      ) : null}
      {item ? (
        <CatalogEditor
          key={item.id}
          client={client}
          session={session}
          storeId={storeId}
          item={item}
          onClose={() => {
            setSelected(null);
            setMessage("");
          }}
          onReload={load}
        />
      ) : (
        <>
          <Field
            label="البحث في عروض المتجر"
            value={query}
            onChangeText={setQuery}
          />
          {rows ? (
            visible.length ? (
              visible.map((row) => (
                <Card key={row.id} padding="md" gap="sm">
                  <Body emphasis="strong">
                    {row.title} · {row.unit}
                  </Body>
                  <Body>
                    {formatMoney(row.priceMinor, row.currency)} ·{" "}
                    {row.available ? "متاح" : "متوقف"}
                  </Body>
                  <Button
                    variant="secondary"
                    onPress={() => setSelected(row.id)}
                  >
                    تعديل السعر والتوفر
                  </Button>
                </Card>
              ))
            ) : (
              <Body role="status">لا توجد عروض مطابقة.</Body>
            )
          ) : (
            <Body role="status">العروض غير متاحة حاليًا.</Body>
          )}
        </>
      )}
      <Button
        variant="ghost"
        onPress={() => {
          setMessage("");
          void load();
        }}
      >
        تحديث العروض
      </Button>
      <Button variant="ghost" onPress={onDenied}>
        تحديث صلاحيات المتاجر
      </Button>
    </Stack>
  );
}

function CatalogEditor({
  client,
  session,
  storeId,
  item,
  onClose,
  onReload,
}: Omit<Props, "onDenied"> & {
  item: CatalogItem;
  onClose: () => void;
  onReload: () => Promise<void>;
}) {
  const scope = client.context(session);
  const slot = useMemo(() => {
    if (!scope || !/^[a-f0-9]{64}$/.test(scope)) return null;
    try {
      const native = Platform.OS !== "web";
      return createCommandSlot<StaffCatalogCommand>({
        prefix: "bthwani.merchant.staff-catalog.v1.",
        scope,
        entityKey: storeId + "." + item.id,
        storage: native ? nativeCommandStorage : webCommandStorage,
        environment: native
          ? nativeCommandEnvironment(
              process.env.EXPO_PUBLIC_API_URL ?? "",
              process.env.EXPO_PUBLIC_IDENTITY_URL ?? "",
            )
          : undefined,
        validate: validStaffCatalogCommand,
        requestId: (c) => c.requestId,
      });
    } catch {
      return null;
    }
  }, [scope, storeId, item.id]);
  const [base, setBase] = useState(item);
  const [price, setPrice] = useState(String(item.priceMinor));
  const [available, setAvailable] = useState(item.available);
  const [review, setReview] = useState<UpdateCatalogItemInput | null>(null);
  const [pending, setPending] = useState<
    StaffCatalogCommand | "unavailable" | null
  >(() => (slot ? slot.read() : "unavailable"));
  const [message, setMessage] = useState("");
  const [busy, setBusy] = useState(false);
  const running = useRef(false);
  const amount = parseIntegerInput(price, 1, Number.MAX_SAFE_INTEGER);
  const stale = base.revision !== item.revision;
  async function readOutcome(command: StaffCatalogCommand) {
    const current = (await client.items(session, storeId)).find(
      (row) => row.id === item.id,
    );
    if (!current) {
      setMessage("لم يعد العرض متاحًا للتحقق. احتفظنا بالمحاولة.");
      return;
    }
    const outcome = observedCatalogOutcome(current, command.input);
    if (outcome === "unchanged") {
      setMessage("لم تتغير النسخة. يمكنك إعادة تأكيد المحاولة نفسها.");
      return;
    }
    slot?.remove(command.requestId);
    setPending(null);
    setBase(current);
    setPrice(String(current.priceMinor));
    setAvailable(current.available);
    setMessage(
      outcome === "matches"
        ? "تطابق الحالة الحالية التعديل المطلوب."
        : "تغيّرت النسخة. راجع الحالة الحالية قبل أي تعديل جديد.",
    );
    await onReload();
  }
  async function submit(command: StaffCatalogCommand) {
    if (running.current || !slot) return;
    const saved = slot.read();
    if (
      saved === "unavailable" ||
      (saved && saved.requestId !== command.requestId) ||
      (!saved && !slot.write(command))
    ) {
      setMessage("تعذّر حفظ محاولة آمنة. لم يُرسل التعديل.");
      return;
    }
    running.current = true;
    setBusy(true);
    setPending(command);
    setReview(null);
    setMessage("");
    try {
      await client.updateItem(session, storeId, item.id, command.input);
      slot.remove(command.requestId);
      setPending(null);
      setMessage("تم تأكيد تحديث العرض.");
      await onReload();
      onClose();
    } catch (error) {
      if (error instanceof ServiceError && error.status === 400) {
        slot.remove(command.requestId);
        setPending(null);
        setMessage("رُفض التعديل. راجع بيانات العرض.");
      } else {
        setMessage(
          "لم تتأكد نتيجة التعديل. تحقق من الحالة الحالية قبل إعادة المحاولة.",
        );
        try {
          await readOutcome(command);
        } catch {}
      }
    } finally {
      running.current = false;
      setBusy(false);
    }
  }
  async function check(command: StaffCatalogCommand) {
    if (running.current) return;
    running.current = true;
    setBusy(true);
    try {
      await readOutcome(command);
    } catch {
      setMessage("تعذّر التحقق. احتفظنا بالمحاولة نفسها.");
    } finally {
      running.current = false;
      setBusy(false);
    }
  }
  function reloadBase() {
    setBase(item);
    setPrice(String(item.priceMinor));
    setAvailable(item.available);
    setReview(null);
    setMessage("");
  }
  const locked = busy || !!pending || stale;
  return (
    <Card padding="md" gap="md" testID={"staff-catalog-editor-" + item.id}>
      <SectionTitle>
        {base.title} · {base.unit}
      </SectionTitle>
      <Body color="muted">{"النسخة · " + base.revision}</Body>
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
          <Body role="alert">
            {"محاولة غير مؤكدة · " +
              formatMoney(pending.input.priceMinor, pending.input.currency)}
          </Body>
          <Button disabled={busy} onPress={() => void check(pending)}>
            التحقق من الحالة الحالية
          </Button>
          <Button disabled={busy} onPress={() => void submit(pending)}>
            إعادة تأكيد التعديل نفسه
          </Button>
        </Stack>
      ) : (
        <>
          {stale ? (
            <Button onPress={reloadBase}>تحميل النسخة الحالية</Button>
          ) : null}
          <Field
            label="السعر بالوحدة الصغرى"
            value={price}
            keyboardType="numeric"
            disabled={locked}
            onChangeText={(v) => {
              setPrice(v);
              setReview(null);
            }}
          />
          <Body>{"العملة · " + base.currency}</Body>
          <Button
            variant="secondary"
            disabled={locked}
            onPress={() => {
              setAvailable((v) => !v);
              setReview(null);
            }}
          >
            {available ? "العرض متاح — إيقاف" : "العرض متوقف — تفعيل"}
          </Button>
          {!review ? (
            <Button
              disabled={
                locked ||
                !slot ||
                !supportsMerchantRequestId() ||
                amount === null ||
                (amount === base.priceMinor && available === base.available)
              }
              onPress={() => {
                if (amount !== null)
                  setReview({
                    priceMinor: amount,
                    currency: base.currency,
                    available,
                    revision: base.revision,
                  });
              }}
            >
              مراجعة التعديل
            </Button>
          ) : (
            <Stack gap="sm">
              <Body role="alert">
                {formatMoney(review.priceMinor, review.currency) +
                  " · " +
                  (review.available ? "متاح" : "متوقف")}
              </Body>
              <Button
                disabled={locked}
                onPress={() =>
                  void submit({ requestId: merchantRequestId(), input: review })
                }
              >
                تأكيد تعديل العرض
              </Button>
              <Button variant="ghost" onPress={() => setReview(null)}>
                إلغاء المراجعة
              </Button>
            </Stack>
          )}
        </>
      )}
      <Button variant="ghost" disabled={busy || !!pending} onPress={onClose}>
        العودة للعروض
      </Button>
    </Card>
  );
}
