import { useCallback, useEffect, useState } from "react";
import {
  ServiceError,
  type CaptainShift,
  type CaptainShiftAction,
  type ProductClient,
  type Session,
} from "@bthwani/api-client";
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  EmptyState,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
import { formatProductDateTime } from "@bthwani/ui/shared/product-date-time";

const stateLabels: Record<CaptainShift["state"], string> = {
  scheduled: "مجدولة",
  active: "بدأت",
  completed: "مكتملة",
  cancelled: "ملغاة",
};

const stateTone: Record<
  CaptainShift["state"],
  "neutral" | "success" | "warning"
> = {
  scheduled: "warning",
  active: "success",
  completed: "neutral",
  cancelled: "neutral",
};

export function CaptainShiftsCard({
  client,
  session,
}: {
  client: ProductClient;
  session: Session;
}) {
  const [shifts, setShifts] = useState<CaptainShift[] | null>(null);
  const [loading, setLoading] = useState(true);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [now, setNow] = useState(Date.now);

  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 30_000);
    return () => clearInterval(timer);
  }, []);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const next = await client.listMyCaptainShifts(session, 20);
      setShifts(next);
    } catch {
      setError("تعذّر تحميل مناوباتك الحالية. أعد المحاولة.");
    } finally {
      setLoading(false);
    }
  }, [client, session]);

  useEffect(() => {
    void load();
  }, [load]);

  async function transition(shift: CaptainShift, action: CaptainShiftAction) {
    if (busyId !== null) return;
    setBusyId(shift.id);
    setError(null);
    setNotice(null);
    try {
      await client.transitionCaptainShift(
        session,
        shift.id,
        shift.revision,
        action,
      );
      setNotice(
        action === "start"
          ? `تم بدء المناوبة #${shift.id}.`
          : action === "complete"
            ? `تم إنهاء المناوبة #${shift.id}.`
            : `تم إلغاء المناوبة #${shift.id}.`,
      );
      await load();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        setError("تغيّرت حالة المناوبة مسبقًا. حدّث القائمة وحاول مجددًا.");
        await load();
      } else {
        setError("تعذّر تحديث حالة المناوبة. حاول مرة أخرى.");
      }
    } finally {
      setBusyId(null);
    }
  }

  return (
    <Card gap="sm" testID="captain-shifts-card">
      <Row
        justifyContent="space-between"
        alignItems="center"
        gap="sm"
        flexWrap="wrap"
      >
        <SectionTitle>مناوبات العمل</SectionTitle>
        <Button
          compact
          variant="ghost"
          disabled={loading || busyId !== null}
          onPress={() => void load()}
        >
          تحديث
        </Button>
      </Row>
      <Body color="muted">
        تابع مناوباتك المجدولة وابدأها أو أنهِها لربط التوفر بأهلية استقبال الطلبات والرحلات (القرار #273).
      </Body>
      {notice ? (
        <Banner tone="success" role="status">
          {notice}
        </Banner>
      ) : null}
      {error ? (
        <Banner tone="warning" role="alert">
          {error}
        </Banner>
      ) : null}
      {loading && shifts === null ? (
        <Body color="muted">جارٍ تحميل المناوبات…</Body>
      ) : shifts && shifts.length === 0 ? (
        <EmptyState
          title="لا توجد مناوبات مجدولة"
          description="ستظهر هنا المناوبات التي يجدولها فريق العمليات لحسابك."
        />
      ) : shifts ? (
        <Stack gap="sm">
          {shifts.map((shift) => (
            <Stack
              key={shift.id}
              gap="xs"
              padding="md"
              radius="control"
              borderWidth={1}
              borderColor="border"
            >
              <Row
                justifyContent="space-between"
                alignItems="center"
                gap="sm"
                flexWrap="wrap"
              >
                <Body emphasis="strong">{`مناوبة #${shift.id}`}</Body>
                <Badge tone={stateTone[shift.state]}>
                  {stateLabels[shift.state]}
                </Badge>
              </Row>
              <Body color="muted">
                {`${formatProductDateTime(shift.startsAt)} — ${formatProductDateTime(shift.endsAt)}`}
              </Body>
              {shift.note ? <Body>{shift.note}</Body> : null}
              {shift.state === "scheduled" && now < Date.parse(shift.startsAt) ? (
                <Body color="muted">يمكنك بدء المناوبة عند حلول موعدها.</Body>
              ) : null}
              {shift.state === "active" && now >= Date.parse(shift.endsAt) ? (
                <Body color="muted">انتهى وقت المناوبة. أنهِها لتحديث حالتها.</Body>
              ) : null}
              <Row gap="sm" flexWrap="wrap">
                {shift.state === "scheduled" ? (
                  <>
                    <Button
                      compact
                      variant="primary"
                      disabled={busyId !== null || now < Date.parse(shift.startsAt) || now >= Date.parse(shift.endsAt)}
                      onPress={() => void transition(shift, "start")}
                    >
                      بدء المناوبة
                    </Button>
                    <Button
                      compact
                      variant="ghost"
                      disabled={busyId !== null}
                      onPress={() => void transition(shift, "cancel")}
                    >
                      إلغاء
                    </Button>
                  </>
                ) : null}
                {shift.state === "active" ? (
                  <Button
                    compact
                    variant="secondary"
                    disabled={busyId !== null}
                    onPress={() => void transition(shift, "complete")}
                  >
                    إنهاء المناوبة
                  </Button>
                ) : null}
              </Row>
            </Stack>
          ))}
        </Stack>
      ) : null}
    </Card>
  );
}
