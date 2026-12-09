import { HttpBytesResult, HttpRequest, HttpResult } from '../common/utils/HttpRequest';
import {
  AllBody,
  ControlBody,
  FaceStatusResult,
  FaceVerifyResult,
  LoginBody,
  LoginResult,
  StatusData,
  TcpAllBody,
  TcpCoilBody
} from '../model/Beans';

/** /api/face/verify 的结构化结果（页面直接用它做错误分流） */
export class FaceOutcome {
  ok: boolean = false;
  known: boolean = false;
  /** 画面里是否检测到人脸（用于区分"没拍到人"和"拍到但不像"） */
  face: boolean = false;
  name: string = '';
  distance: number = -1;
  role: string = 'pending';
  error: string = '';
  httpCode: number = 0;
  needLogin: boolean = false;
}

/** /api/face/status 的结构化结果：以服务端 role 为唯一权限来源 */
export class AdminStatus {
  ok: boolean = false;
  role: string = '';
  faceName: string = '';
  /** 人脸库人数，-1 表示未知 */
  people: number = -1;
}

/** /api/face/enroll 的结构化结果 */
export class EnrollOutcome {
  ok: boolean = false;
  saved: number = 0;
  skipped: number = 0;
  people: number = 0;
  error: string = '';
  httpCode: number = 0;
  needAdmin: boolean = false;
  needLogin: boolean = false;
}

/** 服务器样例图 */
export class PlantSample {
  name: string = '';
  stageHint: string = '';
  size: number = 0;
}

/** /api/plant/samples 结果 */
export class PlantSamplesOutcome {
  ok: boolean = false;
  items: PlantSample[] = [];
  error: string = '';
  httpCode: number = 0;
  needLogin: boolean = false;
}

/** 样例图缩略图二进制结果 */
export class SampleImageOutcome {
  ok: boolean = false;
  data: ArrayBuffer | undefined = undefined;
  error: string = '';
  httpCode: number = 0;
}

interface PlantSampleItem {
  name?: string;
  stage_hint?: string;
  size?: number;
}

interface PlantSamplesResponse {
  ok: boolean;
  items?: PlantSampleItem[];
  error?: string;
}

/** 补光灯五通道建议值 */
export class PlantSuggestion {
  red1: number = 0;
  red2: number = 0;
  blue1: number = 0;
  blue2: number = 0;
  white: number = 0;
}

/** /api/plant/predict 结果 */
export class PlantPredictOutcome {
  ok: boolean = false;
  stage: string = '';
  stageCn: string = '';
  confidence: number = 0;
  hasSuggestion: boolean = false;
  suggestion: PlantSuggestion = new PlantSuggestion();
  error: string = '';
  httpCode: number = 0;
  needLogin: boolean = false;
}

/** /api/plant/apply 结果 */
export class PlantApplyOutcome {
  ok: boolean = false;
  hasApplied: boolean = false;
  applied: PlantSuggestion = new PlantSuggestion();
  message: string = '';
  error: string = '';
  httpCode: number = 0;
  needAdmin: boolean = false;
  needLogin: boolean = false;
}

interface PlantPredictResponse {
  ok: boolean;
  stage?: string;
  stage_cn?: string;
  confidence?: number;
  suggestion?: PlantSuggestion;
  error?: string;
}

interface PlantApplyResponse {
  ok: boolean;
  applied?: PlantSuggestion;
  message?: string;
  error?: string;
}

class PlantImageBody {
  image: string;

  constructor(image: string) {
    this.image = image;
  }
}

class PlantStageBody {
  stage: string;

  constructor(stage: string) {
    this.stage = stage;
  }
}

class PlantNameBody {
  name: string;

  constructor(name: string) {
    this.name = name;
  }
}

interface GalleryInfo {
  people: number;
  faces: number;
}

interface EnrollInfo {
  saved: number;
  skipped: number;
  name: string;
  gallery?: GalleryInfo;
}

interface EnrollResponse {
  ok: boolean;
  result?: EnrollInfo;
  error?: string;
}

/** 人脸验证请求体：admin 用于升级管理员 */
class FacePurposeBody {
  purpose: string;

  constructor(purpose: string) {
    this.purpose = purpose;
  }
}

/** 人脸录入请求体 */
class EnrollBody {
  name: string;
  images: string[];

  constructor(name: string, images: string[]) {
    this.name = name;
    this.images = images;
  }
}

/**
 * 物联网智能网关 API 封装
 *
 * 对应 Flask 端：
 *   POST /api/login           JSON 登录（成功下发 session cookie）
 *   POST /api/face/verify     人脸验证（通过后会话升级 admin）
 *   GET  /api/face/status     当前角色
 *   GET  /api/status          传感器 + DO + tcp_do + door
 *   POST /api/control         串口控制器单路 {ch,on}
 *   POST /api/all             串口控制器全开/全关 {on}
 *   POST /api/tcp/coil        TCP 线圈单路 {device,ch,on}
 *   POST /api/tcp/coil/all    TCP 线圈整台 {device,on}
 */
