import router from '@ohos.router';
import common from '@ohos.app.ability.common';
import promptAction from '@ohos.promptAction';
import image from '@ohos.multimedia.image';
import util from '@ohos.util';
import {
  IotGatewayAPI,
  PlantApplyOutcome,
  PlantPredictOutcome,
  PlantSample,
  PlantSamplesOutcome,
  SampleImageOutcome
} from '../api/IotGatewayAPI';
import { UiTheme } from '../common/theme/UiTheme';
import { DirImage, DirImageResult } from '../common/utils/DirImage';
import { ImageDataOutcome, ImagePicker, UriOutcome } from '../common/utils/ImagePicker';

/** 服务器样例图卡片：二进制解码成 PixelMap，避免依赖沙箱文件路径 */
class SampleCard {
  name: string = '';
  stageHint: string = '';
  pixel: image.PixelMap | undefined = undefined;
  failed: boolean = false;
}

/** 内置样例：资源 id + 解码后的像素图 */
class BuiltinSample {
  key: string = '';
  label: string = '';
  resId: number = 0;
  pixel: image.PixelMap | undefined = undefined;
  dataUrl: string = '';
  failed: boolean = false;

  constructor(key: string, label: string, resId: number) {
    this.key = key;
    this.label = label;
    this.resId = resId;
  }
}

/**
 * 单个补光通道行。
 * 必须用 @Prop 承接数值：@Builder 按值传参时，调用点位于 If 分支里，
 * 分支不重建就不会重新调用，卡片会一直停在上一次渲染的数值上。
 */
@Component
struct ChannelRow {
  @Prop label: string = '';
  @Prop color: string = '';
  @Prop value: number = 0;

  private barWidth(): string {
    const p: number = this.value < 0 ? 0 : (this.value > 255 ? 255 : this.value);
    return Math.round(p / 255 * 100) + '%';
  }

  build() {
    Row({ space: 10 }) {
      Text(this.label).fontSize(12).fontColor(UiTheme.TEXT).width(38)
      Row() {
        Column()
          .width(this.barWidth())
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.color)
      }
      .layoutWeight(1)
      .height(6)
      .borderRadius(3)
      .backgroundColor(UiTheme.SURFACE_HI)

      Text(this.value.toString())
        .fontSize(13)
        .fontColor(this.color)
        .fontWeight(FontWeight.Medium)
        .width(34)
        .textAlign(TextAlign.End)
    }
    .width('100%')
  }
}

/**
 * 植物监控：拍照/选图 → 自动识别生长阶段 → 展示补光灯建议 → 确认下发。
 * 识别与下发均由网关完成，本页只做取图、展示和鉴权提示。
 */
@Entry
@Component
struct PlantMonitor {
  @StorageLink('gwIsAdmin') isAdmin: boolean = false;
  @State previewUri: string = '';
  @State previewPixel: image.PixelMap | undefined = undefined;
  @State dataUrl: string = '';
  @State predicting: boolean = false;
  @State applying: boolean = false;
  @State err: string = '';
  @State okMsg: string = '';
  @State hasResult: boolean = false;
  @State stage: string = '';
  @State stageCn: string = '';
  @State confidence: number = 0;
  @State hasSuggestion: boolean = false;
  @State r1: number = 0;
  @State r2: number = 0;
  @State b1: number = 0;
  @State b2: number = 0;
  @State w: number = 0;
  @State prevStageCn: string = '';
  @State lastStageCn: string = '';
  @State dirPath: string = '';
  @State samples: SampleCard[] = [];
  @State samplesLoading: boolean = false;
  @State samplesErr: string = '';
  @State builtins: BuiltinSample[] = [];

  aboutToAppear(): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    this.dirPath = ctx.filesDir;
    this.loadSamples();
    this.loadBuiltins(ctx);
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  private async chooseFromAlbum(): Promise<void> {
    const picked: UriOutcome = await ImagePicker.pickFromAlbum();
    this.handleUri(picked);
  }

  private async chooseFromCamera(): Promise<void> {
    const picked: UriOutcome = await ImagePicker.takePhoto(getContext(this));
    this.handleUri(picked);
  }

  private handleUri(picked: UriOutcome): void {
    if (picked.error.length > 0) {
      this.err = picked.error;
      return;
    }
    if (picked.uri.length === 0) {
      return;
    }
    const read: ImageDataOutcome = ImagePicker.loadAsDataUrl(picked.uri);
    if (!read.ok) {
      this.err = read.error;
      return;
    }
    this.setImage(read.uri, read.dataUrl);
  }

