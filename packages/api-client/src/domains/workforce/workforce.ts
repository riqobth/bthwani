import type { ClientContext } from "../../client-context";
import { ServiceError } from "../../service-error";
import type { Session } from "../identity/contracts";
import type {
  WorkforceDeleteShiftRequest,
  WorkforceDeleteShiftResult,
  WorkforceEmployee,
  WorkforceEmployeePage,
  WorkforceEmploymentStatus,
  WorkforceEndEmployeeRequest,
  WorkforceSaveEmployeeRequest,
  WorkforceSaveShiftRequest,
  WorkforceShift,
} from "./contracts";

export interface WorkforceEmployeeFilters {
  status?: WorkforceEmploymentStatus;
  q?: string;
  after?: number;
}

function fail(status = 502): never {
  throw new ServiceError(status);
}

function assertPage(data: unknown): asserts data is WorkforceEmployeePage {
  if (!data || typeof data !== "object" || !Array.isArray((data as WorkforceEmployeePage).items)) {
    fail(503);
  }
}

function assertEmployee(data: unknown, expectedScope: "company" | "store", expectedStoreId?: number): asserts data is WorkforceEmployee {
  if (!data || typeof data !== "object") fail(503);
  const emp = data as WorkforceEmployee;
  if (emp.scope !== expectedScope) fail(502);
  if (expectedScope === "company" && emp.storeId !== null && emp.storeId !== undefined) fail(502);
  if (expectedScope === "store" && expectedStoreId !== undefined && emp.storeId !== expectedStoreId) fail(502);
}

function assertShift(data: unknown, expectedScope: "company" | "store", expectedStoreId?: number): asserts data is WorkforceShift {
  if (!data || typeof data !== "object") fail(503);
  const shift = data as WorkforceShift;
  if (shift.scope !== expectedScope) fail(502);
  if (expectedScope === "store" && expectedStoreId !== undefined && shift.storeId !== expectedStoreId) fail(502);
}

