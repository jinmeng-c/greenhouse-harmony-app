import http from '@ohos.net.http';
import { BusinessError } from '@ohos.base';

/** 一次 TB 调用的结果 */
export class TbResult {
  code: number = 0;
  body: string = '';
  error: string = '';
}

/** /api/auth/login 的响应 */
interface LoginReply {
  token?: string;
  refreshToken?: string;
}

/**
 * ThingsBoard REST 客户端
 *
 * 认证方式：X-Authorization: Bearer <JWT>
 * JWT 从浏览器 DevTools 的 localStorage.jwt_token 复制，约 2 小时过期。
 */
export class TbApi {
  private static base: string = '';
  private static token: string = '';

  static setup(url: string, token: string): void {
    let u: string = url.trim();
    if (u.length > 0 && u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    TbApi.base = u;
    TbApi.token = token.trim();
  }

  static baseUrl(): string {
    return TbApi.base;
  }

  static hasAuth(): boolean {
    return TbApi.token.length > 0;
  }

  /** 当前 JWT（仅用于本地持久化，禁止打印） */
  static currentToken(): string {
    return TbApi.token;
  }

  /** 清除本地凭证（退出登录 / token 过期时用） */
  static clearAuth(): void {
    TbApi.token = '';
  }

  static async get(path: string): Promise<TbResult> {
    return await TbApi.send(path, http.RequestMethod.GET, '');
  }

  static async post(path: string, body: string): Promise<TbResult> {
    return await TbApi.send(path, http.RequestMethod.POST, body);
  }

  /** 双向 RPC：要等网关执行回执，读超时放宽到 15 秒 */
  static async postRpc(path: string, body: string): Promise<TbResult> {
    return await TbApi.send(path, http.RequestMethod.POST, body, 15000);
  }

  /**
   * 账号密码登录：POST /api/auth/login
   * 成功后把 JWT 存进 TbApi，后续请求自动带 X-Authorization
   */
  static async login(url: string, user: string, pwd: string): Promise<TbResult> {
    TbApi.setup(url, '');
    const body: string = '{"username":"' + TbApi.jstr(user) + '","password":"'
      + TbApi.jstr(pwd) + '"}';
    const r: TbResult = await TbApi.send('/api/auth/login', http.RequestMethod.POST, body);
    if (r.code !== 200) {
      if (r.code === 401) {
        r.error = '账号或密码错误';
      }
      return r;
    }
    let token: string = '';
    try {
      const obj: LoginReply = JSON.parse(r.body) as LoginReply;
      token = obj.token ?? '';
    } catch (e) {
      token = '';
    }
    if (token.length === 0) {
      r.code = -1;
      r.error = '登录成功但没有返回 token';
      return r;
    }
    TbApi.token = token;
    return r;
  }

  /** JSON 字符串转义（避免手写正则） */
  private static jstr(s: string): string {
    return s.split('\\').join('\\\\').split('"').join('\\"');
  }


  private static async send(path: string, method: http.RequestMethod, body: string,
    readTimeout: number = 8000): Promise<TbResult> {
    const out: TbResult = new TbResult();
    if (TbApi.base.length === 0) {
      out.code = -1;
      out.error = '未填写平台地址';
      return out;
    }
    if (TbApi.token.length === 0 && !path.startsWith('/api/auth/login')) {
      out.code = -1;
      out.error = '未填写 Token';
      return out;
    }
    const req = http.createHttp();
    try {
      const header: Record<string, string> = {};
      header['Accept'] = 'application/json';
      header['Content-Type'] = 'application/json';
      header['X-Authorization'] = 'Bearer ' + TbApi.token;
      const options: http.HttpRequestOptions = {
        method: method,
        header: header,
        extraData: body,
        connectTimeout: 5000,
        readTimeout: readTimeout,
        expectDataType: http.HttpDataType.STRING
      };
      const resp: http.HttpResponse = await req.request(TbApi.base + path, options);
      out.code = resp.responseCode;
      if (typeof resp.result === 'string') {
        out.body = resp.result as string;
      }
      if (out.code === 401) {
        out.error = '登录已过期，请重新登录';
      } else if (out.code === 403) {
        out.error = '当前账号无此操作权限（403）';
      } else if (out.code === 404) {
        out.error = '接口不存在（404）';
      } else if (out.code === 409) {
        out.error = '网关未连接或设备不在线，指令未送达（409）';
      } else if (out.code >= 500) {
        out.error = '平台服务异常（' + out.code + '）';
      }
    } catch (err) {
      const be = err as BusinessError;
      out.code = -1;
      if (be.code === 2300028) {
        out.error = readTimeout > 8000
          ? '指令下发超时，网关未回执（' + Math.round(readTimeout / 1000) + ' 秒）'
          : '请求超时，请检查网络或平台地址';
      } else if (be.code === 2300007 || be.code === 2300006 || be.code === 2300003) {
        out.error = '网络不通，无法连接平台';
      } else {
        out.error = '网络异常：' + be.message;
      }
    } finally {
      req.destroy();
    }
    return out;
  }
}
