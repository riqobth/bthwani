import type {CreateServiceRequestInput,ServicePolicy,ServicePolicyPage,ServiceRequest} from '@bthwani/api-client';
export type EnterprisePolicy=ServicePolicy;
export type EnterprisePolicyPage=ServicePolicyPage;
export type EnterpriseRequest=ServiceRequest;
export type EnterpriseDraft=Omit<CreateServiceRequestInput,'requestId'>;
