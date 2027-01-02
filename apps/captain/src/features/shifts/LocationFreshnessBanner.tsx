import { useCallback, useEffect, useRef, useState } from "react";
import type { CaptainFreshnessStatus, ProductClient, Session } from "@bthwani/api-client";
import { Banner, Body, Button, Stack } from "@bthwani/ui/components";
import { requestDevicePosition } from "@bthwani/ui/device-position";
import { freshDevicePosition } from "@bthwani/ui/device-position-types";
import { localSimulation } from "@bthwani/ui/local-simulation";

/** A fresh, explicitly shared location restores eligibility after a stale heartbeat. */
export function LocationFreshnessBanner({ client, session }: { client: ProductClient; session: Session }) {
  const [status, setStatus] = useState<CaptainFreshnessStatus | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [confirmed, setConfirmed] = useState(false);
  const [readFailed, setReadFailed] = useState(false);
  const generation = useRef(0);
  const running = useRef(false);

  const load = useCallback(async () => {
    const id = ++generation.current;
    try {
      const next = await client.getCaptainLocationFreshness(session, 15);
      if (id === generation.current) {
        setStatus(next);
        setReadFailed(false);
        setConfirmed(false);
        setMessage("");
      }
    } catch {
      if (id === generation.current) setReadFailed(true);
    }
  }, [client, session]);

  useEffect(() => {
    setStatus(null);
    setMessage("");
    setConfirmed(false);
    setReadFailed(false);
    setBusy(false);
    running.current = false;
    void load();
    return () => { generation.current++; };
  }, [load]);

  useEffect(() => {
    if (!status?.available || status.isStale || status.staleLocationExcluded || !status.lastHeartbeatAt) return;
    const due = Date.parse(status.lastHeartbeatAt) + status.thresholdMinutes * 60000;
    if (!Number.isFinite(due)) return;
    const timer = setTimeout(() => void load(), Math.max(60000, due - Date.now() + 1000));
    return () => clearTimeout(timer);
  }, [status, load]);

  async function updateLocation() {
    if (running.current) return;
    running.current = true;
    const id = ++generation.current;
    let sent = false;
    setBusy(true);
    setMessage("");
    setConfirmed(false);
    try {
      const position = await requestDevicePosition();
      if (id !== generation.current) return;
      if (!position) {
        setMessage("يلزم السماح بالموقع لتحديث حالة الإسناد.");
        return;
      }
      if (!freshDevicePosition(position, Date.now())) {
        setMessage("تعذّر تحديد موقع حديث. أعد المحاولة.");
        return;
      }
      sent = true;
      const next = await client.recordCaptainLocationHeartbeat(session, position.point.latitude, position.point.longitude);
      if (id !== generation.current) return;
      setStatus(next);
      setReadFailed(false);
      setConfirmed(true);
      setMessage("تم تحديث موقعك.");
    } catch {
      if (id !== generation.current) return;
      if (sent) {
        try {
          const next = await client.getCaptainLocationFreshness(session, 15);
          if (id !== generation.current) return;
          setStatus(next);
          setReadFailed(false);
          if (!next.isStale && !next.staleLocationExcluded) {
            setConfirmed(true);
            setMessage("تم تأكيد تحديث موقعك.");
            return;
          }
        } catch {
          // Keep the result unconfirmed until the next read or explicit retry.
        }
      }
      if (id === generation.current) setMessage(sent
        ? "تعذّر تأكيد تحديث الموقع. أعد المحاولة."
        : "تعذّر تحديد الموقع. تحقق من إذن الموقع وأعد المحاولة.");
    } finally {
      if (id === generation.current) {
        running.current = false;
        setBusy(false);
      }
    }
  }

  const stale = status?.available && (status.isStale || status.staleLocationExcluded);
  if (!stale && !message && !readFailed) return null;

  return <Banner tone={confirmed ? "success" : "warning"} role="status">
    <Stack gap="sm">
      {stale && <Body>{status.staleLocationExcluded
        ? "استُبعدت مؤقتًا من الإسناد التلقائي بسبب تقادم موقعك."
        : `آخر تحديث لموقعك قديم${status.ageMinutes !== null ? ` (${status.ageMinutes} دقيقة)` : ""}.`}</Body>}
      {stale && <Body color="muted">{localSimulation
        ? "يرسل التحديث موقعًا تجريبيًا مرة واحدة."
        : "يرسل التحديث موقعك الحالي مرة واحدة للتحقق من الإسناد."}</Body>}
      {message ? <Body>{message}</Body> : null}
      {readFailed && <Body>تعذّر التحقق من حداثة موقعك.</Body>}
      {readFailed && <Button compact variant="secondary" onPress={() => void load()}>إعادة التحقق</Button>}
      {stale && <Button compact variant="secondary" disabled={busy} onPress={() => void updateLocation()}>
        {busy ? "جارٍ تحديث الموقع…" : "تحديث موقعي"}
      </Button>}
    </Stack>
  </Banner>;
}