  /** 目录抓拍：取 filesDir 下最新图片 */
  private chooseFromDir(): void {
    if (this.dirPath.length === 0) {
      this.err = '无法获取 App 沙箱目录，请重新进入本页';
      return;
    }
    const r: DirImageResult = DirImage.loadLatest(this.dirPath);
    if (!r.ok) {
      this.err = r.error;
      return;
    }
    this.setImage(r.uri, r.dataUrl);
  }

  private setImage(uri: string, dataUrl: string): void {
    this.previewUri = uri;
    this.previewPixel = undefined;
    this.dataUrl = dataUrl;
    this.err = '';
    this.okMsg = '';
    this.predict();
  }

  /** 选完图自动上传识别 */
  private async predict(): Promise<void> {
    if (this.predicting) {
      return;
    }
    this.predicting = true;
    this.err = '';
    this.okMsg = '';
    const out: PlantPredictOutcome = await IotGatewayAPI.plantPredict(this.dataUrl);
    this.predicting = false;
    this.applyPredict(out);
  }

  /** 点样例图：直接按文件名识别，不上传图片 */
  private async predictSample(card: SampleCard): Promise<void> {
    if (this.predicting) {
      return;
    }
    this.previewPixel = card.pixel;
    this.previewUri = '';
    this.dataUrl = '';
    this.predicting = true;
    this.err = '';
    this.okMsg = '';
    const out: PlantPredictOutcome = await IotGatewayAPI.plantPredictPath(card.name);
    this.predicting = false;
    this.applyPredict(out);
  }

  /** predict 与 predict_path 共用结果处理：阶段、置信度、对比、五通道 */
  private applyPredict(out: PlantPredictOutcome): void {
    if (!out.ok) {
      this.hasResult = false;
      this.err = out.error.length > 0 ? out.error : '识别失败，请重拍';
      return;
    }
    // 「上一轮」只取上一次成功识别的阶段，和本次赋值互不影响
    const prevCn: string = this.lastStageCn;
    const curCn: string = out.stageCn.length > 0 ? out.stageCn : out.stage;
    this.prevStageCn = prevCn;
    this.hasResult = true;
    this.stage = out.stage;
    this.stageCn = curCn;
    this.lastStageCn = curCn;
    this.confidence = out.confidence;
    this.hasSuggestion = out.hasSuggestion;
    // 五通道严格取本次响应；无建议时清零，避免残留上一轮数值
    this.r1 = out.hasSuggestion ? out.suggestion.red1 : 0;
    this.r2 = out.hasSuggestion ? out.suggestion.red2 : 0;
    this.b1 = out.hasSuggestion ? out.suggestion.blue1 : 0;
    this.b2 = out.hasSuggestion ? out.suggestion.blue2 : 0;
    this.w = out.hasSuggestion ? out.suggestion.white : 0;
  }

  /** 拉服务器样例图列表，逐张下载缩略图落盘 */
  private async loadSamples(): Promise<void> {
    this.samplesLoading = true;
    this.samplesErr = '';
    const out: PlantSamplesOutcome = await IotGatewayAPI.plantSamples();
    if (!out.ok) {
      this.samplesLoading = false;
      this.samplesErr = out.error.length > 0 ? out.error : '样例图列表加载失败';
      return;
    }
    const cards: SampleCard[] = [];
    out.items.forEach((s: PlantSample) => {
      const c = new SampleCard();
      c.name = s.name;
      c.stageHint = s.stageHint;
      cards.push(c);
    });
    this.samples = cards;
    this.samplesLoading = false;
    if (cards.length === 0) {
      return;
    }
    cards.forEach((c: SampleCard) => {
      this.downloadThumb(c);
    });
  }

  /** 缩略图：带 token 下载字节后直接解码成 PixelMap，不依赖沙箱文件路径 */
  private async downloadThumb(card: SampleCard): Promise<void> {
    const r: SampleImageOutcome = await IotGatewayAPI.plantSampleImage(card.name);
    if (!r.ok || r.data === undefined) {
      card.failed = true;
      this.samples = this.samples.slice();
      return;
    }
    try {
      const src: image.ImageSource = image.createImageSource(r.data);
      card.pixel = await src.createPixelMap();
      src.release();
    } catch (e) {
      card.failed = true;
    }
    this.samples = this.samples.slice();
  }

