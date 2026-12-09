import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { AdminStatus, FaceOutcome, IotGatewayAPI } from '../api/IotGatewayAPI';
import { UiTheme } from '../common/theme/UiTheme';

/** 与网关 auth.yaml 的 threshold 保持一致（仅用于文案展示，实际判定在网关） */
const FACE_THRESHOLD: number = 0.8;

/**
 * 人脸验证页：网关登录成功 → 本页 → 主界面
 * 网关用本机摄像头抓帧识别，最长约 30 秒；通过后同一 token 升级为 admin。
 */
@Entry
@Component
struct FaceVerify {
  @StorageLink('gwIsAdmin') isAdmin: boolean = false;
  @StorageLink('gwAdminName') adminName: string = '';
  @State checking: boolean = true;
  @State passed: boolean = false;
  @State name: string = '';
  @State distance: number = -1;
  @State err: string = '';
  @State remain: number = 30;
  @State needLogin: boolean = false;
  private timerId: number = -1;

  aboutToAppear(): void {
    this.start();
  }

  aboutToDisappear(): void {
    this.stopTimer();
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  private stopTimer(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private startTimer(): void {
    this.stopTimer();
    this.remain = 30;
    this.timerId = setInterval(() => {
      if (this.remain > 0) {
        this.remain -= 1;
      }
      if (this.remain === 0) {
        this.stopTimer();
      }
    }, 1000);
  }

  private async start(): Promise<void> {
    if (this.checking && this.timerId >= 0) {
      return; // 已在验证中，防止连点
    }
    this.checking = true;
    this.passed = false;
    this.err = '';
    this.name = '';
    this.distance = -1;
    this.needLogin = false;
    this.startTimer();
    const out: FaceOutcome = await IotGatewayAPI.faceVerify('admin');
    this.checking = false;
    this.stopTimer();
    if (out.ok && out.known) {
      this.passed = true;
      this.name = out.name;
      this.distance = out.distance;
      this.isAdmin = true;
      this.adminName = out.name;
      this.toast('人脸验证通过，当前为管理员');
      setTimeout(() => {
        router.replaceUrl({ url: 'pages/Index' });
      }, 1200);
      return;
    }
    // 验证失败不等于被降权：权限仍以服务端 role 为准，这里不改本地 isAdmin
    this.needLogin = out.needLogin;
    this.err = await this.failMessage(out);
  }

  /**
   * 失败原因分流：摄像头故障 / 没检测到人脸 / 人脸库为空 / 相似度不足。
   * 注意：网关的录入接口要求 admin，App 内无法自助录入，必须指向网关网页端。
   */
  private async failMessage(out: FaceOutcome): Promise<string> {
    if (out.httpCode === 503) {
      return out.error; // 摄像头打不开/被占用，已带网关给的具体原因
    }
    if (out.needLogin) {
      return out.error;
    }
    if (out.httpCode !== 200) {
      return out.error.length > 0 ? out.error : '验证失败，请重试';
    }
    if (!out.face) {
      return '网关摄像头没检测到人脸：请正对摄像头、保持光线充足，画面里只留一张脸后重试';
    }
    const a: AdminStatus = await IotGatewayAPI.adminStatus();
    if (a.ok && a.people <= 0) {
      return '检测到人脸，但网关人脸库为空。App 内录入需要管理员权限，请用浏览器打开网关网页端（http://网关地址/）的「人脸录入」录入本人后再验证';
    }
    const d: string = out.distance >= 0 ? out.distance.toFixed(3) : '未知';
    return '检测到人脸，但相似度不足（距离 ' + d + '，阈值 ' + FACE_THRESHOLD.toFixed(2)
      + '）：请靠近摄像头、正面无遮挡、光线均匀后重试。若本人还没录入，App 内录入需管理员权限，请改用网关网页端「人脸录入」';
  }

  private backToLogin(): void {
    this.isAdmin = false;
    this.adminName = '';
    router.replaceUrl({ url: 'pages/Index' });
  }

  build() {
    Column() {
      Column({ space: 14 }) {
        Text('人脸验证')
          .fontSize(28)
          .fontColor(UiTheme.TEXT)
          .fontWeight(FontWeight.Bold)
        Text('网关管理员身份确认')
          .fontSize(13)
          .fontColor(UiTheme.TEXT_SUB)

        Column({ space: 10 }) {
          if (this.passed) {
            Text('已通过').fontSize(36).fontColor(UiTheme.SUCCESS).fontWeight(FontWeight.Bold)
            Text(this.name.length > 0 ? ('姓名：' + this.name) : '已识别到管理员')
              .fontSize(16).fontColor(UiTheme.TEXT)
            if (this.distance >= 0) {
              Text('匹配距离：' + this.distance.toFixed(3))
                .fontSize(12).fontColor(UiTheme.TEXT_SUB)
            }
          } else if (this.checking) {
            LoadingProgress().width(56).height(56).color(UiTheme.ORANGE)
            Text('请正对网关摄像头').fontSize(16).fontColor(UiTheme.TEXT)
            Text(this.remain > 0 ? ('剩余 ' + this.remain + ' 秒')
              : '已超过 30 秒，仍在等待网关回执…')
              .fontSize(12).fontColor(UiTheme.TEXT_SUB)
          } else {
            Text('未通过').fontSize(30).fontColor(UiTheme.DANGER).fontWeight(FontWeight.Bold)
            Text('请正对摄像头，保持画面中只有一张清晰人脸')
              .fontSize(12).fontColor(UiTheme.TEXT_SUB)
          }
        }
        .width('100%')
        .height(180)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(UiTheme.SURFACE)
        .borderRadius(14)

        if (this.err.length > 0) {
          Text(this.err).fontSize(12).fontColor(UiTheme.DANGER).width('100%')
        }

        if (!this.checking && !this.passed) {
          Button(this.needLogin ? '重新登录网关' : '重新验证')
            .width('100%').height(50)
            .fontSize(17).fontWeight(FontWeight.Medium)
            .backgroundColor(UiTheme.ORANGE)
            .fontColor('#ffffff')
            .borderRadius(10)
            .onClick(() => {
              if (this.needLogin) {
                this.backToLogin();
              } else {
                this.start();
              }
            })
        }

        if (!this.passed) {
          Button('返回登录')
            .width('100%').height(44)
            .fontSize(14)
            .backgroundColor(UiTheme.SURFACE)
            .fontColor(UiTheme.TEXT_SUB)
            .borderRadius(10)
            .enabled(!this.checking)
            .onClick(() => {
              this.backToLogin();
            })
        } else {
          Text('正在进入主界面…').fontSize(12).fontColor(UiTheme.TEXT_MUTED)
        }
      }
      .width('100%')
      .padding({ left: 28, right: 28 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .linearGradient({
      angle: 165,
      colors: [[UiTheme.BG_TOP, 0.0], [UiTheme.BG_BOTTOM, 1.0]]
    })
  }
}
