import { useEffect, useState } from "react";
import { Image } from "expo-image";
import {
  ServiceError,
  type productClient,
  type Session,
  type StoreMediaKind,
  type StoreMediaState,
  type StoreMediaChange,
} from "@bthwani/api-client";
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  Field,
  ItemTitle,
  Row,
  Stack,
} from "@bthwani/ui-expo/components";
import { readStoreMediaFile } from "./read-store-media-file";

export function StoreMediaEditor({
  client,
  session,
  id,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
  id: number;
}) {
  const [data, setData] = useState<StoreMediaState>();
  const [kind, setKind] = useState<StoreMediaKind>("logo");
  const [file, setFile] = useState<string>();
  const [alt, setAlt] = useState("");
  const [rights, setRights] = useState("");
  const [confirmed, setConfirmed] = useState(false);
  const [removing, setRemoving] = useState(false);
  const [busy, setBusy] = useState(false);
  const [reload, setReload] = useState(0);
  const [blocked, setBlocked] = useState(false);
  const [message, setMessage] = useState("");
  // biome-ignore lint/correctness/useExhaustiveDependencies: reload explicitly requests a fresh read.
  useEffect(() => {
    let live = true;
    void client.storeMedia(session, id).then(
      (next) => {
        if (live) {
          setData(next);
          setBlocked(false);
        }
      },
      () => {
        if (live) {
          setData(undefined);
          setBlocked(true);
          setMessage("تعذر تحميل صور المتجر. أعد التحميل.");
        }
      },
    );
    return () => {
      live = false;
    };
  }, [client, session, id, reload]);
  function reset() {
    setFile(undefined);
    setAlt("");
    setRights("");
    setConfirmed(false);
    setRemoving(false);
  }
  async function choose() {
    try {
      const next = await readStoreMediaFile(kind);
      if (next !== null) {
        setFile(next);
        setConfirmed(false);
        setRemoving(false);
        setMessage("");
      }
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "تعذر قراءة الصورة.");
    }
  }
  async function change(input: Omit<StoreMediaChange, "revision">) {
    if (!data || busy || blocked) return;
    setBusy(true);
    setMessage("");
    try {
      const next = await client.changeStoreMedia(session, id, {
        ...input,
        revision: data.revision,
      });
      setData(next);
      reset();
      setMessage(
        input.command === "submit" ? "أُرسلت الصور للمراجعة." : "حُفظت المسودة.",
      );
    } catch (error) {
      setBlocked(true);
      setMessage(
        error instanceof ServiceError && error.status === 409
          ? "تغيرت المسودة. أعد التحميل قبل المحاولة."
          : "تعذر تأكيد العملية. أعد التحميل للتحقق.",
      );
    } finally {
      setBusy(false);
    }
  }
  const current = data?.draft[kind];
  const image = file
    ? `data:image/${file.startsWith("iVBORw0KGgo") ? "png" : "jpeg"};base64,${file}`
    : current
      ? `data:image/${kind === "logo" ? "png" : "jpeg"};base64,${current.preview}`
      : undefined;
  return (
    <Card gap="md">
      <Row alignItems="center" gap="sm" flexWrap="wrap">
        <ItemTitle>صور المتجر</ItemTitle>
        {data ? (
          <Badge
            tone={
              data.state === "published"
                ? "success"
                : data.state === "submitted"
                  ? "warning"
                  : "neutral"
            }
          >
            {data.state === "published"
              ? "منشور"
              : data.state === "submitted"
                ? "قيد المراجعة"
                : "مسودة"}
          </Badge>
        ) : null}
      </Row>
      <Body color="muted">
        أضف شعار المتجر وغلافه. تظهر الصور للعميل بعد مراجعة المشغّل ونشرها.
      </Body>
      {message ? (
        <Banner tone="info" role="status">
          {message}
        </Banner>
      ) : null}
      {data ? (
        <>
          <Row gap="sm">
            {(["logo", "cover"] as const).map((k) => (
              <Button
                key={k}
                compact
                selected={kind === k}
                variant={kind === k ? "tonal" : "secondary"}
                disabled={busy}
                onPress={() => {
                  setKind(k);
                  reset();
                }}
              >
                {k === "logo" ? "الشعار" : "الغلاف"}
              </Button>
            ))}
          </Row>
          {image ? (
            <Image
              source={{ uri: image }}
              contentFit="contain"
              accessibilityLabel={
                file ? "معاينة الصورة المختارة" : current?.alt
              }
              style={{ width: "100%", height: 140, borderRadius: 12 }}
            />
          ) : null}
          {file && current ? (
            <Stack gap="xs">
              <Body color="muted">الصورة المحفوظة حاليًا · {current.alt}</Body>
              <Image
                source={{
                  uri: `data:image/${kind === "logo" ? "png" : "jpeg"};base64,${current.preview}`,
                }}
                contentFit="contain"
                accessibilityLabel={current.alt}
                style={{ width: "100%", height: 100, borderRadius: 12 }}
              />
            </Stack>
          ) : null}
          <Body size="caption" color="muted">
            {kind === "logo"
              ? "PNG حتى 512×512 و512 كيلوبايت."
              : "JPEG أو PNG حتى 2048×2048 و2 ميغابايت."}
          </Body>
          <Button
            variant="secondary"
            disabled={busy || blocked}
            onPress={() => void choose()}
          >
            اختيار صورة
          </Button>
          {file ? (
            <>
              <Field
                label="وصف الصورة لقراء الشاشة"
                value={alt}
                onChangeText={(v) => {
                  setAlt(v);
                  setConfirmed(false);
                }}
              />
              <Field
                label="مرجع حق الاستخدام"
                value={rights}
                onChangeText={(v) => {
                  setRights(v);
                  setConfirmed(false);
                }}
              />
              <Button
                variant="secondary"
                selected={confirmed}
                onPress={() => setConfirmed((v) => !v)}
              >
                {confirmed
                  ? "تم تأكيد حق الاستخدام"
                  : "أؤكد حق استخدام هذه الصورة وفق المرجع"}
              </Button>
              <Button
                disabled={
                  busy || blocked || !alt.trim() || !rights.trim() || !confirmed
                }
                onPress={() =>
                  void change({
                    command: "upload",
                    kind,
                    base64: file,
                    alt: alt.trim(),
                    rightsReference: rights.trim(),
                    rightsConfirmed: true,
                  })
                }
              >
                حفظ الصورة في المسودة
              </Button>
              <Button variant="ghost" onPress={reset}>
                إلغاء الاختيار
              </Button>
            </>
          ) : current ? (
            <Button
              variant="danger"
              disabled={busy || blocked}
              onPress={() =>
                removing
                  ? void change({ command: "remove", kind })
                  : setRemoving(true)
              }
            >
              {removing
                ? "تأكيد إزالة الصورة من المسودة"
                : "إزالة الصورة من المسودة"}
            </Button>
          ) : null}
          {removing ? (
            <Button variant="ghost" onPress={() => setRemoving(false)}>
              إلغاء الإزالة
            </Button>
          ) : null}
          <Button
            disabled={
              busy ||
              blocked ||
              data.state !== "draft" ||
              data.revision === "0" ||
              !!file ||
              removing
            }
            onPress={() => void change({ command: "submit" })}
          >
            إرسال الصور للمراجعة
          </Button>
        </>
      ) : null}
      <Button
        variant="ghost"
        disabled={busy}
        onPress={() => {
          setRemoving(false);
          setMessage("قارن المسودة المحفوظة باختيارك قبل إعادة المحاولة.");
          setData(undefined);
          setReload((v) => v + 1);
        }}
      >
        إعادة تحميل الصور
      </Button>
    </Card>
  );
}
