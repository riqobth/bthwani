export type StorePreparationEstimate = {storeId:number;revision:string;minutes:number|null};
export type PreparationEstimateRead =
 | {client:object;storeId:number;attempt:number;kind:'ready';value:StorePreparationEstimate|null}
 | {client:object;storeId:number;attempt:number;kind:'failed'};

export function currentPreparationEstimate(
 read:PreparationEstimateRead|undefined,client:object,storeId:number,attempt:number
):PreparationEstimateRead|undefined {
 return read?.client===client&&read.storeId===storeId&&read.attempt===attempt?read:undefined;
}

export function preparationEstimateLabel(minutes:number):string {
 return `الوقت التقديري لتجهيز الطلب · ${minutes} دقيقة`;
}

export type OrderPreparationEstimate={orderId:number;revision:string;minutes:number|null};
export type OrderPreparationEstimateRead =
 | {client:object;session:object;orderId:number;attempt:number;kind:'ready';value:OrderPreparationEstimate|null}
 | {client:object;session:object;orderId:number;attempt:number;kind:'failed'};

export function currentOrderPreparationEstimate(
 read:OrderPreparationEstimateRead|undefined,client:object,session:object,orderId:number,attempt:number
):OrderPreparationEstimateRead|undefined {
 return read?.client===client&&read.session===session&&read.orderId===orderId&&read.attempt===attempt?read:undefined;
}
