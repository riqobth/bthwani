import {
  type ConversationVisual,
  type InquiryCommand,
  type InquiryPage,
  isDefiniteWriteRejection,
  type OrderAudio,
  type OrderDocument,
  type ProductClient,
  ServiceError,
  type Session,
  validOrderMessageBody,
} from "@bthwani/api-client";
import Feather from "@expo/vector-icons/Feather";
import { uuid } from "expo";
import { useEffect, useRef, useState } from "react";
import { AppState, Pressable } from "react-native";
import { Body, Button, Field, Row, Stack } from "../../components/primitives";
import { useProductDateTime } from "../../date-time/provider";
import { useDesignTheme } from "../../theme/provider";
import { ConversationVisualAttachment } from "../order-conversation/ConversationVisualAttachment";
import { pickOrderDocument } from "../order-conversation/document-file";
import { shareOrderDocument } from "../order-conversation/share-document";
import {
  VisualPicker,
  VisualPlayback,
} from "../order-conversation/VisualMessage";
import {
  VoicePlayback,
  VoiceRecorder,
} from "../order-conversation/VoiceMessage";
import { inquiryCommands, inquiryDrafts } from "./memory";

type Props = {
  client: ProductClient;
  session?: Session;
  storeId: number;
  thread?: number;
  itemId?: number;
  itemTitle?: string;
  initialOpen?: boolean;
  onSignIn?: () => void;
  iconOnly?: boolean;
  hero?: boolean;
};

export function StoreInquiry(props: Props) {
  const {
    client,
    session,
    storeId,
    thread,
    itemId,
    onSignIn,
    iconOnly = false,
    hero = false,
  } = props;
  const identity = session ? client.context(session) : undefined;
  const theme = useDesignTheme();
  if (!session || !identity)
    return thread === undefined && onSignIn ? (
      iconOnly ? (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel="مراسلة المتجر وتسجيل الدخول"
          onPress={onSignIn}
          style={{
            width: hero ? 38 : 44,
            height: hero ? 38 : 44,
            borderRadius: 22,
            alignItems: "center",
            justifyContent: "center",
            backgroundColor: hero ? theme.onBrandOverlay : theme.tint,
          }}
        >
          <Feather
            name="message-circle"
            size={hero ? 18 : 20}
            color={hero ? theme.onBrand : theme.accent}
          />
        </Pressable>
      ) : (
        <Button variant="secondary" onPress={onSignIn}>
          مراسلة المتجر
        </Button>
      )
    ) : null;
  const scope = [
    identity,
    storeId,
    thread ?? "customer",
    itemId ?? "store",
  ].join(":");
  return (
    <InquiryPanel key={scope} {...props} session={session} scope={scope} />
  );
}

