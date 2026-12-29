import { useCallback, useEffect, useState } from "react";
import {
  type CaptainFreshnessStatus,
  type ProductClient,
  type Session,
} from "@bthwani/api-client";
import { Banner, Body, Button, Row, Stack } from "@bthwani/ui/components";

/**
 * Decision #277: Alert the Captain when their location heartbeat is stale or
 * they have been temporarily excluded from automatic dispatch.
 */
export function LocationFreshnessBanner({
  client,
  session,
}: {
  client: ProductClient;
  session: Session;
}) {
  const [status, setStatus] = useState<CaptainFreshnessStatus | null>(null);
  const [refreshing, setRefreshing] = useState(false);

  const load = useCallback(async () => {
    setRefreshing(true);
    try {
      const next = await client.getCaptainLocationFreshness(session, 15);
      setStatus(next);
    } catch {
      // Non-blocking notice: dispatch board owns primary error recovery.
    } finally {
      setRefreshing(false);
    }
  }, [client, session]);

  useEffect(() => {
    void load();
  }, [load]);

  if (!status || !status.available || (!status.isStale && !status.staleLocationExcluded)) {
    return null;
  }

  return (
    <Banner tone="warning" role="alert">
      <Stack gap="xs">
        <Body>{status.staleLocationExcluded
          ? "تم استبعادك مؤقتًا من الإسناد التلقائي بسبب تقادم تحديث موقعك. أرسل نبضة موقع حديثة للعودة تلقائيًا (القرار #277)."
          : `آخر تحديث لموقعك قديم${status.ageMinutes !== null ? ` (${status.ageMinutes} دقيقة)` : ""}. حدّث موقعك لتفادي الاستبعاد المؤقت من الإسناد التلقائي.`}</Body>
        <Row gap="sm">
          <Button
            compact
            variant="secondary"
            disabled={refreshing}
            onPress={() => void load()}
          >
            {refreshing ? "جارٍ التحقق…" : "إعادة التحقق"}
          </Button>
        </Row>
      </Stack>
    </Banner>
  );
}
