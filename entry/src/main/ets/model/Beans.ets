/** /api/status 里的一个通道值 */
export interface SensorValue {
  ch: string;
  unit: string;
  raw: number;
  value: number;
}

/** /api/status -> sensors[] */
export interface SensorCard {
  key: string;
  name: string;
  values: SensorValue[];
}

/** 一路 DO（串口控制器或 TCP 线圈共用） */
export interface DoItem {
  ch: number;
  name: string;
  on: boolean;
}

/** /api/status -> tcp_do[设备名] */
export interface TcpCoilState {
  device: string;
  ok: boolean;
  error: string;
  ms: number;
  tx: string;
  rx: string;
  chs: DoItem[];
}

/** /api/status -> door */
export interface DoorState {
  enabled: boolean;
  channel: number;
  on: boolean;
  remain: number;
}

/** /api/status 整体 */
export interface StatusData {
  ts: string;
  online: boolean;
  error: string;
  sensors: SensorCard[];
  do: DoItem[];
  tcp_do: Record<string, TcpCoilState>;
  door: DoorState;
}

/** /api/face/verify 返回值 */
export interface FaceVerifyResult {
  ok: boolean;
  known: boolean;
  face: boolean;
  name: string;
  distance: number;
  role: string;
  error: string;
}

/** /api/face/status 返回值（只取用得到的字段） */
export interface FaceStatusResult {
  ok: boolean;
  role: string;
  user: string;
  face_name: string;
  available: boolean;
  error: string;
  gallery: FaceGalleryInfo;
}

/** 人脸库概要 */
export interface FaceGalleryInfo {
  people: number;
  faces: number;
}

/** 登录请求体 */
export class LoginBody {
  username: string;
  password: string;

  constructor(username: string, password: string) {
    this.username = username;
    this.password = password;
  }
}

/** 登录响应：token 用于无 Cookie 场景下维持登录态 */
export interface LoginResult {
  ok: boolean;
  user: string;
  role: string;
  token?: string;
}

/** 串口控制器单路请求体 */
export class ControlBody {
  ch: number;
  on: boolean;

  constructor(ch: number, on: boolean) {
    this.ch = ch;
    this.on = on;
  }
}

/** 串口控制器全开/全关请求体 */
export class AllBody {
  on: boolean;

  constructor(on: boolean) {
    this.on = on;
  }
}

/** TCP 线圈请求体 */
export class TcpCoilBody {
  device: string;
  ch: number;
  on: boolean;

  constructor(device: string, ch: number, on: boolean) {
    this.device = device;
    this.ch = ch;
    this.on = on;
  }
}

/** TCP 线圈整台请求体 */
export class TcpAllBody {
  device: string;
  on: boolean;

  constructor(device: string, on: boolean) {
    this.device = device;
    this.on = on;
  }
}