export class IotGatewayAPI {
  /** 最近一次 /api/status 失败原因（给页面显示用） */
  static lastStatusError: string = '';
  /** 最近一次写操作是否因"需要人脸验证"（403 need_face）被拒：页面据此立即降为只读 */
  static lastNeedFace: boolean = false;

  /** 返回空串 = 成功，否则是错误提示 */
  static async login(url: string, user: string, pwd: string): Promise<string> {
    const h = HttpRequest.get();
    h.clearCookie();
    h.setBaseUrl(url);
    const r: HttpResult = await h.postJson('/api/login', JSON.stringify(new LoginBody(user, pwd)));
    if (r.code === 200) {
      try {
        const obj = JSON.parse(r.body) as LoginResult;
        if (obj.token) {
          h.setToken(obj.token);
        }
      } catch (e) {
        // 拿不到 token 也不影响，后端仍会下发 Cookie
      }
      return '';
    }
    if (r.code === 401) {
      return '账号或密码错误';
    }
    return r.code === -1 ? r.body : ('登录失败（HTTP ' + r.code + '）');
  }

  /** 人脸验证：后端用电脑摄像头识别，最多等 30 秒；purpose=admin 升级管理员 */
  static async faceVerify(purpose: string = 'admin'): Promise<FaceOutcome> {
    const out = new FaceOutcome();
    const r: HttpResult = await HttpRequest.get()
      .postJson('/api/face/verify', JSON.stringify(new FacePurposeBody(purpose)), 40000);
    out.httpCode = r.code;
    if (r.code === 200) {
      try {
        const obj = JSON.parse(r.body) as FaceVerifyResult;
        out.ok = obj.ok === true;
        out.known = obj.known === true;
        out.face = obj.face === true;
        out.name = obj.name ?? '';
        out.distance = obj.distance ?? -1;
        out.role = obj.role ?? '';
        out.error = obj.error ?? '';
      } catch (e) {
        out.error = '人脸验证结果解析失败';
      }
      return out;
    }
    if (r.code === 401) {
      out.needLogin = true;
      out.error = '登录已过期，请重新登录网关';
    } else if (r.code === 503) {
      // 503 是摄像头侧故障（打不开/被占用），优先展示网关给的具体原因
      const why: string = IotGatewayAPI.errorOf(r.body);
      out.error = why.length > 0 ? ('网关摄像头不可用：' + why) : '网关摄像头不可用，请检查摄像头连接后重试';
    } else if (r.code === -1) {
      out.error = '验证超时或网络异常，请重试';
    } else {
      out.error = '人脸验证失败（HTTP ' + r.code + '）';
    }
    return out;
  }

  /** 从响应体里取 error 字段，取不到返回空串 */
  private static errorOf(body: string): string {
    try {
      const obj = JSON.parse(body) as FaceVerifyResult;
      return obj.error ?? '';
    } catch (e) {
      return '';
    }
  }

  /** 人脸录入（仅 admin）：images 为 data:image/...;base64,... */
  static async enroll(name: string, images: string[]): Promise<EnrollOutcome> {
    const out = new EnrollOutcome();
    const r: HttpResult = await HttpRequest.get()
      .postJson('/api/face/enroll', JSON.stringify(new EnrollBody(name, images)), 30000);
    out.httpCode = r.code;
    if (r.code === 200) {
      try {
        const obj = JSON.parse(r.body) as EnrollResponse;
        out.ok = obj.ok === true;
        if (obj.result !== undefined) {
          out.saved = obj.result.saved ?? 0;
          out.skipped = obj.result.skipped ?? 0;
          if (obj.result.gallery !== undefined) {
            out.people = obj.result.gallery.people ?? 0;
          }
        }
        out.error = obj.error ?? '';
      } catch (e) {
        out.error = '录入结果解析失败';
      }
      return out;
    }
    if (r.code === 403) {
      out.needAdmin = true;
      out.error = '需要管理员权限，请先完成人脸验证';
    } else if (r.code === 401) {
      out.needLogin = true;
      out.error = '登录已过期，请重新登录网关';
    } else if (r.code === -1) {
      out.error = '上传超时或网络异常，请重试';
    } else {
      try {
        const obj = JSON.parse(r.body) as EnrollResponse;
        out.error = obj.error ?? ('录入失败（HTTP ' + r.code + '）');
      } catch (e) {
        out.error = '录入失败（HTTP ' + r.code + '）';
      }
    }
    return out;
  }