  /** 内置样例：8 张打包在 App 资源里，识别时转 base64 走 /api/plant/predict */
  private builtinDefs(): BuiltinSample[] {
    const list: BuiltinSample[] = [];
    list.push(new BuiltinSample('pitaya_squaring_1', '花蕾期 1', $r('app.media.pitaya_squaring_1').id));
    list.push(new BuiltinSample('pitaya_squaring_2', '花蕾期 2', $r('app.media.pitaya_squaring_2').id));
    list.push(new BuiltinSample('pitaya_blooming_1', '开花期 1', $r('app.media.pitaya_blooming_1').id));
    list.push(new BuiltinSample('pitaya_blooming_2', '开花期 2', $r('app.media.pitaya_blooming_2').id));
    list.push(new BuiltinSample('pitaya_fruiting_1', '结果期 1', $r('app.media.pitaya_fruiting_1').id));
    list.push(new BuiltinSample('pitaya_fruiting_2', '结果期 2', $r('app.media.pitaya_fruiting_2').id));
    list.push(new BuiltinSample('pitaya_fructescence_1', '成熟期 1', $r('app.media.pitaya_fructescence_1').id));
    list.push(new BuiltinSample('pitaya_fructescence_2', '成熟期 2', $r('app.media.pitaya_fructescence_2').id));
    return list;
  }

  private async loadBuiltins(ctx: common.UIAbilityContext): Promise<void> {
    const list: BuiltinSample[] = this.builtinDefs();
    this.builtins = list;
    for (let i = 0; i < list.length; i++) {
      const b: BuiltinSample = list[i];
      try {
        const bytes: Uint8Array = ctx.resourceManager.getMediaContentSync(b.resId);
        const ab: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset,
          bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
        b.dataUrl = 'data:image/png;base64,' + new util.Base64Helper().encodeToStringSync(bytes);
        const src: image.ImageSource = image.createImageSource(ab);
        b.pixel = await src.createPixelMap();
        src.release();
      } catch (e) {
        b.failed = true;
      }
      this.builtins = this.builtins.slice();
    }
  }

  private predictBuiltin(b: BuiltinSample): void {
    if (this.predicting) {
      return;
    }
    if (b.dataUrl.length === 0) {
      this.err = '内置样例读取失败，请重试';
      return;
    }
    this.previewPixel = b.pixel;
    this.previewUri = '';
    this.dataUrl = b.dataUrl;
    this.err = '';
    this.okMsg = '';
    this.predict();
  }

  private async applyToLight(): Promise<void> {
    if (!this.isAdmin) {
      this.toast('请先完成人脸验证');
      return;
    }
    if (this.applying || !this.hasResult) {
      return;
    }
    this.applying = true;
    this.err = '';
    this.okMsg = '';
    const out: PlantApplyOutcome = await IotGatewayAPI.plantApply(this.stage);
    this.applying = false;
    if (!out.ok) {
      this.err = out.error.length > 0 ? out.error : '下发失败，请重试';
      return;
    }
    if (out.hasApplied) {
      this.hasSuggestion = true;
      this.r1 = out.applied.red1;
      this.r2 = out.applied.red2;
      this.b1 = out.applied.blue1;
      this.b2 = out.applied.blue2;
      this.w = out.applied.white;
    }
    this.okMsg = out.message.length > 0 ? out.message : '已应用到灯带';
    this.toast('已下发到补光灯');
  }

  private pct(v: number): string {
    return Math.round(v * 100) + '%';
  }

