/**
 * 音视频监控数据结构（与网关 /api/media/* 对齐）
 */
export interface MediaChannelRaw {
  id: string;
  name: string;
  type: string;
  enabled: boolean;
  state: string;
  online: boolean;
  pid: number;
  resolution: string;
  fps: number;
  fps_actual?: number;
  has_audio: boolean;
  segments: number;
  snapshot_ready: boolean;
  recording: boolean;
  record_seconds: number;
  uptime: number;
  last_error: string;
}

export interface MediaStatusRaw {
  ok: boolean;
  running: boolean;
  started_by: string;
  started_at: string;
  stop_reason: string;
  idle_stop_seconds: number;
  channels: MediaChannelRaw[];
}

/** 启停 / 录像 / 截图 / 取播放地址这类操作的结果 */
export class MediaActionResult {
  ok: boolean = false;
  message: string = '';
  needFace: boolean = false;
  needLogin: boolean = false;
  httpCode: number = 0;
  file: string = '';
  /** play-url 返回的播放地址 */
  url: string = '';
}

/** /api/media/play-url 的原始结构 */
export interface MediaPlayUrlRaw {
  ok: boolean;
  url?: string;
  ch?: string;
  error?: string;
}

/** 网关返回的原始结构（message/error 二选一） */
export interface MediaActionRaw {
  ok: boolean;
  message?: string;
  error?: string;
  file?: string;
  reason?: string;
  need_face?: boolean;
}
