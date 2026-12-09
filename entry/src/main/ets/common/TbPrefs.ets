import preferences from '@ohos.data.preferences';
import common from '@ohos.app.ability.common';

/** TB 链路默认地址：云端；实验环境用 TB_LAB_URL 切换 */
export const TB_DEFAULT_URL: string = 'https://tb.nlecloud.com';
export const TB_LAB_URL: string = 'http://192.168.1.100';

const PREF_FILE: string = 'tb_prefs';
const K_URL: string = 'tb_url';
const K_USER: string = 'tb_user';
const K_TOKEN: string = 'tb_token';

/**
 * 演示开关：true = 每次冷启动后进入 TB 强制重新登录（清 token，保留地址/账号）；
 * false = 恢复原来的持久化行为（有 token 直接进监控页）。
 * 只在 TB 链路生效，不影响网关登录 / 人脸 / 植物监控。
 */
export const DEMO_FORCE_TB_LOGIN: boolean = true;

export class TbPrefsData {
  url: string = TB_DEFAULT_URL;
  user: string = '';
  token: string = '';
}

/**
 * TB 登录信息本地持久化（站点地址 / 上次账号 / token）。
 * token 只在需要时读写，不打印、不写日志。
 */
export class TbPrefs {
  private static store: preferences.Preferences | null = null;

  static async open(ctx: common.UIAbilityContext): Promise<void> {
    if (TbPrefs.store === null) {
      TbPrefs.store = await preferences.getPreferences(ctx, PREF_FILE);
    }
  }

  static async load(): Promise<TbPrefsData> {
    const out: TbPrefsData = new TbPrefsData();
    const st: preferences.Preferences | null = TbPrefs.store;
    if (st === null) {
      return out;
    }
    out.url = (await st.get(K_URL, TB_DEFAULT_URL)) as string;
    out.user = (await st.get(K_USER, '')) as string;
    out.token = (await st.get(K_TOKEN, '')) as string;
    return out;
  }

  static async save(url: string, user: string, token: string): Promise<void> {
    const st: preferences.Preferences | null = TbPrefs.store;
    if (st === null) {
      return;
    }
    await st.put(K_URL, url);
    await st.put(K_USER, user);
    await st.put(K_TOKEN, token);
    await st.flush();
  }

  static async saveToken(token: string): Promise<void> {
    const st: preferences.Preferences | null = TbPrefs.store;
    if (st === null) {
      return;
    }
    await st.put(K_TOKEN, token);
    await st.flush();
  }

  /** 只清 token，保留站点地址与上次账号（冷启动强制登录 / 手动清缓存共用） */
  static async clearToken(): Promise<void> {
    await TbPrefs.saveToken('');
  }
}
