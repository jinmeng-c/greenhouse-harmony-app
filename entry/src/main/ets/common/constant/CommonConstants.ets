/**
 * 全局常量
 */
export class CommonConstants {
  /** 默认网关地址（模拟器用 10.0.2.2:8000；真机改成电脑局域网 IP） */
  static readonly DEFAULT_BASE_URL: string = 'http://10.0.2.2:8000';
  /** 状态轮询间隔（毫秒） */
  static readonly POLL_MS: number = 3000;
}
