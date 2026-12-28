import type { RegisteredVehicleHold } from "@bthwani/api-client";
import { Alert, Button, Card, Input, Space } from "antd";

type Props = {
  busy: boolean;
  safetyAccess: boolean;
  vehicleIdInput: string;
  holdVehicleId: number | null;
  currentHoldVehicle: number;
  holdIdentityRev: string;
  holdReason: string;
  holdConditions: string;
  releaseNote: string;
  holds: RegisteredVehicleHold[];
  onVehicleIdInputChange: (value: string) => void;
  onLookupHolds: () => void;
  onHoldIdentityRevChange: (value: string) => void;
  onHoldReasonChange: (value: string) => void;
  onHoldConditionsChange: (value: string) => void;
  onPlaceHold: () => void;
  onReleaseNoteChange: (value: string) => void;
  onReleaseHold: (hold: RegisteredVehicleHold) => void;
};

export function AssignmentHoldsSection({
  busy,
  safetyAccess,
  vehicleIdInput,
  holdVehicleId,
  currentHoldVehicle,
  holdIdentityRev,
  holdReason,
  holdConditions,
  releaseNote,
  holds,
  onVehicleIdInputChange,
  onLookupHolds,
  onHoldIdentityRevChange,
  onHoldReasonChange,
  onHoldConditionsChange,
  onPlaceHold,
  onReleaseNoteChange,
  onReleaseHold,
}: Props) {
  return (
    <>
      <Card type="inner" size="small" title="إيقافات سلامة المركبة المسجلة">
        <Space direction="vertical" style={{ width: "100%" }}>
          <Space wrap>
            <Input
              placeholder="معرّف المركبة"
              value={vehicleIdInput}
              disabled={busy}
              onChange={(e) => onVehicleIdInputChange(e.target.value)}
              style={{ width: 160 }}
            />
            <Button disabled={busy} onClick={onLookupHolds}>عرض الإيقافات</Button>
          </Space>
          {safetyAccess && holdVehicleId === currentHoldVehicle ? (
            <Space wrap>
              <Input
                placeholder="إصدار الهوية"
                value={holdIdentityRev}
                onChange={(e) => onHoldIdentityRevChange(e.target.value)}
                style={{ width: 120 }}
              />
              <Input
                placeholder="سبب الإيقاف"
                value={holdReason}
                onChange={(e) => onHoldReasonChange(e.target.value)}
                style={{ width: 220 }}
              />
              <Input
                placeholder="شروط الإرجاع"
                value={holdConditions}
                onChange={(e) => onHoldConditionsChange(e.target.value)}
                style={{ width: 220 }}
              />
              <Button danger disabled={busy} onClick={onPlaceHold}>وضع إيقاف</Button>
            </Space>
          ) : null}
          {safetyAccess && holds.some((h) => h.active) ? (
            <Input
              placeholder="ملاحظة الإفراج (تُستخدم عند فك إيقاف نشط)"
              value={releaseNote}
              onChange={(e) => onReleaseNoteChange(e.target.value)}
              style={{ maxWidth: 460 }}
            />
          ) : null}
          {holds.map((h) => (
            <Alert
              key={h.id}
              type={h.active ? "error" : "success"}
              message={`إيقاف #${h.id} — مركبة #${h.vehicleId} (هوية ${h.identityRevision}): ${h.reason}`}
              description={`شروط الإرجاع: ${h.returnConditions}${h.releaseNote ? ` — ملاحظة الإفراج: ${h.releaseNote}` : ""}`}
              action={h.active ? (
                <Button size="small" disabled={busy} onClick={() => onReleaseHold(h)}>الإفراج</Button>
              ) : undefined}
            />
          ))}
        </Space>
      </Card>
    </>
  );
}
