import {clearInquiryDrafts} from '../store-inquiry/memory';
import type {OrderAudio,OrderDocument,ConversationVisual} from '@bthwani/api-client';

export type ConversationCommand={requestId:string;body:string;audio?:OrderAudio;document?:OrderDocument;visual?:ConversationVisual};
// The server-verified identity scope survives screen remounts. Entries remain
// in memory and are cleared on logout or when access to a conversation ends.
export const conversationCommands=new Map<string,ConversationCommand>();
export const conversationDrafts=new Map<string,string>();
let activeMediaCount=0;
export function beginConversationMedia(){activeMediaCount++}
export function endConversationMedia(){activeMediaCount=Math.max(0,activeMediaCount-1)}
export function hasActiveConversationMedia(){return activeMediaCount>0}
export function clearOrderConversationDrafts(){activeMediaCount=0;conversationCommands.clear();conversationDrafts.clear();clearInquiryDrafts()}
