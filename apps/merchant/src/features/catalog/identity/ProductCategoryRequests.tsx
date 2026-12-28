import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  Banner,
  Body,
  Button,
  Field,
  Stack,
} from "@bthwani/ui/components";
import {
  productCategoryTree,
  ServiceError,
  type ProductCategoryRequest,
  type ProductCategoryRequestCreate,
  type PublicProductCategory,
} from "@bthwani/api-client";
import { merchantRequestId, supportsMerchantRequestId } from "../../../commands/request-id";
import { merchantCatalogueSlot } from "../commands/catalogue-command-storage";
import type { GTINAccess } from "./GTINLookup";

export function ProductCategoryRequests({
  access,
  blocked,
}: {
  access: GTINAccess;
  blocked: boolean;
}) {
  const scope = access.client.context(access.session);
  const slot = useMemo(
    () => merchantCatalogueSlot("category", scope, access.storeId),
    [scope, access.storeId],
  );
  const [pending, setPending] = useState<
    ProductCategoryRequestCreate | null | "unavailable"
  >(() => slot?.read() ?? (slot ? null : "unavailable"));
  const [open, setOpen] = useState(false),
    [busy, setBusy] = useState(false),
    [message, setMessage] = useState("");
  const [name, setName] = useState(""),
    [parent, setParent] = useState<number | null>(null);
  const [categories, setCategories] = useState<PublicProductCategory[]>([]);
  const [rows, setRows] = useState<ProductCategoryRequest[]>([]);
  const [nextAfter, setNextAfter] = useState<number | null>(null);
  const lock = useRef(false);
  const load = useCallback(async () => {
    const [cats, requests] = await Promise.all([
      access.client.publicProductCategories(),
      access.client.storeProductCategoryRequests(
        access.session,
        access.storeId,
      ),
    ]);
    setCategories(cats);
    setRows(requests);
    const lastRequest = requests.at(-1);
    setNextAfter(
      requests.length === 100 && lastRequest ? lastRequest.id : null,
    );
  }, [access.client, access.session, access.storeId]);
  const refresh = useCallback(async () => {
    if (lock.current) return;
    lock.current = true;
    setBusy(true);
    setMessage("");
    try {
      await load();
    } catch {
      setMessage("تعذر تحميل طلبات التصنيف. أعد المحاولة.");
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }, [load]);
  async function more() {
    if (lock.current || nextAfter === null) return;
    lock.current = true;
    setBusy(true);
    setMessage("");
    try {
      const page = await access.client.storeProductCategoryRequests(
        access.session,
        access.storeId,
        nextAfter,
      );
      setRows((old) => [
        ...old,
        ...page.filter((r) => !old.some((x) => x.id === r.id)),
      ]);
      const lastPage = page.at(-1);
      setNextAfter(page.length === 100 && lastPage ? lastPage.id : null);
    } catch {
      setMessage("تعذر تحميل المزيد من الطلبات. أعد المحاولة.");
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  useEffect(() => {
    if (open && access.active) void refresh();
  }, [open, access.active, refresh]);
  async function submit() {
    if (
      lock.current ||
      !slot ||
      !access.active ||
      blocked ||
      pending === "unavailable"
    )
      return;
    let body = pending;
    if (!body) {
      if (!name.trim() || !supportsMerchantRequestId()) return;
      body = {
        requestId: merchantRequestId(),
        nameAr: name.trim(),
        parentId: parent,
      };
      if (!slot.write(body)) {
        setMessage("تعذر حفظ مرجع الطلب.");
        return;
      }
      setPending(body);
    }
    lock.current = true;
    setBusy(true);
    setMessage("");
    try {
      const row = await access.client.submitStoreProductCategoryRequest(
        access.session,
        access.storeId,
        body,
      );
      slot.remove(body.requestId);
      setPending(null);
      setName("");
      setParent(null);
      setRows((old) => [...old.filter((r) => r.id !== row.id), row]);
      setMessage("أُرسل طلب التصنيف للمشغّل.");
    } catch (e) {
      if (e instanceof ServiceError && [400, 409].includes(e.status)) {
        slot.remove(body.requestId);
        setPending(null);
        setMessage("الاسم مستخدم أو أن التصنيف الأعلى غير متاح. راجع القائمة.");
      } else setMessage("لم تتأكد النتيجة. أعد تأكيد الطلب نفسه.");
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  return (
    <Stack gap="xs">
      <Button
        variant="ghost"
        expanded={open}
        onPress={() => setOpen((v) => !v)}
      >
        طلب تصنيف غير موجود
      </Button>
      {open ? (
        <Stack gap="sm">
          {pending === "unavailable" ? (
            <Banner tone="warning">
              تعذر قراءة مرجع الطلب السابق. استعد سياق الحساب قبل المتابعة.
            </Banner>
          ) : null}
          {message ? (
            <Banner tone="info" role="status">
              {message}
            </Banner>
          ) : null}
          <Field
            label="اسم التصنيف المطلوب"
            value={name}
            onChangeText={setName}
            disabled={busy || !!pending}
            maxLength={120}
          />
          <Body>التصنيف الأعلى</Body>
          <Button
            variant="secondary"
            selected={parent === null}
            disabled={busy || !!pending}
            onPress={() => setParent(null)}
          >
            تصنيف رئيسي
          </Button>
          {productCategoryTree(categories).map(({ category: c, path }) => (
            <Button
              key={c.id}
              variant="secondary"
              selected={parent === c.id}
              disabled={busy || !!pending}
              onPress={() => setParent(c.id)}
            >
              {path}
            </Button>
          ))}
          {pending && pending !== "unavailable" ? (
            <Body>
              الطلب المحفوظ {pending.nameAr} ·{" "}
              {pending.parentId === null
                ? "تصنيف رئيسي"
                : "التصنيف الأعلى #" + pending.parentId}
            </Body>
          ) : null}
          <Button
            disabled={
              busy ||
              blocked ||
              !slot ||
              pending === "unavailable" ||
              (!pending && !name.trim())
            }
            onPress={() => void submit()}
          >
            {pending ? "إعادة تأكيد الطلب" : "إرسال طلب التصنيف"}
          </Button>
          <Button
            variant="ghost"
            disabled={busy}
            onPress={() => void refresh()}
          >
            تحديث الطلبات
          </Button>
          {rows.map((r) => (
            <Body key={r.id}>
              {r.nameAr} ·{" "}
              {r.state === "pending"
                ? "قيد المراجعة"
                : r.state === "approved"
                  ? "معتمد"
                  : "مرفوض"}
              {r.note ? " · " + r.note : ""}
            </Body>
          ))}
          {nextAfter !== null ? (
            <Button variant="ghost" disabled={busy} onPress={() => void more()}>
              تحميل المزيد
            </Button>
          ) : null}
        </Stack>
      ) : null}
    </Stack>
  );
}