export function workforceOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;

  return {
    // --- Company (Operator) ---
    listCompanyEmployees: (
      session: Session,
      filters: WorkforceEmployeeFilters = {},
    ): Promise<WorkforceEmployeePage> =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/company/employees", {
          signal,
          cache: "no-store",
          headers: headers(session),
          params: { query: filters },
        });
        if (!r.response.ok) fail(r.response.status);
        assertPage(r.data);
        return r.data;
      }),

    getCompanyEmployee: (
      session: Session,
      id: number,
    ): Promise<WorkforceEmployee> =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/company/employees/{id}", {
          signal,
          cache: "no-store",
          headers: headers(session),
          params: { path: { id } },
        });
        if (!r.response.ok) fail(r.response.status);
        assertEmployee(r.data, "company");
        return r.data;
      }),

    createCompanyEmployee: (
      session: Session,
      body: WorkforceSaveEmployeeRequest,
    ): Promise<WorkforceEmployee> =>
      bounded(async (signal) => {
        const r = await api.POST("/operator/company/employees", {
          signal,
          headers: writeHeaders(session),
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        assertEmployee(r.data, "company");
        return r.data;
      }),

    updateCompanyEmployee: (
      session: Session,
      id: number,
      body: WorkforceSaveEmployeeRequest,
    ): Promise<WorkforceEmployee> =>
      bounded(async (signal) => {
        const r = await api.PUT("/operator/company/employees/{id}", {
          signal,
          headers: writeHeaders(session),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        assertEmployee(r.data, "company");
        return r.data;
      }),

    endCompanyEmployee: (
      session: Session,
      id: number,
      body: WorkforceEndEmployeeRequest,
    ): Promise<WorkforceEmployee> =>
      bounded(async (signal) => {
        const r = await api.POST("/operator/company/employees/{id}/end", {
          signal,
          headers: writeHeaders(session),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        assertEmployee(r.data, "company");
        return r.data;
      }),

    createCompanyEmployeeShift: (
      session: Session,
      id: number,
      body: WorkforceSaveShiftRequest,
    ): Promise<WorkforceShift> =>
      bounded(async (signal) => {
        const r = await api.POST("/operator/company/employees/{id}/shifts", {
          signal,
          headers: writeHeaders(session),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        assertShift(r.data, "company");
        return r.data;
      }),

    updateCompanyEmployeeShift: (
      session: Session,
      id: number,
      shiftId: number,
      body: WorkforceSaveShiftRequest,
    ): Promise<WorkforceShift> =>
      bounded(async (signal) => {
        const r = await api.PUT("/operator/company/employees/{id}/shifts/{shiftId}", {
          signal,
          headers: writeHeaders(session),
          params: { path: { id, shiftId } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        assertShift(r.data, "company");
        return r.data;
      }),

    deleteCompanyEmployeeShift: (
      session: Session,
      id: number,
      shiftId: number,
      body: WorkforceDeleteShiftRequest,
    ): Promise<WorkforceDeleteShiftResult> =>
      bounded(async (signal) => {
        const r = await api.DELETE("/operator/company/employees/{id}/shifts/{shiftId}", {
          signal,
          headers: writeHeaders(session),
          params: { path: { id, shiftId } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data || typeof r.data.deleted !== "boolean") fail(503);
        return r.data;
      }),

    // --- Store (Merchant owner / authorized manager) ---
    listStoreEmployees: (
      session: Session,
      storeId: number,
      filters: WorkforceEmployeeFilters = {},
    ): Promise<WorkforceEmployeePage> =>
      bounded(async (signal) => {
        const r = await api.GET("/merchant/stores/{storeId}/employees", {
          signal,
          cache: "no-store",
          headers: headers(session),
          params: { path: { storeId }, query: filters },
        });
        if (!r.response.ok) fail(r.response.status);
        assertPage(r.data);
        return r.data;
      }),

    getStoreEmployee: (
      session: Session,
      storeId: number,
      id: number,
    ): Promise<WorkforceEmployee> =>
      bounded(async (signal) => {
        const r = await api.GET("/merchant/stores/{storeId}/employees/{id}", {
          signal,
          cache: "no-store",
          headers: headers(session),
          params: { path: { storeId, id } },
        });
        if (!r.response.ok) fail(r.response.status);
        assertEmployee(r.data, "store", storeId);
        return r.data;
      }),

    createStoreEmployee: (
      session: Session,
      storeId: number,
      body: WorkforceSaveEmployeeRequest,
    ): Promise<WorkforceEmployee> =>
      bounded(async (signal) => {
        const r = await api.POST("/merchant/stores/{storeId}/employees", {
          signal,
          headers: writeHeaders(session),
          params: { path: { storeId } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        assertEmployee(r.data, "store", storeId);
        return r.data;
      }),

    updateStoreEmployee: (
      session: Session,
      storeId: number,
      id: number,
      body: WorkforceSaveEmployeeRequest,
    ): Promise<WorkforceEmployee> =>
      bounded(async (signal) => {
        const r = await api.PUT("/merchant/stores/{storeId}/employees/{id}", {
          signal,
          headers: writeHeaders(session),
          params: { path: { storeId, id } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        assertEmployee(r.data, "store", storeId);
        return r.data;
      }),

    endStoreEmployee: (
      session: Session,
      storeId: number,
      id: number,
      body: WorkforceEndEmployeeRequest,
    ): Promise<WorkforceEmployee> =>
      bounded(async (signal) => {
        const r = await api.POST("/merchant/stores/{storeId}/employees/{id}/end", {
          signal,
          headers: writeHeaders(session),
          params: { path: { storeId, id } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        assertEmployee(r.data, "store", storeId);
        return r.data;
      }),

    createStoreEmployeeShift: (
      session: Session,
      storeId: number,
      id: number,
      body: WorkforceSaveShiftRequest,
    ): Promise<WorkforceShift> =>
      bounded(async (signal) => {
        const r = await api.POST("/merchant/stores/{storeId}/employees/{id}/shifts", {
          signal,
          headers: writeHeaders(session),
          params: { path: { storeId, id } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        assertShift(r.data, "store", storeId);
        return r.data;
      }),

    updateStoreEmployeeShift: (
      session: Session,
      storeId: number,
      id: number,
      shiftId: number,
      body: WorkforceSaveShiftRequest,
    ): Promise<WorkforceShift> =>
      bounded(async (signal) => {
        const r = await api.PUT("/merchant/stores/{storeId}/employees/{id}/shifts/{shiftId}", {
          signal,
          headers: writeHeaders(session),
          params: { path: { storeId, id, shiftId } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        assertShift(r.data, "store", storeId);
        return r.data;
      }),

    deleteStoreEmployeeShift: (
      session: Session,
      storeId: number,
      id: number,
      shiftId: number,
      body: WorkforceDeleteShiftRequest,
    ): Promise<WorkforceDeleteShiftResult> =>
      bounded(async (signal) => {
        const r = await api.DELETE("/merchant/stores/{storeId}/employees/{id}/shifts/{shiftId}", {
          signal,
          headers: writeHeaders(session),
          params: { path: { storeId, id, shiftId } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data || typeof r.data.deleted !== "boolean") fail(503);
        return r.data;
      }),
  };
}
