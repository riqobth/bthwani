import { useState } from "react";
import { Button, Checkbox, Input, Select, Space, Typography } from "antd";
import type {
  AssignmentDocumentType,
  VehicleAssignmentDocumentRule,
  VehicleServicePolicy,
  VehicleServicePolicyRules,
} from "@bthwani/api-client";
import {vehicles, documents, expiryOptions, classes} from './vehicle-policy-options';

type VehicleType = VehicleServicePolicyRules["vehicleTypes"][number];
type Expiry = VehicleAssignmentDocumentRule["expiry"];

// Start unpublished policies empty. Every publication requires a fresh review.
export function VehiclePolicyEditor({
  policy,
  busy,
  onPublish,
}: {
  policy: VehicleServicePolicy;
  busy: boolean;
  onPublish: (rules: VehicleServicePolicyRules) => void;
}) {
  const [rules, setRules] = useState<VehicleServicePolicyRules>(
    () => policy.policy ?? { vehicleTypes: [], documents: [], timeZone: "" },
  );
  const [reviewed, setReviewed] = useState(false);
  function update(next: VehicleServicePolicyRules) {
    setRules(next);
    setReviewed(false);
  }
  function selectDocuments(types: AssignmentDocumentType[]) {
    update({
      ...rules,
      documents: types.map(
        (type) =>
          rules.documents.find((d) => d.type === type) ?? {
            type,
            expiry: "inclusive",
          },
      ),
    });
  }
  function documentExpiry(type: AssignmentDocumentType, expiry: Expiry) {
    update({
      ...rules,
      documents: rules.documents.map((d) =>
        d.type === type ? { ...d, expiry } : d,
      ),
    });
  }
  return (
    <Space orientation="vertical" style={{ width: "100%" }}>
      <Typography.Text>أنواع المركبات المسموحة</Typography.Text>
      <Checkbox.Group
        options={vehicles}
        value={rules.vehicleTypes}
        onChange={(v) => update({ ...rules, vehicleTypes: v as VehicleType[] })}
      />
      <Typography.Text>المستندات المطلوبة</Typography.Text>
      <Checkbox.Group
        options={documents}
        value={rules.documents.map((d) => d.type)}
        onChange={(v) => selectDocuments(v as AssignmentDocumentType[])}
      />
      {rules.documents.map((d) => (
        <Space key={d.type} wrap>
          <Typography.Text>
            {documents.find((o) => o.value === d.type)?.label}
          </Typography.Text>
          <Select
            aria-label={`صلاحية ${d.type}`}
            value={d.expiry}
            options={expiryOptions}
            onChange={(v) => documentExpiry(d.type, v)}
          />
        </Space>
      ))}
      <Typography.Text>
        <label htmlFor="vehicle-policy-timezone">المنطقة الزمنية للسياسة</label>
      </Typography.Text>
      <Input
        id="vehicle-policy-timezone"
        placeholder="المنطقة الزمنية مثل Asia/Aden"
        value={rules.timeZone}
        onChange={(e) => update({ ...rules, timeZone: e.target.value })}
      />
      {policy.service === "ride"
        ? classes.map((c) => (
            <Space orientation="vertical" key={c.value}>
              <Typography.Text>{`مركبات فئة ${c.label}`}</Typography.Text>
              <Checkbox.Group
                options={vehicles}
                value={rules.rideClasses?.[c.value] ?? []}
                onChange={(v) =>
                  update({
                    ...rules,
                    rideClasses: {
                      ...rules.rideClasses,
                      [c.value]: v as VehicleType[],
                    },
                  })
                }
              />
            </Space>
          ))
        : null}
      <Checkbox
        checked={reviewed}
        onChange={(e) => setReviewed(e.target.checked)}
      >
        راجعت أنواع المركبات والمستندات وشروط صلاحيتها
      </Checkbox>
      {!rules.vehicleTypes.length ? (
        <Typography.Text type="warning">
          لن تسمح السياسة بأي مركبة لهذه الخدمة.
        </Typography.Text>
      ) : null}
      <Button
        type="primary"
        disabled={busy || !reviewed || !rules.timeZone.trim()}
        onClick={() => onPublish({ ...rules, timeZone: rules.timeZone.trim() })}
      >
        نشر إصدار جديد
      </Button>
    </Space>
  );
}
