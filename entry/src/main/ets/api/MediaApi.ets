import { HttpRequest } from '../common/utils/HttpRequest';
import { MediaActionRaw, MediaActionResult, MediaPlayUrlRaw, MediaStatusRaw } from '../model/MediaBeans';

/**
 * 音视频监控接口
 *
 * 播放地址必须找网关要：/api/media/play-url 会签发一把带签名的播放钥匙（query 里的 k）。
 * AVPlayer 拉 m3u8 / 分片时只会带地址自身，带不上 Cookie 和 X-App-Token，
 * 而内存里的 App 令牌一重启网关就没了（以前就是这么黑屏 5400102 的）。
 */
export class MediaApi {
  private static req(): HttpRequest {
    return HttpRequest.get();
  }

  static async status(): Promise<MediaStatusRaw | undefined> {
    const r = await MediaApi.req().get('/api/media/channels');
    if (r.code !== 200) {
      return undefined;
    }
    try {
      return JSON.parse(r.body) as MediaStatusRaw;
    } catch (e) {
      return undefined;
    }
  }

  static async start(): Promise<MediaActionResult> {
    return await MediaApi.act('/api/media/start', '{}');
  }

  static async stop(): Promise<MediaActionResult> {
    return await MediaApi.act('/api/media/stop', '{}');
  }

  static async recordStart(ch: string): Promise<MediaActionResult> {
    return await MediaApi.act('/api/media/record/start', `{"ch":"${ch}"}`);
  }

  static async recordStop(ch: string): Promise<MediaActionResult> {
    return await MediaApi.act('/api/media/record/stop', `{"ch":"${ch}"}`);
  }

  static async saveSnapshot(ch: string): Promise<MediaActionResult> {
    return await MediaApi.act('/api/media/snapshot/save', `{"ch":"${ch}"}`);
  }

  private static async act(path: string, body: string): Promise<MediaActionResult> {
    const out = new MediaActionResult();
    // 录像要等合成，超时给足
    const r = await MediaApi.req().postJson(path, body, 30000);
    out.httpCode = r.code;
    if (r.code === 403) {
      out.needFace = true;
      out.message = '需要人脸验证';
      return out;
    }
    if (r.code < 0) {
      out.message = '网络异常：' + r.body;
      return out;
    }
    try {
      const o = JSON.parse(r.body) as MediaActionRaw;
      out.ok = o.ok === true;
      const msg: string = o.message !== undefined ? o.message : '';
      const err: string = o.error !== undefined ? o.error : '';
      out.message = msg.length > 0 ? msg : err;
      out.file = o.file !== undefined ? o.file : '';
    } catch (e) {
      out.message = '返回解析失败';
    }
    return out;
  }

  /** 取播放地址：网关签发的带签名钥匙的 m3u8 绝对地址 */
  static async playUrl(ch: string): Promise<MediaActionResult> {
    const out = new MediaActionResult();
    const r = await MediaApi.req().get(`/api/media/play-url?ch=${ch}`, 8000);
    out.httpCode = r.code;
    if (r.code === 401) {
      out.needLogin = true;
      out.message = '登录已失效，请重新登录';
      return out;
    }
    if (r.code === 403) {
      out.needFace = true;
      out.message = '需要人脸验证';
      return out;
    }
    if (r.code < 0) {
      out.message = '网络不通：' + MediaApi.req().base();
      return out;
    }
    try {
      const o = JSON.parse(r.body) as MediaPlayUrlRaw;
      const u: string = o.url !== undefined ? o.url : '';
      out.ok = o.ok === true && u.length > 0;
      out.url = out.ok ? u : '';
      out.message = out.ok ? '播放地址已获取' : (o.error !== undefined ? o.error : `HTTP ${r.code}`);
    } catch (e) {
      out.message = '播放地址解析失败';
    }
    return out;
  }

  /**
   * 播放前自检：用普通 HTTP 通道先取一次 m3u8。
   *
   * AVPlayer 出错只给一个 5400102/5400103，看不出是 401/403/409/网络不通；
   * 先探一次就能把真实原因显示到界面上。
   */
  static async probePlaylist(url: string): Promise<MediaActionResult> {
    const out = new MediaActionResult();
    const path: string = MediaApi.pathOf(url);
    const r = await MediaApi.req().get(path, 8000);
    out.httpCode = r.code;
    if (r.code === 200) {
      out.ok = true;
      out.message = '播放列表可用';
      return out;
    }
    if (r.code === 401 || r.code === 403) {
      // 直接把网关的原因透出来：401=登录态没了、403 need_face=要验证、
      // 403 bad_key=播放钥匙过期，三种处理方式完全不同，不能统一提示
      out.needLogin = r.code === 401;
      out.needFace = false;
      out.message = r.code === 401 ? '登录已失效，请重新登录' : '网关拒绝(403)';
      try {
        const o = JSON.parse(r.body) as MediaActionRaw;
        out.needFace = o.need_face === true;
        if (o.error !== undefined && o.error.length > 0) {
          out.message = o.error;
        }
      } catch (e) {
      }
      return out;
    }
    if (r.code === 409) {
      out.message = '网关返回 409：监控没开或分片还没就绪';
      return out;
    }
    if (r.code === 404) {
      out.message = '网关返回 404：通道不存在';
      return out;
    }
    if (r.code < 0) {
      out.message = '网络不通：' + r.body + '（地址 ' + MediaApi.req().base() + '）';
      return out;
    }
    const body: string = r.body.length > 90 ? r.body.substring(0, 90) : r.body;
    out.message = `HTTP ${r.code}：${body}`;
    return out;
  }

  /** 绝对地址 → 相对路径（HttpRequest 自己会拼 base） */
  private static pathOf(url: string): string {
    const base: string = MediaApi.req().base();
    if (base.length > 0 && url.indexOf(base) === 0) {
      return url.substring(base.length);
    }
    return url;
  }
}
