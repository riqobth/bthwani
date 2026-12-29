import { useEffect, useState } from 'react';
import {
  Alert,
  Button,
  Card,
  Input,
  InputNumber,
  Select,
  Space,
  Tag,
  Typography,
} from 'antd';
import { formatProductDateTime } from '@bthwani/ui/shared/product-date-time';
import {
  ServiceError,
  type productClient,
  type Session,
  type SupportTempAccessGrant,
  type SupportTempAccessScopeKind,
} from '@bthwani/api-client';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type Client = ReturnType<typeof productClient>;

const SCOPE_LABELS: Record<SupportTempAccessScopeKind, string> = {
  account: 'حساب',
  order: 'طلب',
  store: 'متجر',
};

const STATE_META: Record<
  SupportTempAccessGrant['state'],
  { label: string; color: 'success' | 'default' | 'error' }
> = {
  active: { label: 'نشط', color: 'success' },
  expired: { label: 'منتهي', color: 'default' },
  revoked: { label: 'مُلغى', color: 'error' },
};

export interface SupportTempAccessPanelProps {
  client: Client;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

export function SupportTempAccessPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: SupportTempAccessPanelProps) {
  const [grants, setGrants] = useState<SupportTempAccessGrant[]>();
  const [version, setVersion] = useState(0);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [busy, setBusy] = useState(false);

  // Grant form state
  const [supportPersonId, setSupportPersonId] = useState<number | null>(5);
  const [targetPersonId, setTargetPersonId] = useState<number | null>(7101);
  const [scopeKind, setScopeKind] = useState<SupportTempAccessScopeKind>('account');
  const [scopeId, setScopeId] = useState<number | null>(7101);
  const [ttlSeconds, setTtlSeconds] = useState<number | null>(1800);
  const [reason, setReason] = useState('');

  // Verify form state
  const [verifyScopeKind, setVerifyScopeKind] = useState<SupportTempAccessScopeKind>('account');
  const [verifyScopeId, setVerifyScopeId] = useState<number | null>(7101);
  const [verifiedGrant, setVerifiedGrant] = useState<SupportTempAccessGrant | null>(null);

  // Revoke state per grant
  const [revokeReasons, setRevokeReasons] = useState<Record<number, string>>({});

  const { handle: handleScopedError } = useOperatorScopedAccess(
    client,
    session,
    onUnauthorized,
    onForbidden,
  );

  // biome-ignore lint/correctness/useExhaustiveDependencies: version triggers a fresh read from the server.
  useEffect(() => {
    let live = true;
    setError('');
    void client
      .listSupportTempAccess(session)
      .then((items) => {
        if (live) setGrants(items);
      })
      .catch((e: unknown) => {
        if (!live) return;
        if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
          setGrants(undefined);
          handleScopedError(e);
          if (e.status === 403) {
            setError('لا تتوفر صلاحية عرض تصاريح الوصول المؤقت للدعم.');
          }
          return;
        }
        setError('تعذّر تحميل تصاريح الوصول المؤقت للدعم.');
      });
    return () => {
      live = false;
    };
  }, [client, session, version]);

  async function handleGrant() {
    const trimmedReason = reason.trim();
    if (
      !supportPersonId ||
      !targetPersonId ||
      !scopeId ||
      !ttlSeconds ||
      ttlSeconds < 60 ||
      ttlSeconds > 14400 ||
      !trimmedReason
    ) {
      setError('تحقق من جميع حقول المنح والمدة (60 إلى 14400 ثانية) والسبب.');
      return;
    }
    setBusy(true);
    setError('');
    setNotice('');
    try {
      await client.grantSupportTempAccess(session, {
        requestId: crypto.randomUUID(),
        supportPersonId,
        targetPersonId,
        scopeKind,
        scopeId,
        ttlSeconds,
        reason: trimmedReason,
      });
      setReason('');
      setNotice('تم منح وصول دعم مؤقت للقراءة فقط.');
      setVersion((v) => v + 1);
    } catch (e: unknown) {
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        handleScopedError(e);
      }
      setError('تعذّر إنشاء تصريح الوصول المؤقت. تحقق من البيانات والصلاحية.');
    } finally {
      setBusy(false);
    }
  }

  async function handleVerify() {
    if (!verifyScopeId) {
      setError('أدخل معرف النطاق للتحقق.');
      return;
    }
    setBusy(true);
    setError('');
    setNotice('');
    setVerifiedGrant(null);
    try {
      const result = await client.verifySupportTempAccess(
        session,
        verifyScopeKind,
        verifyScopeId,
      );
      setVerifiedGrant(result);
      setNotice(`يوجد تصريح نشط للقراءة فقط (رقم #${result.id}).`);
    } catch (e: unknown) {
      if (e instanceof ServiceError && e.status === 401) {
        handleScopedError(e);
        return;
      }
      if (e instanceof ServiceError && e.status === 403) {
        setNotice('لا يوجد تصريح وصول مؤقت نشط لهذا النطاق.');
        return;
      }
      setError('تعذّر التحقق من صلاحية الوصول المؤقت.');
    } finally {
      setBusy(false);
    }
  }

  async function handleRevoke(grant: SupportTempAccessGrant) {
    const revokeReason = (revokeReasons[grant.id] ?? '').trim();
    if (!revokeReason) {
      setError('أدخل سبب الإلغاء قبل سحب التصريح.');
      return;
    }
    setBusy(true);
    setError('');
    setNotice('');
    try {
      await client.revokeSupportTempAccess(session, grant.id, {
        requestId: crypto.randomUUID(),
        expectedRevision: grant.revision,
        reason: revokeReason,
      });
      setRevokeReasons((prev) => {
        const next = { ...prev };
        delete next[grant.id];
        return next;
      });
      setNotice(`تم إلغاء التصريح #${grant.id}.`);
      setVersion((v) => v + 1);
    } catch (e: unknown) {
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        handleScopedError(e);
      } else if (e instanceof ServiceError && e.status === 409) {
        setError('تغيّرت نسخة التصريح. تم تحديث القائمة؛ أعد المحاولة.');
        setVersion((v) => v + 1);
        return;
      }
      setError('تعذّر إلغاء التصريح.');
    } finally {
      setBusy(false);
    }
  }

  return (
    <Card
      title="تصاريح الوصول المؤقت للدعم (قراءة فقط)"
      extra={
        <Button disabled={busy} onClick={() => setVersion((v) => v + 1)}>
          تحديث التصاريح
        </Button>
      }
    >
      <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
        {error ? <Alert type="error" title={error} /> : null}
        {notice ? <Typography.Text role="status">{notice}</Typography.Text> : null}

        <Card size="small" title="منح تصريح مؤقت جديد">
          <Space wrap align="end">
            <div>
              <Typography.Text type="secondary">معرف موظف الدعم</Typography.Text>
              <div>
                <InputNumber
                  aria-label="معرف موظف الدعم"
                  min={1}
                  value={supportPersonId}
                  onChange={(v) => setSupportPersonId(v)}
                />
              </div>
            </div>
            <div>
              <Typography.Text type="secondary">معرف صاحب البيانات</Typography.Text>
              <div>
                <InputNumber
                  aria-label="معرف صاحب البيانات"
                  min={1}
                  value={targetPersonId}
                  onChange={(v) => setTargetPersonId(v)}
                />
              </div>
            </div>
            <div>
              <Typography.Text type="secondary">نوع النطاق</Typography.Text>
              <div>
                <Select<SupportTempAccessScopeKind>
                  aria-label="نوع النطاق"
                  style={{ minWidth: 110 }}
                  value={scopeKind}
                  onChange={setScopeKind}
                  options={[
                    { value: 'account', label: 'حساب' },
                    { value: 'order', label: 'طلب' },
                    { value: 'store', label: 'متجر' },
                  ]}
                />
              </div>
            </div>
            <div>
              <Typography.Text type="secondary">معرف النطاق</Typography.Text>
              <div>
                <InputNumber
                  aria-label="معرف النطاق"
                  min={1}
                  value={scopeId}
                  onChange={(v) => setScopeId(v)}
                />
              </div>
            </div>
            <div>
              <Typography.Text type="secondary">المدة (ثانية)</Typography.Text>
              <div>
                <InputNumber
                  aria-label="المدة بالثواني"
                  min={60}
                  max={14400}
                  value={ttlSeconds}
                  onChange={(v) => setTtlSeconds(v)}
                />
              </div>
            </div>
          </Space>
          <Space wrap style={{ width: '100%', marginTop: 8 }}>
            <Input
              aria-label="سبب منح الوصول المؤقت"
              placeholder="سبب المنح (حتى 240 حرفًا)"
              maxLength={240}
              style={{ minWidth: 280 }}
              value={reason}
              onChange={(e) => setReason(e.target.value)}
            />
            <Button
              type="primary"
              loading={busy}
              disabled={!reason.trim() || !supportPersonId || !targetPersonId || !scopeId || !ttlSeconds}
              onClick={() => void handleGrant()}
            >
              منح وصول مؤقت
            </Button>
          </Space>
        </Card>

        <Card size="small" title="التحقق من وصول نشط لنطاق">
          <Space wrap>
            <Select<SupportTempAccessScopeKind>
              aria-label="نوع النطاق للتحقق"
              style={{ minWidth: 110 }}
              value={verifyScopeKind}
              onChange={setVerifyScopeKind}
              options={[
                { value: 'account', label: 'حساب' },
                { value: 'order', label: 'طلب' },
                { value: 'store', label: 'متجر' },
              ]}
            />
            <InputNumber
              aria-label="معرف النطاق للتحقق"
              min={1}
              value={verifyScopeId}
              onChange={(v) => setVerifyScopeId(v)}
            />
            <Button loading={busy} onClick={() => void handleVerify()}>
              تحقق من الصلاحية
            </Button>
            {verifiedGrant ? (
              <Tag color="success">
                نشط #{verifiedGrant.id} · قراءة فقط · ينتهي {formatProductDateTime(verifiedGrant.expiresAt)}
              </Tag>
            ) : null}
          </Space>
        </Card>

        <div>
          {!grants ? (
            !error ? (
              <Typography.Text type="secondary">جارٍ التحميل…</Typography.Text>
            ) : null
          ) : grants.length === 0 ? (
            <Typography.Text type="secondary">لا توجد تصاريح وصول مؤقت مسجلة.</Typography.Text>
          ) : (
            <Space orientation="vertical" size="small" style={{ width: '100%' }}>
              {grants.map((grant) => {
                const stateMeta = STATE_META[grant.state];
                return (
                  <Card size="small" key={grant.id}>
                    <Space orientation="vertical" size={4} style={{ width: '100%' }}>
                      <Space wrap>
                        <Typography.Text strong>
                          تصريح #{grant.id} · {SCOPE_LABELS[grant.scopeKind]} #{grant.scopeId}
                        </Typography.Text>
                        <Tag color={stateMeta.color}>{stateMeta.label}</Tag>
                        {grant.readOnly ? <Tag color="processing">قراءة فقط</Tag> : null}
                        <Typography.Text type="secondary">
                          النسخة {grant.revision}
                        </Typography.Text>
                      </Space>
                      <Typography.Text type="secondary">
                        الدعم #{grant.supportPersonId} · الهدف #{grant.targetPersonId} · ينتهي{' '}
                        {formatProductDateTime(grant.expiresAt)}
                      </Typography.Text>
                      <Typography.Text>السبب: {grant.reason}</Typography.Text>
                      {grant.revokedAt ? (
                        <Typography.Text type="secondary">
                          أُلغي في {formatProductDateTime(grant.revokedAt)}
                        </Typography.Text>
                      ) : null}
                      {grant.state === 'active' ? (
                        <Space wrap style={{ marginTop: 4 }}>
                          <Input
                            aria-label={`سبب إلغاء التصريح ${grant.id}`}
                            placeholder="سبب الإلغاء"
                            maxLength={240}
                            style={{ minWidth: 220 }}
                            value={revokeReasons[grant.id] ?? ''}
                            onChange={(e) =>
                              setRevokeReasons((prev) => ({
                                ...prev,
                                [grant.id]: e.target.value,
                              }))
                            }
                          />
                          <Button
                            danger
                            loading={busy}
                            disabled={!(revokeReasons[grant.id] ?? '').trim()}
                            onClick={() => void handleRevoke(grant)}
                          >
                            إلغاء التصريح
                          </Button>
                        </Space>
                      ) : null}
                    </Space>
                  </Card>
                );
              })}
            </Space>
          )}
        </div>
      </Space>
    </Card>
  );
}