function InquiryPanel({
  client,
  session,
  storeId,
  thread,
  itemId,
  itemTitle,
  initialOpen = false,
  iconOnly = false,
  hero = false,
  scope,
}: {
  client: ProductClient;
  session: Session;
  storeId: number;
  thread?: number;
  itemId?: number;
  itemTitle?: string;
  initialOpen?: boolean;
  iconOnly?: boolean;
  hero?: boolean;
  scope: string;
}) {
  const date = useProductDateTime();
  const theme = useDesignTheme();
  const [open, setOpen] = useState(thread !== undefined || initialOpen);
  const [draft, setDraft] = useState(() => inquiryDrafts.get(scope) ?? "");
  const [pending, setPending] = useState<InquiryCommand | null>(
    () => inquiryCommands.get(scope) ?? null,
  );
  const [audio, setAudio] = useState<OrderAudio | null>(
    () => pending?.audio ?? null,
  );
  const [document, setDocument] = useState<OrderDocument | null>(
    () => pending?.document ?? null,
  );
  const [visual, setVisual] = useState<ConversationVisual | null>(
    () => pending?.visual ?? null,
  );
  const [recording, setRecording] = useState(false);
  const [picking, setPicking] = useState(false);
  const [page, setPage] = useState<InquiryPage>();
  const [failed, setFailed] = useState(false);
  const [notice, setNotice] = useState("");
  const [sending, setSending] = useState(false);
  const [marking, setMarking] = useState(false);
  const [before, setBefore] = useState<number>();
  const [back, setBack] = useState<(number | undefined)[]>([]);
  const [version, setVersion] = useState(0);
  const [active, setActive] = useState(
    () =>
      AppState.currentState !== "background" &&
      AppState.currentState !== "inactive",
  );
  const epoch = useRef(0);
  const writing = useRef(false);
  function clear() {
    inquiryCommands.delete(scope);
    inquiryDrafts.delete(scope);
    setPending(null);
    setDraft("");
    setAudio(null);
    setDocument(null);
    setVisual(null);
    setPage(undefined);
  }
  function update(value: string) {
    setDraft(value);
    inquiryDrafts.set(scope, value);
  }
  function denied(error: unknown) {
    return (
      error instanceof ServiceError && [401, 403, 404].includes(error.status)
    );
  }
  useEffect(() => {
    const sub = AppState.addEventListener("change", (state) => {
      const foreground = state === "active";
      epoch.current++;
      setActive(foreground);
      setPage(undefined);
      setFailed(false);
    });
    return () => sub.remove();
  }, []);
  // biome-ignore lint/correctness/useExhaustiveDependencies: version requests a fresh authorized read.
  useEffect(() => {
    if (!open || sending || !active) return;
    let live = true,
      generation = 0;
    let timer: ReturnType<typeof setTimeout> | undefined;
    async function read() {
      const attempt = ++generation,
        access = epoch.current;
      try {
        const result = await client.inquiryPage(
          session,
          storeId,
          thread,
          before,
        );
        if (
          !live ||
          !active ||
          attempt !== generation ||
          access !== epoch.current
        )
          return;
        setPage(result);
        setFailed(false);
      } catch (error) {
        if (
          !live ||
          !active ||
          attempt !== generation ||
          access !== epoch.current
        )
          return;
        setPage(undefined);
        setFailed(true);
        if (denied(error)) {
          clear();
          setNotice("لم تعد المحادثة متاحة لهذا الحساب.");
          return;
        }
      }
      if (live && active && before === undefined)
        timer = setTimeout(() => void read(), 8000);
    }
    if (active) void read();
    return () => {
      live = false;
      generation++;
      if (timer) clearTimeout(timer);
    };
  }, [
    open,
    sending,
    active,
    client,
    session,
    storeId,
    thread,
    before,
    version,
    scope,
  ]);
  useEffect(
    () => () => {
      epoch.current++;
    },
    [],
  );
  async function send() {
    if (writing.current || recording || picking) return;
    const body = draft.trim();
    if (
      !pending &&
      !audio &&
      !document &&
      !visual &&
      !validOrderMessageBody(body)
    )
      return;
    const context = itemId === undefined ? {} : { itemId };
    const command: InquiryCommand =
      pending ??
      (visual
        ? {
            requestId: uuid.v4(),
            body: visual.mediaType === "video/mp4" ? "فيديو مسجل" : "صورة",
            visual,
            ...context,
          }
        : audio
          ? { requestId: uuid.v4(), body: "رسالة صوتية", audio, ...context }
          : document
            ? { requestId: uuid.v4(), body: "مستند PDF", document, ...context }
            : { requestId: uuid.v4(), body, ...context });
    writing.current = true;
    inquiryCommands.set(scope, command);
    setPending(command);
    setSending(true);
    setNotice("");
    const access = epoch.current;
    try {
      await client.sendInquiry(session, storeId, thread, command);
      if (epoch.current !== access) return;
      inquiryCommands.delete(scope);
      setPending(null);
      if (command.visual) setVisual(null);
      else if (command.audio) setAudio(null);
      else if (command.document) setDocument(null);
      else {
        inquiryDrafts.delete(scope);
        setDraft("");
      }
      setNotice("تم تسجيل الرسالة.");
      setBefore(undefined);
      setBack([]);
      setVersion((n) => n + 1);
    } catch (error) {
      if (epoch.current !== access) return;
      if (isDefiniteWriteRejection(error)) {
        if (denied(error)) clear();
        else {
          inquiryCommands.delete(scope);
          setPending(null);
        }
        setNotice("تعذّر إرسال الرسالة. حدّث المحادثة وتحقق من السياق.");
      } else
        setNotice("لم يتأكد الإرسال. أعد محاولة الرسالة نفسها للتحقق منها.");
      setVersion((n) => n + 1);
    } finally {
      writing.current = false;
      setSending(false);
    }
  }
  async function selectDocument() {
    if (picking || sending || recording || pending) return;
    const access = epoch.current;
    setPicking(true);
    setNotice("");
    try {
      const doc = await pickOrderDocument();
      if (doc && access === epoch.current) setDocument(doc);
    } catch {
      if (access === epoch.current)
        setNotice("تعذّر اختيار المستند. اختر ملف PDF لا يتجاوز 5 ميغابايت.");
    } finally {
      setPicking(false);
    }
  }
  async function mark(id: number) {
    if (marking || sending) return;
    setMarking(true);
    try {
      await client.markInquiryRead(session, storeId, thread, id);
      setNotice("تم تحديث حالة القراءة.");
      setVersion((n) => n + 1);
    } catch (error) {
      if (denied(error)) clear();
      setNotice("لم يتأكد تحديث حالة القراءة.");
    } finally {
      setMarking(false);
    }
  }
  function toggle() {
    setOpen((v) => !v);
    setPage(undefined);
    setFailed(false);
    setBefore(undefined);
    setBack([]);
    setNotice("");
    epoch.current++;
  }
  return (
    <Stack gap="sm">
      {thread === undefined ? (
        iconOnly ? (
          <Pressable
            accessibilityRole="button"
            accessibilityLabel={open ? "إغلاق محادثة المتجر" : "مراسلة المتجر"}
            accessibilityState={{ expanded: open }}
            onPress={toggle}
            style={{
              width: hero ? 38 : 44,
              height: hero ? 38 : 44,
              borderRadius: 22,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: hero
                ? open
                  ? theme.storeAccent
                  : theme.onBrandOverlay
                : open
                  ? theme.tint
                  : "transparent",
            }}
          >
            <Feather
              name={open ? "x" : "message-circle"}
              size={hero ? 18 : 20}
              color={hero ? theme.onBrand : theme.accent}
            />
          </Pressable>
        ) : (
          <Button variant="secondary" expanded={open} onPress={toggle}>
            {open ? "إغلاق محادثة المتجر" : "مراسلة المتجر"}
          </Button>
        )
      ) : null}
      {open && active ? (
        <Stack
          testID="store-inquiry-panel"
          gap="sm"
          padding="md"
          borderWidth={1}
          borderColor="border"
          radius="medium"
        >
          {notice ? <Body role="status">{notice}</Body> : null}
          {failed ? (
            <Stack gap="xs">
              <Body role="alert">تعذّر تحميل المحادثة.</Body>
              <Button
                variant="secondary"
                onPress={() => setVersion((n) => n + 1)}
              >
                إعادة القراءة
              </Button>
            </Stack>
          ) : !page ? (
            <Body role="status">جارٍ قراءة المحادثة…</Body>
          ) : (
            <>
              {!page.items.length ? (
                <Body color="muted">ابدأ سؤالًا للمتجر.</Body>
              ) : null}
              {[...page.items].reverse().map((m) => (
                <Stack
                  key={m.id}
                  gap="xs"
                  padding="sm"
                  radius="medium"
                  background="surface"
                >
                  <Body emphasis="strong">
                    {m.role === "customer" ? "العميل" : "التاجر"}
                  </Body>
                  {m.itemTitle ? (
                    <Body color="muted">بخصوص المنتج · {m.itemTitle}</Body>
                  ) : null}
                  <Body>{m.body}</Body>
                  {m.audio ? (
                    <InquiryAttachment
                      client={client}
                      session={session}
                      store={storeId}
                      thread={thread}
                      id={m.id}
                      kind="audio"
                    />
                  ) : null}
                  {m.image || m.video ? (
                    <ConversationVisualAttachment
                      kind={m.video ? "video" : "image"}
                      load={async () => {
                        const result = await client.inquiryAttachment(
                          session,
                          storeId,
                          thread,
                          m.id,
                          m.video ? "video" : "image",
                        );
                        if (result.kind !== "visual")
                          throw new Error("attachment");
                        return result.value;
                      }}
                    />
                  ) : null}
                  {m.document ? (
                    <InquiryAttachment
                      client={client}
                      session={session}
                      store={storeId}
                      thread={thread}
                      id={m.id}
                      kind="document"
                    />
                  ) : null}
                  <Body color="muted">{date(m.sentAt)}</Body>
                </Stack>
              ))}
              <Row gap="sm" flexWrap="wrap">
                {before === undefined && page.items[0] ? (
                  <Button
                    variant="ghost"
                    disabled={marking || sending}
                    onPress={() => {
                      if (page.items[0]) void mark(page.items[0].id);
                    }}
                  >
                    تحديد كمقروءة
                  </Button>
                ) : null}
                {back.length ? (
                  <Button
                    variant="ghost"
                    onPress={() => {
                      setPage(undefined);
                      setBefore(back.at(-1));
                      setBack((v) => v.slice(0, -1));
                    }}
                  >
                    الأحدث
                  </Button>
                ) : null}
                {page.more ? (
                  <Button
                    onPress={() => {
                      const last = page.items.at(-1)?.id;
                      if (last) {
                        setPage(undefined);
                        setBack((v) => [...v, before]);
                        setBefore(last);
                      }
                    }}
                  >
                    الأقدم
                  </Button>
                ) : null}
              </Row>
            </>
          )}
          {page ? (
            <>
              {(pending?.itemId ?? itemId) !== undefined ? (
                <Body color="muted">
                  بخصوص المنتج ·{" "}
                  {pending?.itemId !== undefined
                    ? pending.itemId
                    : (itemTitle ?? itemId)}
                </Body>
              ) : null}
              {!pending && !audio && !document && !visual ? (
                <VoiceRecorder
                  disabled={sending || picking}
                  onReady={setAudio}
                  onBusy={setRecording}
                />
              ) : null}
              {!pending && !audio && !document && !visual ? (
                <Button
                  variant="secondary"
                  disabled={sending || recording || picking}
                  onPress={() => void selectDocument()}
                >
                  اختيار مستند PDF
                </Button>
              ) : null}
              {!pending && !audio && !document && !visual ? (
                <VisualPicker
                  disabled={sending || recording || picking}
                  onReady={setVisual}
                  onBusy={setPicking}
                />
              ) : null}
              {visual ? (
                <Stack gap="xs">
                  <VisualPlayback visual={visual} />
                  <Button
                    disabled={sending || !!pending}
                    onPress={() => void send()}
                  >
                    إرسال الوسائط
                  </Button>
                  <Button
                    variant="ghost"
                    disabled={sending || !!pending}
                    onPress={() => setVisual(null)}
                  >
                    حذف الوسائط المختارة
                  </Button>
                </Stack>
              ) : null}
              {document ? (
                <Stack gap="xs">
                  <Body>تم اختيار مستند PDF.</Body>
                  <Button
                    disabled={sending || !!pending}
                    onPress={() => void send()}
                  >
                    إرسال المستند
                  </Button>
                  <Button
                    variant="ghost"
                    disabled={sending || !!pending}
                    onPress={() => setDocument(null)}
                  >
                    حذف المستند المختار
                  </Button>
                </Stack>
              ) : null}
              {audio ? (
                <Stack gap="xs">
                  <VoicePlayback audio={audio} />
                  <Button
                    disabled={sending || !!pending}
                    onPress={() => void send()}
                  >
                    إرسال التسجيل الصوتي
                  </Button>
                  <Button
                    variant="ghost"
                    disabled={sending || !!pending}
                    onPress={() => setAudio(null)}
                  >
                    حذف التسجيل
                  </Button>
                </Stack>
              ) : null}
              <Field
                label="نص الرسالة"
                value={draft}
                onChangeText={update}
                maxLength={1000}
                disabled={sending || !!pending}
              />
              {(!audio && !document && !visual) || pending ? (
                <Button
                  disabled={
                    sending ||
                    recording ||
                    picking ||
                    (!pending && !validOrderMessageBody(draft.trim()))
                  }
                  onPress={() => void send()}
                >
                  {pending ? "إعادة محاولة الرسالة نفسها" : "إرسال الرسالة"}
                </Button>
              ) : null}
            </>
          ) : null}
        </Stack>
      ) : null}
    </Stack>
  );
}

