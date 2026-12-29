import type {ConversationVisual} from './visual-file';

export async function visualSource(visual:ConversationVisual):Promise<{uri:string;cleanup:()=>void}>{
 return {uri:`data:${visual.mediaType};base64,${visual.base64}`,cleanup:()=>{}};
}
