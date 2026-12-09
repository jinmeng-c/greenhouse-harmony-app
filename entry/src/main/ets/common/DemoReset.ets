import common from '@ohos.app.ability.common';
import fs from '@ohos.file.fs';
import { DEMO_FORCE_TB_LOGIN, TbPrefs } from './TbPrefs';

/** 植物监控缩略图缓存目录（相对 cacheDir，未使用时不创建） */
const THUMB_DIR: string = 'plant_thumbs';

/**
 * 演示用清理逻辑（冷启动强制登录 / 首页手动清缓存共用一套函数）
 *
 * - TB 登录态：清 token，保留站点地址与上次账号
 * - 缩略图缓存：删 cacheDir/plant_thumbs，目录不存在时静默跳过
 * - 管理员状态：仅复位 AppStorage 的本地标记，不动网关登录态
 */
export class DemoReset {
  /** 进程内标记：冷启动清理只做一次，登录后回到监控页不会被二次清空 */
  private static coldStartDone: boolean = false;

  /** 清 TB 登录态（token），保留平台地址与上次账号 */
  static async clearTbLogin(ctx: common.UIAbilityContext): Promise<void> {
    await TbPrefs.open(ctx);
    await TbPrefs.clearToken();
  }

  /** 删缩略图缓存目录；不存在或删除失败都不影响主流程 */
  static clearThumbCache(ctx: common.UIAbilityContext): void {
    const dir: string = ctx.cacheDir + '/' + THUMB_DIR;
    try {
      if (fs.accessSync(dir)) {
        fs.rmdirSync(dir);
      }
    } catch (e) {
      // 缓存目录缺失或占用：忽略，下一次进植物页会自动重新下载
    }
  }

  /** 复位本地管理员状态（不需要重新输入网关密码，但写操作要重新人脸验证） */
  static resetAdmin(): void {
    AppStorage.setOrCreate('gwIsAdmin', false);
    AppStorage.setOrCreate('gwAdminName', '');
  }

  /**
   * TB 入口初始化时调用：冷启动后的第一次进入 TB 清 token，
   * 由 DEMO_FORCE_TB_LOGIN 控制；关闭后恢复原来的持久化行为。
   */
  static async onTbEntry(ctx: common.UIAbilityContext): Promise<void> {
    if (!DEMO_FORCE_TB_LOGIN || DemoReset.coldStartDone) {
      return;
    }
    DemoReset.coldStartDone = true;
    await DemoReset.clearTbLogin(ctx);
  }

  /** 首页「清除缓存」：TB 登录态 + 缩略图缓存 + 管理员状态 */
  static async clearAll(ctx: common.UIAbilityContext): Promise<void> {
    await DemoReset.clearTbLogin(ctx);
    DemoReset.clearThumbCache(ctx);
    DemoReset.resetAdmin();
  }
}
