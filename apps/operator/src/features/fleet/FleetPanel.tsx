import { useCallback, useEffect, useState } from "react";
import { Button, Card, Space } from "antd";
import {
  ServiceError,
  type RegisteredVehicle,
  type Session,
  type productClient,
} from "@bthwani/api-client";
import { useOperatorScopedAccess as useFleetScopedAccess } from "../session/useOperatorScopedAccess";
import { VehicleAssignmentPanel } from "./VehicleAssignmentPanel";
import { VehicleFuelPanel } from "./VehicleFuelPanel";
import { VehicleInspectionsPanel } from "./VehicleInspectionsPanel";
import { VehicleRegistryPanel } from "./VehicleRegistryPanel";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

export function FleetPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const { handle: handleScopedError } = useFleetScopedAccess(client, session, onUnauthorized, onForbidden);
  const [vehicles, setVehicles] = useState<RegisteredVehicle[]>([]);
  const [showFuel, setShowFuel] = useState(false);
  const [showInspections, setShowInspections] = useState(false);

  const loadVehicles = useCallback(async () => {
    try {
      const page = await client.operatorVehicleRegistry(session);
      setVehicles(page.items);
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setVehicles([]);
        handleScopedError(err);
      }
    }
  }, [client, session, handleScopedError]);

  useEffect(() => {
    if (showFuel) void loadVehicles();
  }, [showFuel, loadVehicles]);

  return (
    <Space orientation="vertical" size="large" style={{ width: "100%" }}>
      <VehicleRegistryPanel
        client={client}
        session={session}
        onUnauthorized={onUnauthorized}
        onForbidden={onForbidden}
      />
      <VehicleAssignmentPanel
        client={client}
        session={session}
        onUnauthorized={onUnauthorized}
        onForbidden={onForbidden}
      />
      <Card
        title="تقارير وقود المركبات"
        extra={
          <Button onClick={() => setShowFuel((value) => !value)}>
            {showFuel ? "إخفاء الوقود" : "عرض الوقود"}
          </Button>
        }
      >
        {showFuel ? (
          <VehicleFuelPanel
            client={client}
            session={session}
            vehicles={vehicles}
            onUnauthorized={onUnauthorized}
            onForbidden={onForbidden}
          />
        ) : null}
      </Card>
      <Card
        title="تقارير فحص المركبات"
        extra={
          <Button onClick={() => setShowInspections((value) => !value)}>
            {showInspections ? "إخفاء التقارير" : "عرض التقارير"}
          </Button>
        }
      >
        {showInspections ? (
          <VehicleInspectionsPanel
            client={client}
            session={session}
            onUnauthorized={onUnauthorized}
            onForbidden={onForbidden}
          />
        ) : null}
      </Card>
    </Space>
  );
}
