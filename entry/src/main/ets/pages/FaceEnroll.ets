import router from '@ohos.router';
import common from '@ohos.app.ability.common';
import promptAction from '@ohos.promptAction';
import { EnrollOutcome, IotGatewayAPI } from '../api/IotGatewayAPI';
import { UiTheme } from '../common/theme/UiTheme';
import { DirImage, DirImageResult } from '../common/utils/DirImage';
import { ImageDataOutcome, ImagePicker, UriOutcome } from '../common/utils/ImagePicker';

/**
 * 人脸录入页（仅 admin）：
 * 相册选图或系统相机拍照 → 读文件转 base64 → POST /api/face/enroll
 * 不做本地识别，识别与建库由网关完成。
 */
@Entry
@Component
struct FaceEnroll {
  @StorageLink('gwIsAdmin') isAdmin: boolean = false;
  @State name: string = '';
  @State previewUri: string = '';
  @State dataUrl: string = '';
  @State busy: boolean = false;
  @State err: string = '';
  @State okMsg: string = '';
  @State dirPath: string = '';

  aboutToAppear(): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    this.dirPath = ctx.filesDir;
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  private async chooseFromAlbum(): Promise<void> {
    const picked: UriOutcome = await ImagePicker.pickFromAlbum();
    if (picked.error.length > 0) {
      this.err = picked.error;
      return;
    }
    if (picked.uri.length > 0) {
      this.applyPicked(ImagePicker.loadAsDataUrl(picked.uri));
    }
  }

  private async chooseFromCamera(): Promise<void> {
    const picked: UriOutcome = await ImagePicker.takePhoto(getContext(this));
    if (picked.error.length > 0) {
      this.err = picked.error;
      return;
    }
    if (picked.uri.length > 0) {
      this.applyPicked(ImagePicker.loadAsDataUrl(picked.uri));
    }
  }

  /** 从 App 沙箱目录取最新一张图（无摄像头时模拟拍照） */
  private loadFromDir(): void {
    if (this.dirPath.length === 0) {
      this.err = '无法获取 App 沙箱目录，请重新进入本页';
      return;
    }
    const r: DirImageResult = DirImage.loadLatest(this.dirPath);
    if (!r.ok) {
      this.okMsg = '';
      this.err = r.error;
      return;
    }
    this.err = '';
    this.previewUri = r.uri;
    this.dataUrl = r.dataUrl;
    this.okMsg = '已从目录取图：' + r.uri.substring(r.uri.lastIndexOf('/') + 1);
  }

  private applyPicked(r: ImageDataOutcome): void {
    if (!r.ok) {
      this.okMsg = '';
      this.err = r.error;
      return;
    }
    this.err = '';
    this.okMsg = '';
    this.previewUri = r.uri;
    this.dataUrl = r.dataUrl;
  }

  private async submit(): Promise<void> {
    if (this.busy) {
      return;
    }
    const name: string = this.name.trim();
    if (name.length === 0) {
      this.err = '请输入姓名';
      return;
    }
    if (this.dataUrl.length === 0) {
      this.err = '请先选择照片或拍照';
      return;
    }
    this.busy = true;
    this.err = '';
    this.okMsg = '';
    const out: EnrollOutcome = await IotGatewayAPI.enroll(name, [this.dataUrl]);
    this.busy = false;
    if (out.ok) {
      this.okMsg = '录入成功：人脸库已有 ' + out.people + ' 人（本次保存 '
        + out.saved + ' 张，跳过 ' + out.skipped + ' 张）';
      this.toast('录入成功');
      return;
    }
    if (out.needAdmin) {
      this.err = '仅管理员可录入人脸，请先完成人脸验证';
    } else if (out.needLogin) {
      this.err = '登录已过期，请返回登录页重新登录';
    } else {
      this.err = out.error.length > 0 ? out.error : '录入失败，请重试';
    }
  }

