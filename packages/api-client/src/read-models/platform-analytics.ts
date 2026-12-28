import type {components} from '../generated/api.generated';

export type OperatorPlatformAnalytics=components['schemas']['OperatorPlatformAnalytics'];
export type OperatorTopStore=OperatorPlatformAnalytics['topStores'][number];
export type OperatorPlatformSnapshot=OperatorPlatformAnalytics['platform'];
export type DemandHeatmapTimeSlot=components['schemas']['DemandHeatmapTimeSlot'];
export type DemandHeatmapCell=components['schemas']['DemandHeatmapCell'];
