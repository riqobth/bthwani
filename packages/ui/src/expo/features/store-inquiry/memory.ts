import type {InquiryCommand} from '@bthwani/api-client';

export const inquiryDrafts=new Map<string,string>();
export const inquiryCommands=new Map<string,InquiryCommand>();
export function clearInquiryDrafts(){inquiryDrafts.clear();inquiryCommands.clear()}