  build() {
    Column() {
      Column({ space: 12 }) {
        Text('人脸录入')
          .fontSize(26).fontColor(UiTheme.TEXT).fontWeight(FontWeight.Bold)
        Text('仅管理员可用 · 识别与建库由网关完成')
          .fontSize(12).fontColor(UiTheme.TEXT_SUB)

        if (!this.isAdmin) {
          Text('当前不是管理员，请先完成人脸验证').fontSize(13).fontColor(UiTheme.WARN)
          Button('返回').width('100%').height(44).margin({ top: 8 })
            .backgroundColor(UiTheme.SURFACE).fontColor(UiTheme.TEXT_SUB)
            .onClick(() => {
              router.back();
            })
        } else {
          TextInput({ text: this.name, placeholder: '姓名（最长 20 字）' })
            .height(48).backgroundColor(UiTheme.BG).fontColor(UiTheme.TEXT)
            .borderRadius(10).border({ width: 1, color: UiTheme.BORDER })
            .onChange((v: string) => {
              this.name = v;
            })

          if (this.previewUri.length > 0) {
            Image(this.previewUri)
              .width('100%').height(190)
              .objectFit(ImageFit.Cover)
              .borderRadius(12)
          } else {
            Column({ space: 6 }) {
              Text('未选择照片').fontSize(13).fontColor(UiTheme.TEXT_MUTED)
              Text('建议正脸、光线充足、画面里只有一张脸')
                .fontSize(11).fontColor(UiTheme.TEXT_MUTED)
            }
            .width('100%').height(190)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(UiTheme.SURFACE)
            .borderRadius(12)
          }

          Row({ space: 8 }) {
            Button('从相册选择')
              .layoutWeight(1).height(44).fontSize(12)
              .backgroundColor(UiTheme.SURFACE_HI).fontColor(UiTheme.TEXT)
              .enabled(!this.busy)
              .onClick(() => {
                this.chooseFromAlbum();
              })
            Button('拍照')
              .layoutWeight(1).height(44).fontSize(12)
              .backgroundColor(UiTheme.SURFACE_HI).fontColor(UiTheme.TEXT)
              .enabled(!this.busy)
              .onClick(() => {
                this.chooseFromCamera();
              })
            Button('从目录抓拍')
              .layoutWeight(1).height(44).fontSize(12)
              .backgroundColor(UiTheme.SURFACE_HI).fontColor(UiTheme.CYAN)
              .enabled(!this.busy)
              .onClick(() => {
                this.loadFromDir();
              })
          }
          .width('100%')

          Text('目录抓拍目录：' + this.dirPath)
            .fontSize(9).fontColor(UiTheme.TEXT_MUTED)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          if (this.err.length > 0) {
            Text(this.err).fontSize(12).fontColor(UiTheme.DANGER).width('100%')
          }
          if (this.okMsg.length > 0) {
            Text(this.okMsg).fontSize(12).fontColor(UiTheme.SUCCESS).width('100%')
          }

          Button(this.busy ? '上传中…' : '提交录入')
            .width('100%').height(50)
            .fontSize(17).fontWeight(FontWeight.Medium)
            .backgroundColor(this.busy ? UiTheme.ORANGE_DIM : UiTheme.ORANGE)
            .fontColor('#ffffff').borderRadius(10)
            .enabled(!this.busy)
            .onClick(() => {
              this.submit();
            })

          Button('返回主界面')
            .width('100%').height(42).fontSize(13)
            .backgroundColor(UiTheme.SURFACE).fontColor(UiTheme.TEXT_SUB)
            .borderRadius(10)
            .onClick(() => {
              router.back();
            })
        }
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 20, bottom: 20 })
      .backgroundColor(UiTheme.SURFACE)
      .borderRadius(18)
      .border({ width: 1, color: UiTheme.BORDER })
      .shadow({ radius: 18, color: UiTheme.SHADOW, offsetX: 0, offsetY: 8 })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 18, right: 18 })
    .justifyContent(FlexAlign.Center)
    .linearGradient({
      angle: 165,
      colors: [[UiTheme.BG_TOP, 0.0], [UiTheme.BG_BOTTOM, 1.0]]
    })
  }
}