function InquiryAttachment({
  client,
  session,
  store,
  thread,
  id,
  kind,
}: {
  client: ProductClient;
  session: Session;
  store: number;
  thread?: number;
  id: number;
  kind: "audio" | "document";
}) {
  const [audio, setAudio] = useState<OrderAudio>();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(false);
  const live = useRef(true);
  useEffect(() => {
    live.current = true;
    return () => {
      live.current = false;
    };
  }, []);
  async function load() {
    if (busy) return;
    setBusy(true);
    setError(false);
    try {
      const value = await client.inquiryAttachment(
        session,
        store,
        thread,
        id,
        kind,
      );
      if (!live.current) return;
      if (kind === "audio" && value.kind === "audio") setAudio(value.value);
      else if (kind === "document" && value.kind === "document")
        await shareOrderDocument(value.value);
      else throw new Error("attachment");
    } catch {
      if (live.current) setError(true);
    } finally {
      if (live.current) setBusy(false);
    }
  }
  return audio ? (
    <VoicePlayback audio={audio} />
  ) : (
    <Stack gap="xs">
      <Button disabled={busy} onPress={() => void load()}>
        {kind === "audio"
          ? "تحميل الرسالة الصوتية للتشغيل"
          : "تنزيل أو مشاركة المستند"}
      </Button>
      {error ? (
        <Body role="alert">تعذّر تحميل المرفق. أعد المحاولة.</Body>
      ) : null}
    </Stack>
  );
}