  /** 植物生长阶段识别：上传 data URL，返回阶段/置信度/五通道建议 */
  static async plantPredict(image: string): Promise<PlantPredictOutcome> {
    const r: HttpResult = await HttpRequest.get()
      .postJson('/api/plant/predict', JSON.stringify(new PlantImageBody(image)), 15000);
    return IotGatewayAPI.parsePlantPredict(r);
  }

  /** 用服务器样例图路径识别，不上传图片 */
  static async plantPredictPath(name: string): Promise<PlantPredictOutcome> {
    const r: HttpResult = await HttpRequest.get()
      .postJson('/api/plant/predict_path', JSON.stringify(new PlantNameBody(name)), 15000);
    return IotGatewayAPI.parsePlantPredict(r);
  }

  /** 服务器样例图列表 */
  static async plantSamples(): Promise<PlantSamplesOutcome> {
    const out = new PlantSamplesOutcome();
    const r: HttpResult = await HttpRequest.get().get('/api/plant/samples', 15000);
    out.httpCode = r.code;
    if (r.code === 200) {
      try {
        const obj = JSON.parse(r.body) as PlantSamplesResponse;
        out.ok = obj.ok === true;
        if (obj.items !== undefined) {
          obj.items.forEach((it: PlantSampleItem) => {
            const s = new PlantSample();
            s.name = it.name ?? '';
            s.stageHint = it.stage_hint ?? '';
            s.size = it.size ?? 0;
            if (s.name.length > 0) {
              out.items.push(s);
            }
          });
        }
        if (!out.ok) {
          out.error = obj.error ?? '样例图接口返回失败';
        }
      } catch (e) {
        out.error = '样例图结果解析失败';
      }
      return out;
    }
    if (r.code === 401) {
      out.needLogin = true;
      out.error = '登录已过期，请重新登录网关';
    } else if (r.code === 503) {
      out.error = '样例图服务不可用，请稍后重试';
    } else if (r.code === -1) {
      out.error = '样例图加载超时，请检查网络后重试';
    } else {
      out.error = '样例图加载失败（HTTP ' + r.code + '）';
    }
    return out;
  }

  /** 下载样例图二进制（带 X-App-Token，供页面落盘后用 Image 显示） */
  static async plantSampleImage(name: string): Promise<SampleImageOutcome> {
    const out = new SampleImageOutcome();
    const path: string = '/api/plant/sample/' + encodeURIComponent(name);
    const r: HttpBytesResult = await HttpRequest.get().getBytes(path, 15000);
    out.httpCode = r.code;
    if (r.code === 200 && r.data !== undefined && r.data.byteLength > 0) {
      out.ok = true;
      out.data = r.data;
      return out;
    }
    if (r.code === 401) {
      out.error = '登录已过期，请重新登录网关';
    } else if (r.code === 404) {
      out.error = '样例图不存在';
    } else if (r.code === -1) {
      out.error = '缩略图下载超时';
    } else {
      out.error = '缩略图加载失败（HTTP ' + r.code + '）';
    }
    return out;
  }

  /** predict 与 predict_path 共用同一套解析和错误分流 */
  private static parsePlantPredict(r: HttpResult): PlantPredictOutcome {
    const out = new PlantPredictOutcome();
    out.httpCode = r.code;
    if (r.code === 200) {
      try {
        const obj = JSON.parse(r.body) as PlantPredictResponse;
        out.ok = obj.ok === true;
        out.stage = obj.stage ?? '';
        out.stageCn = obj.stage_cn ?? '';
        out.confidence = obj.confidence ?? 0;
        out.error = obj.error ?? '';
        if (obj.suggestion !== undefined) {
          out.hasSuggestion = true;
          out.suggestion.red1 = obj.suggestion.red1 ?? 0;
          out.suggestion.red2 = obj.suggestion.red2 ?? 0;
          out.suggestion.blue1 = obj.suggestion.blue1 ?? 0;
          out.suggestion.blue2 = obj.suggestion.blue2 ?? 0;
          out.suggestion.white = obj.suggestion.white ?? 0;
        }
      } catch (e) {
        out.error = '识别结果解析失败，请重拍';
      }
      return out;
    }
    if (r.code === 401) {
      out.needLogin = true;
      out.error = '登录已过期，请重新登录网关';
    } else if (r.code === 403) {
      out.error = '当前身份无权调用识别接口';
    } else if (r.code === 503) {
      out.error = '网关识别服务不可用，请稍后重试';
    } else if (r.code === -1) {
      out.error = '识别超时，请检查网络后重试';
    } else {
      out.error = '识别失败（HTTP ' + r.code + '）';
    }
    return out;
  }

