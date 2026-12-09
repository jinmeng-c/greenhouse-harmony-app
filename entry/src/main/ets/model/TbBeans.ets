/** ThingsBoard 返回结构（只取用到的字段） */

export interface TbEntityId {
  id: string;
  entityType?: string;
}

export interface TbDevice {
  id: TbEntityId;
  name: string;
  type?: string;
  label?: string | null;
}

export interface TbPage {
  data: TbDevice[];
  totalPages?: number;
  hasNext?: boolean;
}

export interface TbTsPoint {
  ts: number;
  value: string | number;
}

/** 遥测：{ "temperature": [{ts,value}, ...], ... } */
export type TbTelemetry = Record<string, TbTsPoint[]>;

/** RPC 响应 {"status":"SUCCESS"} 或错误体 */
export interface TbRpcReply {
  status?: string;
  message?: string;
}
