import { useCallback, useEffect, useRef, useState } from "react";
import {
  ServiceError, type productClient, type ServiceRequest, type Session,
} from "@bthwani/api-client";
import {
  executionAction, executionPrefix, removeExecutionCommand, savedExecutionCommands,
  saveExecutionCommand, type ExecutionAction, type ExecutionCommand,
} from "./service-execution-checkpoint";

type Client = ReturnType<typeof productClient>;
type Review = Pick<ExecutionCommand, "id" | "revision" | "action">;
type Conflict = {command: ExecutionCommand; request: ServiceRequest};
type Props = {
  client: Client;
  session: Session;
  scope: string;
  captureNavigation: () => number;
  onCommitted: (r: ServiceRequest, navigation: number) => void;
  handleScopedError: (err: unknown) => boolean;
};

export function useServiceExecution({
  client, session, scope, captureNavigation, onCommitted, handleScopedError,
}: Props) {
  const [saved, setSaved] = useState<ExecutionCommand[]>([]);
  const [ready, setReady] = useState(false);
  const [busy, setBusy] = useState(false);
  const [review, setReview] = useState<Review | null>(null);
  const [conflict, setConflict] = useState<Conflict | null>(null);
  const [error, setError] = useState("");
  const live = useRef(false), running = useRef(false);
  const current = useRef({client, session, scope});
  current.current = {client, session, scope};
  const same = () => live.current && current.current.client === client &&
    current.current.session === session && current.current.scope === scope;
  const reload = useCallback(() => {
    try {
      setSaved(savedExecutionCommands(scope));
      setReady(true);
      setError("");
    } catch {
      setReady(false);
      setError("تعذّر قراءة أوامر التنفيذ المحفوظة. أعد التحقق قبل إصدار أمر جديد.");
    }
  }, [scope]);
  // biome-ignore lint/correctness/useExhaustiveDependencies: Clear private recovery state when the session or client changes.
  useEffect(() => {
    live.current = true;
    setReview(null); setConflict(null); setBusy(false);
    reload();
    const prefix = executionPrefix(scope);
    const storage = (event: StorageEvent) => {
      if (event.key === null || event.key.startsWith(prefix)) reload();
    };
    window.addEventListener("storage", storage);
    return () => { live.current = false; window.removeEventListener("storage", storage); };
  }, [client, session, scope, reload]);

  async function verifyAccount() {
    await client.me(session);
    if (!same() || client.context(session) !== scope) throw new ServiceError(401);
  }
  function auth(e: unknown) {
    if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
      handleScopedError(e);
      if (e.status === 403) setError("لا تتوفر صلاحية تنفيذ هذا الطلب لهذا الحساب.");
      return true;
    }
    return false;
  }
  function begin(request: ServiceRequest, action: ExecutionAction) {
    if (!ready || busy || saved.length || executionAction(request.status) !== action ||
      request.acceptedQuoteRevision === null) return;
    setError(""); setConflict(null);
    setReview({id: request.id, revision: request.revision, action});
  }
  async function send(command: ExecutionCommand) {
    if (running.current) return;
    const navigation = captureNavigation();
    running.current = true;
    setBusy(true); setError(""); setConflict(null);
    try {
      // Revalidate the browser identity before restoring or sending a command.
      await verifyAccount();
      saveExecutionCommand(scope, command);
      if (!same()) return;
      reload();
      const receipt = await client.recordOperatorServiceExecution(session, command.id, {
        commandId: command.commandId, revision: command.revision, action: command.action,
      });
      // The event is the durable proof. A request status alone cannot prove this command.
      if (receipt.request.id !== command.id || receipt.event.action !== command.action ||
        receipt.event.revision !== command.revision + 1 ||
        receipt.event.acceptedQuoteRevision !== receipt.request.acceptedQuoteRevision)
        throw new ServiceError(503);
      removeExecutionCommand(scope, command);
      if (!same()) return;
      setReview(null); reload();
      onCommitted(receipt.request, navigation);
    } catch (e: unknown) {
      if (!same()) return;
      setReview(null);
      if (auth(e)) return;
      if (e instanceof ServiceError && e.status === 409) {
        try {
          const request = await client.operatorServiceRequest(session, command.id);
          if (!same()) return;
          if (request.revision > command.revision) {
            setConflict({command, request});
            setError("رفض الخادم الأمر بعد تغيّر الطلب. راجع الإصدار الحالي قبل إغلاق المحاولة.");
          } else setError("تعذّر تأكيد الأمر. أعد إرسال الأمر نفسه للتحقق.");
        } catch {
          setError("تعذّرت قراءة الطلب الحالي. احتفظنا بأمر التنفيذ للمراجعة.");
        }
      } else setError("لم تتأكد نتيجة التنفيذ. أعد إرسال أمر التنفيذ نفسه للتحقق.");
      try { setSaved(savedExecutionCommands(scope)); } catch { setReady(false); }
    } finally {
      running.current = false;
      if (same()) setBusy(false);
    }
  }
  function confirm() {
    if (!review || busy || !ready || saved.length) return;
    try {
      const command = {...review, commandId: crypto.randomUUID()};
      void send(command);
    } catch { setError("تعذّر إنشاء معرّف آمن لأمر التنفيذ."); }
  }
  async function acknowledge() {
    if (!conflict || running.current) return;
    running.current = true;
    setBusy(true); setError("");
    try {
      await verifyAccount();
      const currentRequest = await client.operatorServiceRequest(session, conflict.command.id);
      if (!same()) return;
      if (currentRequest.revision <= conflict.command.revision) throw new Error("Invalid readback");
      if (currentRequest.revision !== conflict.request.revision) {
        setConflict({...conflict, request: currentRequest});
        setError("تغيّر الإصدار مرة أخرى. راجعه قبل الإغلاق.");
        return;
      }
      removeExecutionCommand(scope, conflict.command);
      setConflict(null); reload();
      setError("أُغلقت المحاولة المرفوضة بعد مراجعة الإصدار الحالي.");
    } catch (e: unknown) {
      if (same() && !auth(e)) setError("تعذّر التحقق من الإصدار الحالي. أعد المحاولة.");
    } finally {
      running.current = false;
      if (same()) setBusy(false);
    }
  }
  return {saved, ready, busy, review, setReview, conflict, error, reload, begin, confirm, send, acknowledge};
}