  /** 按识别阶段下发补光灯建议值（需 admin） */
  static async plantApply(stage: string): Promise<PlantApplyOutcome> {
    const out = new PlantApplyOutcome();
    const r: HttpResult = await HttpRequest.get()
      .postJson('/api/plant/apply', JSON.stringify(new PlantStageBody(stage)), 15000);
    out.httpCode = r.code;
    if (r.code === 200) {
      try {
        const obj = JSON.parse(r.body) as PlantApplyResponse;
        out.ok = obj.ok === true;
        out.message = obj.message ?? '';
        out.error = obj.error ?? '';
        if (obj.applied !== undefined) {
          out.hasApplied = true;
          out.applied.red1 = obj.applied.red1 ?? 0;
          out.applied.red2 = obj.applied.red2 ?? 0;
          out.applied.blue1 = obj.applied.blue1 ?? 0;
          out.applied.blue2 = obj.applied.blue2 ?? 0;
          out.applied.white = obj.applied.white ?? 0;
        }
      } catch (e) {
        out.error = '下发结果解析失败';
      }
      return out;
    }
    if (r.code === 403) {
      out.needAdmin = true;
      out.error = '需要管理员权限，请先完成人脸验证';
    } else if (r.code === 401) {
      out.needLogin = true;
      out.error = '登录已过期，请重新登录网关';
    } else if (r.code === 503) {
      out.error = '网关灯带服务不可用，请稍后重试';
    } else if (r.code === -1) {
      out.error = '下发超时，请检查网络后重试';
    } else {
      try {
        const obj = JSON.parse(r.body) as PlantApplyResponse;
        out.error = obj.error ?? ('下发失败（HTTP ' + r.code + '）');
      } catch (e) {
        out.error = '下发失败（HTTP ' + r.code + '）';
      }
    }
    return out;
  }

  /** 当前角色（服务端权威来源）：admin / pending / guest */
  static async adminStatus(): Promise<AdminStatus> {
    const out = new AdminStatus();
    const r: HttpResult = await HttpRequest.get().get('/api/face/status');
    if (r.code !== 200) {
      return out;
    }
    try {
      const obj = JSON.parse(r.body) as FaceStatusResult;
      out.ok = obj.ok === true;
      out.role = obj.role ?? '';
      out.faceName = obj.face_name ?? '';
      if (obj.gallery !== undefined) {
        out.people = obj.gallery.people ?? -1;
      }
    } catch (e) {
      out.ok = false;
    }
    return out;
  }

  static async status(): Promise<StatusData | undefined> {
    IotGatewayAPI.lastStatusError = '';
    const r: HttpResult = await HttpRequest.get().get('/api/status');
    if (r.code !== 200) {
      if (r.code === 401) {
        IotGatewayAPI.lastStatusError = '登录状态失效（Cookie 没带上）';
      } else if (r.code === -1) {
        IotGatewayAPI.lastStatusError = r.body;
      } else {
        IotGatewayAPI.lastStatusError = '网关返回 HTTP ' + r.code;
      }
      return undefined;
    }
    try {
      return JSON.parse(r.body) as StatusData;
    } catch (e) {
      IotGatewayAPI.lastStatusError = '返回数据解析失败';
      return undefined;
    }
  }

  static async setDo(ch: number, on: boolean): Promise<string> {
    return await IotGatewayAPI.post('/api/control', JSON.stringify(new ControlBody(ch, on)));
  }

  static async setAll(on: boolean): Promise<string> {
    return await IotGatewayAPI.post('/api/all', JSON.stringify(new AllBody(on)));
  }

  static async tcpCoil(device: string, ch: number, on: boolean): Promise<string> {
    return await IotGatewayAPI.post('/api/tcp/coil', JSON.stringify(new TcpCoilBody(device, ch, on)));
  }

  static async tcpCoilAll(device: string, on: boolean): Promise<string> {
    return await IotGatewayAPI.post('/api/tcp/coil/all', JSON.stringify(new TcpAllBody(device, on)));
  }

  private static async post(path: string, body: string): Promise<string> {
    IotGatewayAPI.lastNeedFace = false;
    const r: HttpResult = await HttpRequest.get().postJson(path, body);
    if (r.code === 200) {
      return '';
    }
    if (r.code === 403) {
      // 403 可能是"需要人脸验证"，也可能是门锁等业务拒绝；只有 need_face 才降权限
      IotGatewayAPI.lastNeedFace = r.body.indexOf('need_face') >= 0;
      return IotGatewayAPI.lastNeedFace ? '需要人脸验证（请先点顶部「验证」）'
        : (IotGatewayAPI.errorOf(r.body).length > 0 ? IotGatewayAPI.errorOf(r.body) : '操作被拒绝（403）');
    }
    if (r.code === 401) {
      return '登录已过期，请重新登录';
    }
    return '操作失败（HTTP ' + r.code + '）';
  }
}
