import router from '@ohos.router';
import common from '@ohos.app.ability.common';
import promptAction from '@ohos.promptAction';
import { TbApi, TbResult } from '../api/TbApi';
import { TbPrefs, TbPrefsData, TB_DEFAULT_URL, TB_LAB_URL } from '../common/TbPrefs';
import { UiTheme } from '../common/theme/UiTheme';

interface TbLoginParams {
  msg?: string;
}

/**
 * TB 链路登录页
 *
 * - 站点地址可填：默认云端 https://tb.nlecloud.com，可一键切回实验环境
 * - 账号密码登录（POST /api/auth/login），token 持久化到本地偏好
 * - 记住上次账号；401 / 过期时由监控页带提示跳回本页
 */
@Entry
@Component
struct TbLogin {
  @State url: string = TB_DEFAULT_URL;
  @State user: string = '';
  @State pwd: string = '';
  @State remember: boolean = true;
  @State busy: boolean = false;
  @State err: string = '';
  @State notice: string = '';

  async aboutToAppear(): Promise<void> {
    const p: TbLoginParams | undefined = router.getParams() as TbLoginParams | undefined;
    if (p !== undefined && p.msg !== undefined) {
      this.notice = p.msg;
    }
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    await TbPrefs.open(ctx);
    const d: TbPrefsData = await TbPrefs.load();
    this.url = d.url;
    this.user = d.user;
    this.remember = d.user.length > 0;
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  private async doLogin(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.err = '';
    this.notice = '';
    const url: string = this.url.trim();
    if (url.length === 0) {
      this.err = '请填写平台地址';
      return;
    }
    if (this.user.trim().length === 0 || this.pwd.length === 0) {
      this.err = '请填写账号和密码';
      return;
    }
    this.busy = true;
    const r: TbResult = await TbApi.login(url, this.user.trim(), this.pwd);
    this.busy = false;
    if (r.code !== 200) {
      this.err = r.error.length > 0 ? r.error : '登录失败';
      return;
    }
    const token: string = TbApi.currentToken();
    if (token.length === 0) {
      this.err = '登录成功但没有拿到 token';
      return;
    }
    await TbPrefs.save(TbApi.baseUrl(), this.remember ? this.user.trim() : '', token);
    this.toast('登录成功');
    router.replaceUrl({ url: 'pages/TbMonitor' });
  }

  @Builder
  presetBtn(text: string, target: string) {
    Button(text)
      .height(32)
      .fontSize(12)
      .backgroundColor(this.url === target ? UiTheme.BLUE : UiTheme.SURFACE_HI)
      .fontColor(this.url === target ? '#ffffff' : UiTheme.TEXT_SUB)
      .borderRadius(8)
      .onClick(() => {
        this.url = target;
      })
  }

  build() {
    Column() {
      Column({ space: 12 }) {
        Text('物联网智慧网关')
          .fontSize(28)
          .fontColor(UiTheme.TEXT)
          .fontWeight(FontWeight.Bold)
        Text('ThingsBoard 账号登录 · token 自动保存')
          .fontSize(13)
          .fontColor(UiTheme.TEXT_SUB)

        Text('平台地址').fontSize(12).fontColor(UiTheme.TEXT_SUB).width('100%')
        TextInput({ text: this.url, placeholder: TB_DEFAULT_URL })
          .height(48).backgroundColor(UiTheme.BG).fontColor(UiTheme.TEXT)
          .borderRadius(10).border({ width: 1, color: UiTheme.BORDER })
          .onChange((v: string) => {
            this.url = v;
          })
        Row({ space: 8 }) {
          this.presetBtn('云端 tb.nlecloud.com', TB_DEFAULT_URL)
          this.presetBtn('实验环境 192.168.1.100', TB_LAB_URL)
        }
        .width('100%')

        Text('账号').fontSize(12).fontColor(UiTheme.TEXT_SUB).width('100%')
        TextInput({ text: this.user, placeholder: '邮箱账号' })
          .height(48).backgroundColor(UiTheme.BG).fontColor(UiTheme.TEXT)
          .borderRadius(10).border({ width: 1, color: UiTheme.BORDER })
          .onChange((v: string) => {
            this.user = v;
          })

        Text('密码').fontSize(12).fontColor(UiTheme.TEXT_SUB).width('100%')
        TextInput({ text: this.pwd, placeholder: '密码' })
          .type(InputType.Password)
          .height(48).backgroundColor(UiTheme.BG).fontColor(UiTheme.TEXT)
          .borderRadius(10).border({ width: 1, color: UiTheme.BORDER })
          .onChange((v: string) => {
            this.pwd = v;
          })

        Row({ space: 8 }) {
          Checkbox({ name: 'remember' })
            .select(this.remember)
            .selectedColor(UiTheme.BLUE)
            .onChange((v: boolean) => {
              this.remember = v;
            })
          Text('记住上次账号').fontSize(12).fontColor(UiTheme.TEXT_SUB)
        }
        .width('100%')

        if (this.notice.length > 0) {
          Text(this.notice).fontSize(12).fontColor(UiTheme.WARN).width('100%')
        }
        if (this.err.length > 0) {
          Text(this.err).fontSize(12).fontColor(UiTheme.DANGER).width('100%')
        }

        Button(this.busy ? '登录中…' : '登 录')
          .width('100%').height(52)
          .fontSize(17).fontWeight(FontWeight.Medium)
          .backgroundColor(this.busy ? UiTheme.ORANGE_DIM : UiTheme.ORANGE)
          .fontColor('#ffffff')
          .borderRadius(10)
          .enabled(!this.busy)
          .onClick(() => {
            this.doLogin();
          })

        Button('返回')
          .width('100%').height(44)
          .fontSize(14)
          .backgroundColor(UiTheme.SURFACE)
          .fontColor(UiTheme.TEXT_SUB)
          .borderRadius(10)
          .onClick(() => {
            router.back();
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 24, bottom: 24 })
      .backgroundColor(UiTheme.SURFACE)
      .borderRadius(18)
      .border({ width: 1, color: UiTheme.BORDER })
      .shadow({ radius: 18, color: UiTheme.SHADOW, offsetX: 0, offsetY: 8 })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 22, right: 22 })
    .justifyContent(FlexAlign.Center)
    .linearGradient({
      angle: 165,
      colors: [[UiTheme.BG_TOP, 0.0], [UiTheme.BG_BOTTOM, 1.0]]
    })
  }
}
