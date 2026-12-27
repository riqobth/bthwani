import { useEffect, useState } from "react";
import {
  Alert,
  Button,
  Image,
  Popconfirm,
  Select,
  Space,
  Typography,
} from "antd";
import {
  ServiceError,
  type productClient,
  type Session,
  type StoreMediaChange,
  type StoreMediaRevision,
  type StoreMediaState,
} from "@bthwani/api-client";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";

function MediaReview({ draft }: { draft: StoreMediaState["draft"] }) {
  return (
    <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
      {(["logo", "cover"] as const).map((kind) => {
        const asset = draft[kind];
        return (
          <Space key={kind} orientation="vertical" size="small">
            <Typography.Text strong>
              {kind === "logo" ? "الشعار" : "الغلاف"}
            </Typography.Text>
            {asset ? (
              <>
                <Image
                  src={`data:image/${kind === "logo" ? "png" : "jpeg"};base64,${asset.preview}`}
                  alt={asset.alt}
                  width={200}
                />
                <Typography.Text>الوصف {asset.alt}</Typography.Text>
                <Typography.Text>
                  مرجع حق الاستخدام {asset.rightsReference}
                </Typography.Text>
              </>
            ) : (
              <Typography.Text type="secondary">
                لا توجد صورة في هذا الإصدار.
              </Typography.Text>
            )}
          </Space>
        );
      })}
    </Space>
  );
}

export function StoreMediaEditor({
  client,
  session,
  id,
  onUnauthorized,
  onForbidden,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
  id: number;
  onUnauthorized: () => void;
  onForbidden: () => void;
}) {
  const { handle: handleScopedError } = useOperatorScopedAccess(
    client,
    session,
    onUnauthorized,
    onForbidden,
  );
  const [data, setData] = useState<StoreMediaState>();
  const [busy, setBusy] = useState(false);
  const [blocked, setBlocked] = useState(false);
  const [reload, setReload] = useState(0);
  const [message, setMessage] = useState("");
  const [restore, setRestore] = useState<string>();
  const [preview, setPreview] = useState<StoreMediaRevision>();
  const [previewFailed, setPreviewFailed] = useState(false);
  const [previewAttempt, setPreviewAttempt] = useState(0);
  // biome-ignore lint/correctness/useExhaustiveDependencies: reload explicitly requests a fresh read.
  useEffect(() => {
    let live = true;
    setData(undefined);
    void client.storeMedia(session, id, true).then(
      (next) => {
        if (live) {
          setData(next);
          setBlocked(false);
        }
      },
      (error) => {
        if (live) {
          handleScopedError(error);
          setBlocked(true);
          setMessage("تعذر تحميل صور المتجر. أعد التحميل.");
        }
      },
    );
    return () => {
      live = false;
    };
  }, [client, session, id, reload, handleScopedError]);
  // biome-ignore lint/correctness/useExhaustiveDependencies: previewAttempt explicitly requests a fresh preview.
  useEffect(() => {
    let live = true;
    setPreview(undefined);
    setPreviewFailed(false);
    if (restore)
      void client.storeMediaRevision(session, id, restore).then(
        (next) => {
          if (live) setPreview(next);
        },
        (error) => {
          if (live) {
            handleScopedError(error);
            setPreviewFailed(true);
          }
        },
      );
    return () => {
      live = false;
    };
  }, [client, session, id, restore, previewAttempt, handleScopedError]);
  async function change(input: Omit<StoreMediaChange, "revision">) {
    if (!data || busy || blocked) return;
    setBusy(true);
    setMessage("");
    try {
      const next = await client.changeStoreMedia(
        session,
        id,
        { ...input, revision: data.revision },
        true,
      );
      setData(next);
      setRestore(undefined);
      setMessage("تمت العملية.");
    } catch (error) {
      handleScopedError(error);
      setBlocked(true);
      setMessage(
        error instanceof ServiceError && error.status === 409
          ? "تغيرت المسودة. أعد التحميل."
          : "تعذر تأكيد العملية. أعد التحميل للتحقق.",
      );
    } finally {
      setBusy(false);
    }
  }
  return (
    <Space
      orientation="vertical"
      size="middle"
      style={{ width: "100%", paddingTop: 16 }}
    >
      <Typography.Title level={5}>صور المتجر</Typography.Title>
      {message ? <Alert type="info" showIcon title={message} /> : null}
      {data ? (
        <>
          <Typography.Text>
            الحالة{" "}
            {data.state === "submitted"
              ? "قيد المراجعة"
              : data.state === "published"
                ? "منشور"
                : "مسودة"}
          </Typography.Text>
          <Typography.Text strong>صور المسودة الحالية</Typography.Text>
          <MediaReview draft={data.draft} />
          <Space wrap>
            <Popconfirm
              title="نشر الصور والوصف وحقوق الاستخدام التي تمت مراجعتها؟"
              onConfirm={() => void change({ command: "publish" })}
            >
              <Button
                type="primary"
                disabled={busy || blocked || data.state !== "submitted"}
              >
                نشر الصور المراجعة
              </Button>
            </Popconfirm>
            <Popconfirm
              title="إعادة الصور للتاجر؟"
              onConfirm={() => void change({ command: "return" })}
            >
              <Button disabled={busy || blocked || data.state !== "submitted"}>
                إعادة للمسودة
              </Button>
            </Popconfirm>
          </Space>
          {data.history.length ? (
            <>
              <Select
                aria-label="إصدار الصور السابق"
                value={restore}
                placeholder="اختر إصداراً"
                onChange={setRestore}
                disabled={busy}
                options={data.history.map((v) => ({
                  value: v,
                  label: `إصدار ${v}`,
                }))}
                style={{ minWidth: 140 }}
              />
              {previewFailed ? (
                <>
                  <Alert type="warning" title="تعذر تحميل الإصدار السابق." />
                  <Button onClick={() => setPreviewAttempt((n) => n + 1)}>
                    إعادة تحميل الإصدار
                  </Button>
                </>
              ) : null}
              {preview && preview.revision === restore ? (
                <>
                  <Typography.Text strong>
                    معاينة الإصدار {restore}
                  </Typography.Text>
                  <MediaReview draft={preview.draft} />
                  <Popconfirm
                    title="استعادة هذا الإصدار ونشره؟"
                    onConfirm={() =>
                      restore &&
                      void change({
                        command: "restore",
                        restoreRevision: restore,
                      })
                    }
                  >
                    <Button disabled={busy || blocked}>استرجاع الإصدار</Button>
                  </Popconfirm>
                </>
              ) : null}
            </>
          ) : null}
        </>
      ) : null}
      <Button
        disabled={busy}
        onClick={() => {
          setMessage("");
          setReload((n) => n + 1);
        }}
      >
        إعادة تحميل الصور
      </Button>
    </Space>
  );
}
