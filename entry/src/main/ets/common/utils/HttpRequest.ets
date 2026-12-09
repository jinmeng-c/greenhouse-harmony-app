import http from '@ohos.net.http';
import { BusinessError } from '@ohos.base';

/** 一次 HTTP 调用的原始结果 */
export class HttpResult {
  code: number = 0;
  body: string = '';
  cookie: string = '';
}

/** 二进制响应（图片等） */
export class HttpBytesResult {
  code: number = 0;
  data: ArrayBuffer | undefined = undefined;
  error: string = '';
}

/**
 * 网关 HTTP 客户端（单例）
 *
 * - 只保存一个 baseUrl，登录页 / 设置页改一次，全局生效
 * - 登录成功后把 Set-Cookie 记下来，后续请求自动带上 Cookie
 * - 返回原始字符串，具体类型由 api 层 JSON.parse
 */
export class HttpRequest {
  private static readonly instance: HttpRequest = new HttpRequest();
  private baseUrl: string = '';
  private cookie: string = '';
  private token: string = '';

  static get(): HttpRequest {
    return HttpRequest.instance;
  }

  setBaseUrl(url: string): void {
    let u: string = url.trim();
    if (u.length > 0 && u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    this.baseUrl = u;
  }

  base(): string {
    return this.baseUrl;
  }

  clearCookie(): void {
    this.cookie = '';
    this.token = '';
  }

  setToken(tok: string): void {
    this.token = tok;
  }

  /** 拼绝对地址（不带 token），页面里手动追加参数时用 */
  url(path: string): string {
    return this.baseUrl + path;
  }

  async get(path: string, readTimeout: number = 8000): Promise<HttpResult> {
    return await this.send(path, http.RequestMethod.GET, '', readTimeout);
  }

  /** GET 二进制（带 X-App-Token），用于加载服务器图片 */
  async getBytes(path: string, readTimeout: number = 15000): Promise<HttpBytesResult> {
    const out = new HttpBytesResult();
    if (this.baseUrl.length === 0) {
      out.code = -1;
      out.error = '未设置网关地址';
      return out;
    }
    const req = http.createHttp();
    try {
      const header: Record<string, string> = {};
      if (this.cookie.length > 0) {
        header['Cookie'] = this.cookie;
      }
      if (this.token.length > 0) {
        header['X-App-Token'] = this.token;
      }
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: header,
        connectTimeout: 5000,
        readTimeout: readTimeout,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      };
      const resp: http.HttpResponse = await req.request(this.baseUrl + path, options);
      out.code = resp.responseCode;
      // 不能只靠 instanceof（部分运行时会拿不到 ArrayBuffer 原型），非字符串即按字节处理
      if (resp.result !== undefined && typeof resp.result !== 'string') {
        out.data = resp.result as ArrayBuffer;
      }
      const cookie: string = this.pickCookie(resp);
      if (cookie.length > 0) {
        this.cookie = cookie;
      }
    } catch (err) {
      const be = err as BusinessError;
      out.code = -1;
      out.error = '网络异常：' + be.message;
    } finally {
      req.destroy();
    }
    return out;
  }

  async postJson(path: string, body: string, readTimeout: number = 8000): Promise<HttpResult> {
    return await this.send(path, http.RequestMethod.POST, body, readTimeout);
  }

  private async send(path: string, method: http.RequestMethod, body: string,
    readTimeout: number): Promise<HttpResult> {
    const out: HttpResult = new HttpResult();
    if (this.baseUrl.length === 0) {
      out.code = -1;
      out.body = '未设置网关地址';
      return out;
    }
    const req = http.createHttp();
    try {
      const header: Record<string, string> = {};
      header['Content-Type'] = 'application/json';
      if (this.cookie.length > 0) {
        header['Cookie'] = this.cookie;
      }
      if (this.token.length > 0) {
        header['X-App-Token'] = this.token;
      }
      const options: http.HttpRequestOptions = {
        method: method,
        header: header,
        extraData: body,
        connectTimeout: 5000,
        readTimeout: readTimeout,
        expectDataType: http.HttpDataType.STRING
      };
      const resp: http.HttpResponse = await req.request(this.baseUrl + path, options);
      out.code = resp.responseCode;
      if (typeof resp.result === 'string') {
        out.body = resp.result as string;
      }
      out.cookie = this.pickCookie(resp);
      if (out.cookie.length > 0) {
        this.cookie = out.cookie;
      }
    } catch (err) {
      const be = err as BusinessError;
      out.code = -1;
      out.body = '网络异常：' + be.message;
    } finally {
      req.destroy();
    }
    return out;
  }

  /** 取响应里的 Set-Cookie：优先 resp.cookies，取不到再从响应头兜底 */
  private pickCookie(resp: http.HttpResponse): string {
    let raw: string = '';
    if (typeof resp.cookies === 'string') {
      raw = resp.cookies as string;
    }
    if (raw.length === 0) {
      const h: Record<string, string> = resp.header as Record<string, string>;
      const sc: string = h['set-cookie'] ?? h['Set-Cookie'] ?? '';
      raw = sc;
    }
    return HttpRequest.normalizeCookie(raw);
  }

  /** 只保留 name=value，去掉 Path/HttpOnly/Expires 等属性 */
  private static normalizeCookie(raw: string): string {
    if (raw.length === 0) {
      return '';
    }
    const parts: string[] = [];
    raw.split('\n').forEach((line: string) => {
      const first: string = line.split(';')[0].trim();
      const eq: number = first.indexOf('=');
      if (eq > 0) {
        const name: string = first.substring(0, eq).trim().toLowerCase();
        const isAttr: boolean = name === 'path' || name === 'domain' || name === 'expires'
          || name === 'max-age' || name === 'httponly' || name === 'secure' || name === 'samesite';
        if (!isAttr) {
          parts.push(first);
        }
      }
    });
    return parts.join('; ');
  }
}