  @Builder
  sampleThumb(c: SampleCard) {
    Column({ space: 5 }) {
      if (c.pixel !== undefined) {
        Image(c.pixel!)
          .width(104).height(76)
          .objectFit(ImageFit.Cover)
          .borderRadius(10)
      } else {
        Column({ space: 3 }) {
          Text(c.failed ? '缩略图失败' : '加载中…')
            .fontSize(9).fontColor(UiTheme.TEXT_MUTED)
          if (c.failed) {
            Text('可点击直接识别').fontSize(8).fontColor(UiTheme.TEXT_MUTED)
          }
        }
        .width(104).height(76)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(UiTheme.SURFACE_HI)
        .borderRadius(10)
      }
      Text(c.name)
        .fontSize(9).fontColor(UiTheme.TEXT_SUB)
        .width(104).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width(104)
    .onClick(() => {
      this.predictSample(c);
    })
  }

  @Builder
  builtinThumb(b: BuiltinSample) {
    Column({ space: 5 }) {
      if (b.pixel !== undefined) {
        Image(b.pixel!)
          .width(104).height(76)
          .objectFit(ImageFit.Cover)
          .borderRadius(10)
      } else {
        Column({ space: 3 }) {
          Text(b.failed ? '读取失败' : '加载中…')
            .fontSize(9).fontColor(UiTheme.TEXT_MUTED)
        }
        .width(104).height(76)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(UiTheme.SURFACE_HI)
        .borderRadius(10)
      }
      Text(b.label)
        .fontSize(9).fontColor(UiTheme.TEXT_SUB)
        .width(104).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width(104)
    .onClick(() => {
      this.predictBuiltin(b);
    })
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Text('‹')
          .fontSize(26)
          .fontColor(UiTheme.TEXT)
          .width(36)
          .onClick(() => {
            router.back();
          })
        Column({ space: 2 }) {
          Text('植物监控').fontSize(20).fontColor(UiTheme.TEXT).fontWeight(FontWeight.Bold)
          Text('拍照识别生长阶段 · 自动调整补光').fontSize(11).fontColor(UiTheme.TEXT_SUB)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .padding({ left: 14, right: 16, top: 16, bottom: 10 })
      .width('100%')

      Scroll() {
        Column({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.previewPixel !== undefined) {
              Image(this.previewPixel!)
                .width('100%').height(190)
                .objectFit(ImageFit.Cover)
                .borderRadius(14)
            } else if (this.previewUri.length > 0) {
              Image(this.previewUri)
                .width('100%').height(190)
                .objectFit(ImageFit.Cover)
                .borderRadius(14)
            } else {
              Column({ space: 6 }) {
                Text('拍照或选图后自动识别').fontSize(13).fontColor(UiTheme.TEXT_SUB)
                Text('支持拍照 / 相册 / 目录抓拍').fontSize(11).fontColor(UiTheme.TEXT_MUTED)
              }
              .width('100%').height(190)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(UiTheme.SURFACE)
              .borderRadius(14)
              .border({ width: 1, color: UiTheme.BORDER })
            }
            if (this.predicting) {
              Column({ space: 6 }) {
                LoadingProgress().width(40).height(40).color(UiTheme.ORANGE)
                Text('识别中…').fontSize(11).fontColor(UiTheme.TEXT)
              }
              .padding(14)
              .backgroundColor('#CC0B3B36')
              .borderRadius(12)
            }
          }
          .width('100%')

          Row({ space: 8 }) {
            Button('拍照')
              .layoutWeight(1).height(44).fontSize(12)
              .backgroundColor(UiTheme.SURFACE_HI).fontColor(UiTheme.TEXT)
              .enabled(!this.predicting)
              .onClick(() => {
                this.chooseFromCamera();
              })
            Button('从相册选择')
              .layoutWeight(1).height(44).fontSize(12)
              .backgroundColor(UiTheme.SURFACE_HI).fontColor(UiTheme.TEXT)
              .enabled(!this.predicting)
              .onClick(() => {
                this.chooseFromAlbum();
              })
            Button('从目录抓拍')
              .layoutWeight(1).height(44).fontSize(12)
              .backgroundColor(UiTheme.SURFACE_HI).fontColor(UiTheme.CYAN)
              .enabled(!this.predicting)
              .onClick(() => {
                this.chooseFromDir();
              })
          }
          .width('100%')

          Text('目录抓拍目录：' + this.dirPath)
            .fontSize(9).fontColor(UiTheme.TEXT_MUTED)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Column({ space: 8 }) {
            Row() {
              Text('内置样例')
                .fontSize(13).fontColor(UiTheme.TEXT).fontWeight(FontWeight.Medium)
              Blank()
              Text('随包内置 · 点击识别').fontSize(10).fontColor(UiTheme.TEXT_MUTED)
            }
            .width('100%')

            if (this.builtins.length === 0) {
              Text('内置样例加载中…').fontSize(11).fontColor(UiTheme.TEXT_SUB).width('100%')
            } else {
              Scroll() {
                Row({ space: 10 }) {
                  ForEach(this.builtins, (b: BuiltinSample) => {
                    this.builtinThumb(b);
                  }, (b: BuiltinSample) => b.key + '|' + (b.pixel !== undefined ? '1' : '0')
                    + (b.failed ? 'F' : ''))
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }
          }
          .padding(12)
          .width('100%')
          .backgroundColor(UiTheme.SURFACE)
          .borderRadius(14)
          .border({ width: 1, color: UiTheme.BORDER })

          Column({ space: 8 }) {
            Row() {
              Text('服务器样例图')
                .fontSize(13).fontColor(UiTheme.TEXT).fontWeight(FontWeight.Medium)
              Blank()
              if (this.samplesLoading) {
                LoadingProgress().width(16).height(16).color(UiTheme.ORANGE)
              }
              Text('点击直接识别').fontSize(10).fontColor(UiTheme.TEXT_MUTED)
            }
            .width('100%')

            if (this.samplesErr.length > 0) {
              Text(this.samplesErr).fontSize(11).fontColor(UiTheme.WARN).width('100%')
              Text('不影响上方拍照 / 相册 / 目录抓拍')
                .fontSize(10).fontColor(UiTheme.TEXT_MUTED).width('100%')
            } else if (this.samplesLoading && this.samples.length === 0) {
              Text('正在加载样例图…').fontSize(11).fontColor(UiTheme.TEXT_SUB).width('100%')
            } else if (this.samples.length === 0) {
              Text('服务器暂无样例图').fontSize(11).fontColor(UiTheme.TEXT_MUTED).width('100%')
            } else {
              Scroll() {
                Row({ space: 10 }) {
                  ForEach(this.samples, (c: SampleCard) => {
                    this.sampleThumb(c);
                  }, (c: SampleCard) => c.name + '|' + (c.pixel !== undefined ? '1' : '0') + (c.failed ? 'F' : ''))
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }
          }
          .padding(12)
          .width('100%')
          .backgroundColor(UiTheme.SURFACE)
          .borderRadius(14)
          .border({ width: 1, color: UiTheme.BORDER })

          if (this.err.length > 0) {
            Text(this.err)
              .fontSize(12).fontColor(UiTheme.DANGER)
              .width('100%')
              .padding(10)
              .backgroundColor(UiTheme.SURFACE)
              .borderRadius(10)
          }

          if (this.okMsg.length > 0) {
            Text(this.okMsg)
              .fontSize(12).fontColor(UiTheme.SUCCESS)
              .width('100%')
              .padding(10)
              .backgroundColor(UiTheme.SURFACE)
              .borderRadius(10)
          }

          if (this.hasResult) {
            Column({ space: 12 }) {
              Row() {
                Text(this.stageCn)
                  .fontSize(24).fontColor(UiTheme.ORANGE).fontWeight(FontWeight.Bold)
                Text(' · ' + this.pct(this.confidence))
                  .fontSize(13).fontColor(UiTheme.TEXT_SUB)
                Blank()
              }
              .width('100%')

              if (this.prevStageCn.length > 0) {
                Text('上一轮 ' + this.prevStageCn + '  →  本次 ' + this.stageCn)
                  .fontSize(11).fontColor(UiTheme.TEXT_SUB).width('100%')
              } else {
                Text('首次识别，已记录本轮阶段').fontSize(11).fontColor(UiTheme.TEXT_MUTED).width('100%')
              }

              Divider().color(UiTheme.BORDER).strokeWidth(1)

              if (this.hasSuggestion) {
                Column({ space: 8 }) {
                  ChannelRow({ label: '红-1', color: '#FF6B6B', value: this.r1 })
                  ChannelRow({ label: '红-2', color: '#FF6B6B', value: this.r2 })
                  ChannelRow({ label: '蓝-1', color: '#5AA9FF', value: this.b1 })
                  ChannelRow({ label: '蓝-2', color: '#5AA9FF', value: this.b2 })
                  ChannelRow({ label: '白', color: '#E8F6F1', value: this.w })
                }
                .width('100%')

                Text('建议值依据阶段策略，需确认后下发')
                  .fontSize(11).fontColor(UiTheme.TEXT_MUTED).width('100%')
              } else {
                Text('网关未返回补光建议，可重新拍摄').fontSize(11).fontColor(UiTheme.WARN).width('100%')
              }

              Button(this.applying ? '下发中…' : '应用到灯带')
                .width('100%').height(50)
                .fontSize(17).fontWeight(FontWeight.Medium)
                .backgroundColor(this.applying ? UiTheme.ORANGE_DIM : UiTheme.ORANGE)
                .fontColor('#ffffff').borderRadius(10)
                .enabled(this.isAdmin && !this.applying && this.hasSuggestion)
                .onClick(() => {
                  this.applyToLight();
                })

              if (!this.isAdmin) {
                Text('写操作需管理员，请先完成人脸验证')
                  .fontSize(11).fontColor(UiTheme.WARN).width('100%')
              }
            }
            .width('100%')
            .padding(14)
            .backgroundColor(UiTheme.SURFACE)
            .borderRadius(14)
            .border({ width: 1, color: UiTheme.BORDER })
            .shadow({ radius: 10, color: UiTheme.SHADOW, offsetX: 0, offsetY: 4 })
          } else if (!this.predicting && this.err.length === 0) {
            Text('识别失败或置信度过低时，请调整角度重拍')
              .fontSize(11).fontColor(UiTheme.TEXT_MUTED).width('100%')
          }
        }
        .padding({ left: 14, right: 14, top: 4, bottom: 20 })
        .width('100%')
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .linearGradient({
      angle: 165,
      colors: [[UiTheme.BG_TOP, 0.0], [UiTheme.BG_BOTTOM, 1.0]]
    })
  }
}
