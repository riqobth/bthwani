import {Card,Space,Typography,Form,Input,Button,Table} from 'antd';
import type {ColumnsType} from 'antd/es/table';
import type {StoreCommission} from '@bthwani/api-client';
type Props={commissions:StoreCommission[];columns:ColumnsType<StoreCommission>;loading:boolean;busyKey:string|null;
storeIdInput:string;setStoreIdInput:(v:string)=>void;bpsInput:string;setBpsInput:(v:string)=>void;onSave:()=>Promise<void>};
export function CommissionSettings({commissions,columns,loading,busyKey,storeIdInput,setStoreIdInput,bpsInput,setBpsInput,onSave}:Props){
return (
      <Card size="small" title="إعدادات العمولة التجريبية للمتاجر">
        <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
          <Typography.Text type="secondary">إعدادات للبيئة التجريبية فقط؛ ليست اتفاقيات تجارية معتمدة. لا تغيّر شروط الطلبات السابقة.</Typography.Text>
          <Form className="operator-form-grid" layout="vertical" onFinish={() => void onSave()} style={{ rowGap: 12 }}>
            <Form.Item label="رقم المتجر" htmlFor="commission-store-id" required>
              <Input
                id="commission-store-id"
                inputMode="numeric"
                dir="ltr"
                value={storeIdInput}
                onChange={event => setStoreIdInput(event.target.value)}
                disabled={busyKey !== null}
              />
            </Form.Item>
            <Form.Item label="نسبة العمولة (bps)" htmlFor="commission-bps" required>
              <Input
                id="commission-bps"
                inputMode="numeric"
                dir="ltr"
                value={bpsInput}
                onChange={event => setBpsInput(event.target.value)}
                disabled={busyKey !== null}
              />
            </Form.Item>
            <Form.Item>
              <Button
                type="primary"
                htmlType="submit"
                loading={busyKey === 'commission'}
                disabled={busyKey !== null && busyKey !== 'commission'}
              >
                حفظ العمولة
              </Button>
            </Form.Item>
          </Form>
          <Table<StoreCommission>
            rowKey="storeId"
            columns={columns}
            dataSource={commissions}
            loading={loading}
            pagination={false}
            scroll={{ x: 'max-content' }}
            locale={{
              emptyText: <Typography.Text type="secondary">لا توجد متاجر مسجلة حاليًا.</Typography.Text>,
            }}
          />
        </Space>
      </Card>
 );
}
