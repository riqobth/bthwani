import { useCallback, useEffect, useState } from 'react';
import {
  Alert,
  Button,
  Card,
  Form,
  Input,
  Space,
  Switch,
  Select,
  Table,
  Tag,
  Typography,
} from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  type CaptainAccount,
  isDefiniteWriteRejection, ServiceError,
  parseIntegerInput,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';
import { StaleCaptainsPanel } from './StaleCaptainsPanel';
import { CaptainShiftsPanel } from './CaptainShiftsPanel';
import { CaptainJoiningPanel } from './CaptainJoiningPanel';

type OperatorClient = ReturnType<typeof productClient>;

interface CaptainAdmissionPanelProps {
  client: OperatorClient;
  session: Session;
  personId?: number;
  activeOnly?: boolean;
  initialView?: 'accounts' | 'joining';
  onViewChange?: (view: 'accounts' | 'joining') => void;
  onShowAll: () => void;
  onClearTarget: () => void;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

export function CaptainAdmissionPanel({
  client,
  session,
  personId,
  activeOnly=false,
  initialView='accounts',
  onViewChange,
  onShowAll,
  onClearTarget,
  onUnauthorized,
  onForbidden,
}: CaptainAdmissionPanelProps) {
  const [section, setSection] = useState<'accounts' | 'joining'>(initialView);
  useEffect(() => {
    setSection(initialView);
  }, [initialView]);
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<CaptainAccount[]>([]);
  const [loading, setLoading] = useState(false);
  const [loaded, setLoaded] = useState(false);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [personInput, setPersonInput] = useState('');
  const [activeInput, setActiveInput] = useState(true);
  const [editing,setEditing]=useState(false);
  const [serviceInput, setServiceInput] = useState<'delivery'|'passenger'|undefined>();
  const serviceLabels = {delivery:'التوصيل والتسوق',passenger:'نقل الركاب',unassigned:'غير محدد'};
  const [notice, setNotice] = useState<{ type: 'success' | 'error' | 'warning'; text: string } | null>(null);

  const handleServiceError = useCallback(
    (err: unknown, fallback: string) => {
      if (err instanceof ServiceError) {
        if (err.status === 401 || err.status === 403) {
          handleScopedError(err);
          if (err.status === 403) setNotice({ type: 'warning', text: 'لا تتوفر صلاحية إدارة حسابات الكباتن لهذا الحساب.' });
          return;
        }
        if (err.status === 404) {
          setNotice({ type: 'error', text: 'الشخص غير موجود.' });
          return;
        }
        if (err.status === 409) {
          setNotice({type:'warning',text:'تعذر تغيير النشاط. تحقق من انتهاء المهام الجارية وحدد النشاط قبل التفعيل.'});return;
        }
        if (err.status === 400) {
          setNotice({ type: 'error', text: 'المدخلات غير صالحة.' });
          return;
        }
      }
      setNotice({ type: 'error', text: fallback });
    },
    [handleScopedError],
  );

  const loadCaptains = useCallback(async () => {
    setLoading(true);
    setLoaded(false);
    setNotice(null);
    try {
      const list = await client.operatorCaptains(session);
      setRows(list);
      setLoaded(true);
      return true;
    } catch (err) {
      handleServiceError(err, 'تعذر تحميل قائمة الكباتن.');
      return false;
    } finally {
      setLoading(false);
    }
  }, [client, handleServiceError, session]);

  useEffect(() => {
    void loadCaptains();
  }, [loadCaptains]);

  async function updateCaptain(targetPersonId: number, active: boolean, key: string, service?: 'delivery'|'passenger') {
    if (busyKey !== null) return;
    setBusyKey(key);
    setNotice(null);
    try {
      const saved = await client.setCaptainState(session, targetPersonId, { active, ...(service ? {service} : {}) });
      const refreshed=await loadCaptains();
      setNotice({
        type: refreshed?'success':'warning',
        text: `تم تحديث حالة الكابتن للشخص رقم ${saved.personId} إلى ${saved.active ? 'نشط' : 'موقوف'}.${refreshed?'':' تعذر تحديث القائمة.'}`,
      });
    } catch (err) {
      if (!isDefiniteWriteRejection(err)) {
        const refreshed=await loadCaptains();
        setNotice({type:'warning',text:refreshed
          ?'لم تتأكد نتيجة التحديث. راجع حالة الكابتن الحالية قبل إعادة المحاولة.'
          :'لم تتأكد نتيجة التحديث وتعذر تحديث القائمة. حدّثها قبل إعادة المحاولة.'});
      } else {
        handleServiceError(err, 'تعذر حفظ حالة الكابتن.');
      }
    } finally {
      setBusyKey(null);
    }
  }

  async function rejectRequest(record:CaptainAccount) {
    if(busyKey!==null)return;
    setBusyKey(`reject-${record.personId}`);
    try {
      await client.setCaptainState(session,record.personId,{active:record.active,rejectRequest:true});
      await loadCaptains();
      setNotice({type:'success',text:'تم رفض طلب تغيير النشاط.'});
    } catch(err) {
      if(!isDefiniteWriteRejection(err))await loadCaptains();
      handleServiceError(err,'تعذر تأكيد رفض الطلب. حدّث القائمة للتحقق.');
    } finally {setBusyKey(null)}
  }

  async function handleFormSubmit() {
    const personId = parseIntegerInput(personInput, 1, Number.MAX_SAFE_INTEGER);
    if (personId === null) {
      setNotice({ type: 'error', text: 'أدخل رقم شخص صحيحًا.' });
      return;
    }
    if (activeInput && !serviceInput && !rows.some(row=>row.personId===personId && row.service!=='unassigned')) {
      setNotice({type:'error',text:'حدد نشاط الكابتن أولاً.'}); return;
    }
    await updateCaptain(personId, activeInput, 'form', serviceInput);
  }

  const columns: ColumnsType<CaptainAccount> = [
    { title: 'رقم الشخص', dataIndex: 'personId', key: 'personId', width: 130 },
    {
      title: 'الحالة',
      dataIndex: 'active',
      key: 'active',
      width: 120,
      render: (active: boolean) => (
        <Tag color={active ? 'success' : 'error'}>{active ? 'نشط' : 'موقوف'}</Tag>
      ),
    },
    { title:'طلب التغيير', dataIndex:'requestedService', key:'requestedService', render:(service:CaptainAccount['requestedService'])=>service==='none'?'—':serviceLabels[service] },
    { title:'النشاط', dataIndex:'service', key:'service', render:(service:CaptainAccount['service'])=>serviceLabels[service] },
    {
      title: 'الإجراء',
      key: 'actions',
      render: (_, record) => (
        <Space wrap>
        {record.requestedService!=='none'?<>
          <Button size="small" disabled={busyKey!==null} onClick={()=>{
            setEditing(true);setPersonInput(String(record.personId));setActiveInput(record.active);
            setServiceInput(record.requestedService==='none'?undefined:record.requestedService);
          }}>مراجعة الطلب</Button>
          <Button size="small" disabled={busyKey!==null} onClick={()=>void rejectRequest(record)}>رفض الطلب</Button>
        </>:null}
        <Button size="small" disabled={busyKey!==null} onClick={()=>{
          setEditing(true);setPersonInput(String(record.personId)); setActiveInput(record.active);
          setServiceInput(record.service==='unassigned'?undefined:record.service);
        }}>تعديل النشاط</Button>
        <Button
          type={record.active ? 'default' : 'primary'}
          danger={record.active}
          size="small"
          loading={busyKey === `row-${record.personId}`}
          disabled={busyKey !== null}
          onClick={() => {
            if(!record.active && record.service==='unassigned'){
              setEditing(true);setPersonInput(String(record.personId));setActiveInput(true);setServiceInput(undefined);return;
            }
            void updateCaptain(record.personId, !record.active, `row-${record.personId}`);
          }}
        >
          {record.active ? 'إيقاف' : 'تفعيل'}
        </Button>
        </Space>
      ),
    },
  ];

  return (
    <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
      <Space wrap>
        <Button
          type={section === 'accounts' ? 'primary' : 'default'}
          onClick={() => {
            setSection('accounts');
            onViewChange?.('accounts');
          }}
        >
          حسابات الكباتن والمناوبات
        </Button>
        <Button
          type={section === 'joining' ? 'primary' : 'default'}
          onClick={() => {
            setSection('joining');
            onViewChange?.('joining');
          }}
        >
          طلبات الانضمام
        </Button>
      </Space>
      {section === 'joining' ? (
        <CaptainJoiningPanel
          client={client}
          session={session}
          onUnauthorized={onUnauthorized}
          onForbidden={onForbidden}
        />
      ) : (
      <>
      {notice ? <Alert type={notice.type} showIcon title={notice.text} /> : null}
      {activeOnly?<Card size="small" title="الكباتن النشطون"
        extra={<Button onClick={onShowAll}>عرض جميع الكباتن</Button>}>
        <Typography.Text type="secondary">تعرض القائمة حسابات الكباتن النشطة حسب آخر قراءة.</Typography.Text>
        <Button onClick={()=>void loadCaptains()} loading={loading} disabled={busyKey!==null}>تحديث الكباتن</Button>
      </Card>:null}
      {personId!==undefined?<Card size="small" title={`حساب الكابتن #${personId}`}
        extra={<Button onClick={onClearTarget}>عرض جميع الكباتن</Button>}>
        <Space orientation="vertical">
          {loaded&&!rows.some(row=>row.personId===personId)?<Typography.Text type="secondary">لم يظهر هذا الكابتن في القائمة المصرح بها.</Typography.Text>:null}
          <Button onClick={()=>void loadCaptains()} loading={loading} disabled={busyKey!==null}>تحديث الكباتن</Button>
        </Space>
      </Card>:null}
      {((personId===undefined&&!activeOnly)||editing)?<Card size="small" title="قبول أو تحديث كابتن">
        <Form className="operator-form-grid" layout="vertical" onFinish={() => void handleFormSubmit()} style={{ rowGap: 12 }}>
          <Form.Item label="رقم الشخص" htmlFor="captain-person-id" required>
            <Input
              id="captain-person-id"
              inputMode="numeric"
              dir="ltr"
              value={personInput}
              onChange={event => setPersonInput(event.target.value)}
              disabled={busyKey !== null}
            />
          </Form.Item>
          <Form.Item label="نشاط الكابتن">
            <Select value={serviceInput} onChange={setServiceInput} allowClear disabled={busyKey!==null}
              placeholder="اختر النشاط" options={[
                {value:'delivery',label:serviceLabels.delivery},
                {value:'passenger',label:serviceLabels.passenger}
              ]}/>
            <Typography.Text type="secondary">يتطلب تغيير النشاط انتهاء المهام الجارية.</Typography.Text>
          </Form.Item>
          <Form.Item label="حالة الكابتن" htmlFor="captain-active-switch">
            <Switch
              id="captain-active-switch"
              checked={activeInput}
              onChange={setActiveInput}
              checkedChildren="نشط"
              unCheckedChildren="موقوف"
              disabled={busyKey !== null}
            />
          </Form.Item>
          <Form.Item>
            <Button type="primary" htmlType="submit" loading={busyKey === 'form'} disabled={busyKey !== null && busyKey !== 'form'}>
              حفظ حالة الكابتن
            </Button>
          </Form.Item>
          <Form.Item>
            <Button onClick={() => void loadCaptains()} loading={loading} disabled={busyKey !== null}>
              تحديث الكباتن
            </Button>
          </Form.Item>
        </Form>
      </Card>:null}
      <Table<CaptainAccount>
        rowKey="personId"
        columns={columns}
        dataSource={loaded?rows.filter(row=>(personId===undefined||row.personId===personId)&&(!activeOnly||row.active)):[]}
        loading={loading}
        pagination={false}
        scroll={{ x: 'max-content' }}
        locale={{
          emptyText: <Typography.Text type="secondary">{loaded?'لا يوجد كباتن مطابقون.':'قائمة الكباتن غير متاحة.'}</Typography.Text>,
        }}
      />
      <StaleCaptainsPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} />
      <CaptainShiftsPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} />
      </>
      )}
    </Space>
  );
}
