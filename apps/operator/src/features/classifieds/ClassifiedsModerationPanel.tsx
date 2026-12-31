import {
  type ClassifiedOperatorListing,
  type ClassifiedOperatorReport,
  formatMoney,
  type productClient,
  ServiceError,
  type Session,
} from "@bthwani/api-client";
import {
  Alert,
  Button,
  Card,
  Empty,
  Input,
  Space,
  Table,
  Tabs,
  Tag,
  Typography,
} from "antd";
import { useCallback, useEffect, useState } from "react";

const stateLabels: Record<string, { label: string; color: string }> = {
  draft: { label: "مسودة", color: "default" },
  pending_review: { label: "قيد المراجعة", color: "processing" },
  published: { label: "منشور", color: "success" },
  rejected: { label: "مرفوض", color: "error" },
  sold: { label: "مباع", color: "default" },
  withdrawn: { label: "مسحوب", color: "default" },
  suspended: { label: "موقوف", color: "warning" },
  expired: { label: "منتهي", color: "default" },
  open: { label: "مفتوح", color: "warning" },
  dismissed: { label: "مرفوض", color: "default" },
  actioned: { label: "تم الإجراء", color: "success" },
};

export function ClassifiedsModerationPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}) {
  const [listings, setListings] = useState<ClassifiedOperatorListing[]>([]);
  const [reports, setReports] = useState<ClassifiedOperatorReport[]>([]);
  const [loading, setLoading] = useState(false);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [note, setNote] = useState("");
  const [error, setError] = useState<string | null>(null);

  const loadAll = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const [lPage, rPage] = await Promise.all([
        client.listOperatorClassifiedListings(session),
        client.listOperatorClassifiedReports(session),
      ]);
      setListings(lPage.items);
      setReports(rPage.items);
    } catch (err) {
      if (err instanceof ServiceError && err.status === 401) {
        onUnauthorized();
        return;
      }
      if (err instanceof ServiceError && err.status === 403) {
        onForbidden();
        return;
      }
      setError("تعذر تحميل قائمة مراجعة السوق المفتوح.");
    } finally {
      setLoading(false);
    }
  }, [client, session, onUnauthorized, onForbidden]);

  useEffect(() => {
    void loadAll();
  }, [loadAll]);

  async function decide(
    item: ClassifiedOperatorListing,
    decision: "approve" | "reject" | "suspend" | "restore",
  ) {
    setBusyId(`l-${item.id}`);
    setError(null);
    try {
      await client.decideOperatorClassifiedListing(session, item.id, {
        commandId: crypto.randomUUID(),
        expectedRevision: item.revision,
        decision,
        note: note.trim(),
      });
      setNote("");
      await loadAll();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 401) {
        onUnauthorized();
        return;
      }
      if (err instanceof ServiceError && err.status === 403) {
        onForbidden();
        return;
      }
      setError("تعذر تنفيذ القرار. حدّث القائمة وحاول مجددًا.");
    } finally {
      setBusyId(null);
    }
  }

  async function resolveReport(
    rep: ClassifiedOperatorReport,
    resolution: "dismiss" | "suspend_listing",
  ) {
    setBusyId(`r-${rep.id}`);
    setError(null);
    try {
      await client.resolveOperatorClassifiedReport(session, rep.id, {
        commandId: crypto.randomUUID(),
        resolution,
        note: note.trim(),
      });
      setNote("");
      await loadAll();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 401) {
        onUnauthorized();
        return;
      }
      if (err instanceof ServiceError && err.status === 403) {
        onForbidden();
        return;
      }
      setError("تعذر معالجة البلاغ.");
    } finally {
      setBusyId(null);
    }
  }

  return (
    <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
      {error ? <Alert type="error" showIcon title={error} /> : null}
      <Card size="small">
        <Space wrap>
          <Input
            placeholder="ملاحظة المراجعة أو القرار (اختياري)"
            value={note}
            onChange={(e) => setNote(e.target.value)}
            style={{ minWidth: 280 }}
          />
          <Button onClick={() => void loadAll()} loading={loading}>
            تحديث القوائم
          </Button>
        </Space>
      </Card>

      <Tabs
        items={[
          {
            key: "listings",
            label: `مراجعة الإعلانات (${listings.filter((l) => l.latestRevisionState === "pending_review").length})`,
            children: (
              <Table
                rowKey="id"
                loading={loading}
                dataSource={listings}
                locale={{
                  emptyText: <Empty description="لا توجد إعلانات للمراجعة" />,
                }}
                columns={[
                  {
                    title: "الإعلان",
                    render: (_, row) => (
                      <Space orientation="vertical" size={2}>
                        <Typography.Text strong>{row.title}</Typography.Text>
                        <Typography.Text type="secondary">
                          {row.categoryNameAr} · {row.cityName}
                          {row.priceMinor !== null
                            ? ` · ${formatMoney(row.priceMinor, row.currency)}`
                            : ""}
                        </Typography.Text>
                      </Space>
                    ),
                  },
                  {
                    title: "الحالة",
                    render: (_, row) => {
                      const st = stateLabels[row.state] ?? {
                        label: row.state,
                        color: "default",
                      };
                      return (
                        <Space>
                          <Tag color={st.color}>{st.label}</Tag>
                          {row.latestRevisionState === "pending_review" ? (
                            <Tag color="processing">نسخة بانتظار المراجعة</Tag>
                          ) : null}
                          {row.openReportCount > 0 ? (
                            <Tag color="error">{row.openReportCount} بلاغ</Tag>
                          ) : null}
                        </Space>
                      );
                    },
                  },
                  {
                    title: "الإجراء",
                    render: (_, row) => (
                      <Space wrap>
                        {row.latestRevisionState === "pending_review" &&
                        row.state !== "suspended" ? (
                          <>
                            <Button
                              type="primary"
                              size="small"
                              loading={busyId === `l-${row.id}`}
                              onClick={() => void decide(row, "approve")}
                            >
                              اعتماد
                            </Button>
                            <Button
                              danger
                              size="small"
                              loading={busyId === `l-${row.id}`}
                              onClick={() => void decide(row, "reject")}
                            >
                              رفض
                            </Button>
                          </>
                        ) : null}
                        {row.state !== "suspended" ? (
                          <Button
                            size="small"
                            loading={busyId === `l-${row.id}`}
                            onClick={() => void decide(row, "suspend")}
                          >
                            إيقاف
                          </Button>
                        ) : row.hasApprovedRevision ? (
                          <Button
                            size="small"
                            loading={busyId === `l-${row.id}`}
                            onClick={() => void decide(row, "restore")}
                          >
                            إعادة تفعيل
                          </Button>
                        ) : null}
                      </Space>
                    ),
                  },
                ]}
              />
            ),
          },
          {
            key: "reports",
            label: `البلاغات (${reports.filter((r) => r.state === "open").length})`,
            children: (
              <Table
                rowKey="id"
                loading={loading}
                dataSource={reports}
                locale={{
                  emptyText: <Empty description="لا توجد بلاغات مفتوحة" />,
                }}
                columns={[
                  {
                    title: "الإعلان",
                    render: (_, row) => (
                      <Space orientation="vertical" size={2}>
                        <Typography.Text strong>
                          {row.listingTitle}
                        </Typography.Text>
                        <Typography.Text type="secondary">
                          السبب: {row.reason}
                          {row.details ? ` · ${row.details}` : ""}
                        </Typography.Text>
                      </Space>
                    ),
                  },
                  {
                    title: "الحالة",
                    render: (_, row) => {
                      const st = stateLabels[row.state] ?? {
                        label: row.state,
                        color: "default",
                      };
                      return <Tag color={st.color}>{st.label}</Tag>;
                    },
                  },
                  {
                    title: "الإجراء",
                    render: (_, row) =>
                      row.state === "open" ? (
                        <Space wrap>
                          <Button
                            size="small"
                            loading={busyId === `r-${row.id}`}
                            onClick={() => void resolveReport(row, "dismiss")}
                          >
                            رفض البلاغ
                          </Button>
                          <Button
                            danger
                            size="small"
                            loading={busyId === `r-${row.id}`}
                            onClick={() =>
                              void resolveReport(row, "suspend_listing")
                            }
                          >
                            إيقاف الإعلان
                          </Button>
                        </Space>
                      ) : null,
                  },
                ]}
              />
            ),
          },
        ]}
      />
    </Space>
  );
}
