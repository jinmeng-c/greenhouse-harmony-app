import promptAction from '@ohos.promptAction';
import router from '@ohos.router';
import common from '@ohos.app.ability.common';
import { AdminStatus, IotGatewayAPI } from '../api/IotGatewayAPI';
import { CommonConstants } from '../common/constant/CommonConstants';
import { DemoReset } from '../common/DemoReset';
import { UiTheme } from '../common/theme/UiTheme';
import { DoItem, SensorCard, SensorValue, TcpCoilState } from '../model/Beans';

PersistentStorage.persistProp('gatewayUrl', CommonConstants.DEFAULT_BASE_URL);

/**
 * 物联网智能网关（HarmonyOS 6.1.0 / API 23）
 *
 * 阶段 1：登录 + 状态轮询 + 串口控制器开关 + TCP 线圈开关。
 * 网关地址可在登录页修改（持久化到 Preferences）。
 */
@Entry
@Component
struct Index {
  @StorageLink('gatewayUrl') gatewayUrl: string = CommonConstants.DEFAULT_BASE_URL;
  @StorageLink('gwIsAdmin') isAdmin: boolean = false;
  @StorageLink('gwAdminName') adminName: string = '';
  @State showUrl: boolean = false;
  @State logged: boolean = false;
  @State user: string = '';
  @State pwd: string = '';
  @State sensors: SensorCard[] = [];
  @State dos: DoItem[] = [];
  @State tcpList: TcpCoilState[] = [];
  @State ts: string = '';
  @State online: boolean = false;
  @State err: string = '';
  @State busy: boolean = false;
  @State curTab: number = 0;
  @State uptime: string = '00:00:00';
  @State dotOn: boolean = true;
  private timerId: number = -1;
  private bootAt: number = 0;

  aboutToAppear(): void {
    // 从人脸页返回时管理员已生效，直接进主界面并开始轮询
    if (this.isAdmin) {
      this.logged = true;
      this.startPoll();
    }
  }

  aboutToDisappear(): void {
    this.stopPoll();
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  /** 首页「清除缓存」：先确认，再统一走 DemoReset（与冷启动清理同一套函数） */
  private confirmClearCache(): void {
    AlertDialog.show({
      title: '清除缓存',
      message: '将清除：\n· TB 登录 token（保留平台地址与上次账号）\n· 植物监控缩略图缓存\n· 网关管理员验证状态\n\n网关登录态不受影响，无需重输密码；清完后可点「云端」查看完整的 TB 登录流程。',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '确认清除',
        fontColor: UiTheme.DANGER,
        action: () => {
          this.doClearCache();
        }
      }
    });
  }

  private async doClearCache(): Promise<void> {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    await DemoReset.clearAll(ctx);
    this.isAdmin = false;
    this.adminName = '';
    this.toast('已清除 TB 登录态与缩略图缓存');
    AlertDialog.show({
      title: '已清除',
      message: '已清除：TB 登录态、缩略图缓存；管理员状态已重置，需重新人脸验证。\n\n下一步可点「云端」查看完整的 TB 登录流程。',
      autoCancel: true,
      confirm: {
        value: '知道了',
        action: () => {
        }
      }
    });
  }

  private async doLogin(): Promise<void> {
    if (this.busy) {
      return;
    }
    if (this.gatewayUrl.trim().length === 0) {
      this.toast('请填写网关地址');
      return;
    }
    this.busy = true;
    const error: string = await IotGatewayAPI.login(this.gatewayUrl, this.user, this.pwd);
    this.busy = false;
    if (error.length > 0) {
      if (error.indexOf('账号或密码') >= 0) {
        this.err = '网关账号或密码错误（默认 admin / greenhouse123）';
      } else if (error.indexOf('HTTP') >= 0) {
        this.err = '网关连接失败：' + error + '，请长按标题检查网关地址';
      } else {
        this.err = '网关连接失败：' + error;
      }
      return;
    }
    this.err = '';
    this.isAdmin = false;
    this.adminName = '';
    // 网关登录只是 pending，必须过人脸才能进主界面
    router.replaceUrl({ url: 'pages/FaceVerify' });
  }

  /** 进入人脸验证页（未通过时从主界面补验证） */
  private goFaceVerify(): void {
    router.replaceUrl({ url: 'pages/FaceVerify' });
  }

  private startPoll(): void {
    this.stopPoll();
    if (this.bootAt === 0) {
      this.bootAt = Date.now();
    }
    this.load();
    this.timerId = setInterval(() => {
      this.load();
    }, CommonConstants.POLL_MS);
  }

  /** 本次会话运行时长 HH:MM:SS */
  private fmtUptime(ms: number): string {
    const total: number = Math.floor(ms / 1000);
    const h: number = Math.floor(total / 3600);
    const m: number = Math.floor((total % 3600) / 60);
    const s: number = total % 60;
    return Index.pad2(h) + ':' + Index.pad2(m) + ':' + Index.pad2(s);
  }

  private static pad2(n: number): string {
    return n < 10 ? ('0' + n) : n.toString();
  }

  /** 传感器功能色：温湿度青、氮磷钾黄绿、CO₂紫蓝、光照橙 */
  private sensorColor(s: SensorCard): string {
    const t: string = (s.key + ' ' + s.name).toLowerCase();
    if (t.indexOf('npk') >= 0 || t.indexOf('氮') >= 0 || t.indexOf('磷') >= 0
      || t.indexOf('钾') >= 0) {
      return UiTheme.YELLOW_GREEN;
    }
    if (t.indexOf('co2') >= 0 || t.indexOf('co₂') >= 0 || t.indexOf('二氧化碳') >= 0) {
      return UiTheme.PURPLE;
    }
    if (t.indexOf('light') >= 0 || t.indexOf('lux') >= 0 || t.indexOf('光照') >= 0) {
      return UiTheme.LIGHT;
    }
    return UiTheme.CYAN;
  }

  /** 卡片标题：优先网关给的中文名，英文 key 时映射成中文 */
  private sensorTitle(s: SensorCard): string {
    const k: string = s.key.toLowerCase();
    if (k === 'temperature') {
      return '温度';
    }
    if (k === 'humidity') {
      return '湿度';
    }
    if (k === 'npk') {
      return '土壤氮磷钾';
    }
    if (k === 'co2' || k === 'co₂') {
      return '二氧化碳';
    }
    if (k === 'light') {
      return '光照';
    }
    return s.name.length > 0 ? s.name : s.key;
  }

  private sensorGlyph(s: SensorCard): string {
    const t: string = (s.key + ' ' + s.name).toLowerCase();
    if (t.indexOf('npk') >= 0 || t.indexOf('氮') >= 0) {
      return '土';
    }
    if (t.indexOf('co2') >= 0 || t.indexOf('co₂') >= 0 || t.indexOf('碳') >= 0) {
      return '气';
    }
    if (t.indexOf('light') >= 0 || t.indexOf('光照') >= 0) {
      return '光';
    }
    return '温';
  }

  private num(v: number): string {
    return Number.isInteger(v) ? v.toString() : v.toFixed(1);
  }

  /** 多通道卡里的通道中文名，避免 humidity/temperature 之类的英文 */
  private chName(v: SensorValue): string {
    const c: string = v.ch.toLowerCase();
    if (c === 'humidity' || c === 'hum') {
      return '湿度';
    }
    if (c === 'temperature' || c === 'temp') {
      return '温度';
    }
    if (c === 'n') {
      return '氮 (N)';
    }
    if (c === 'p') {
      return '磷 (P)';
    }
    if (c === 'k') {
      return '钾 (K)';
    }
    if (c === 'light') {
      return '光照';
    }
    if (c === 'co2' || c === 'co₂') {
      return '浓度';
    }
    return v.ch;
  }

  private adminInitial(): string {
    if (this.isAdmin && this.adminName.length > 0) {
      return this.adminName.substring(0, 1);
    }
    return this.isAdmin ? '管' : '访';
  }

  private stopPoll(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private async load(): Promise<void> {
    const s = await IotGatewayAPI.status();
    if (s === undefined) {
      const detail: string = IotGatewayAPI.lastStatusError;
      if (detail.indexOf('登录状态失效') >= 0) {
        // 会话没了就不要继续显示管理员
        this.isAdmin = false;
        this.adminName = '';
      }
      this.err = '状态读取失败：' + (detail.length > 0 ? detail
        : '检查网关地址、登录状态或服务是否启动');
      return;
    }
    // 权限以服务端 role 为准：admin 有有效期，到期后本地标志必须跟着降级
    await this.syncAdmin();
    this.err = '';
    this.ts = s.ts;
    this.online = s.online;
    this.sensors = s.sensors ?? [];
    this.dos = s.do ?? [];
    const list: TcpCoilState[] = [];
    const map: Record<string, TcpCoilState> = s.tcp_do ?? {};
    Object.keys(map).forEach((k: string) => {
      list.push(map[k]);
    });
    this.tcpList = list;
    this.dotOn = !this.dotOn;
    if (this.bootAt > 0) {
      this.uptime = this.fmtUptime(Date.now() - this.bootAt);
    }
  }

  /** 用服务端 role 覆盖本地管理员状态，避免「显示管理员但写操作被 403 拦」 */
  private async syncAdmin(): Promise<void> {
    const a: AdminStatus = await IotGatewayAPI.adminStatus();
    if (!a.ok) {
      return; // 查询失败（网络抖动等）保持现状，不误降权
    }
    if (a.role === 'admin') {
      this.isAdmin = true;
      if (a.faceName.length > 0) {
        this.adminName = a.faceName;
      } else if (this.adminName.length === 0) {
        this.adminName = '已认证';
      }
    } else {
      this.isAdmin = false;
      this.adminName = '';
    }
  }

  /** 写操作被服务端判定需要人脸验证：立即降为只读，避免界面继续显示管理员 */
  private onWriteDenied(): void {
    if (!IotGatewayAPI.lastNeedFace) {
      return;
    }
    this.isAdmin = false;
    this.adminName = '';
    this.load();
  }

  private async toggleDo(item: DoItem, on: boolean): Promise<void> {
    if (item.on === on) {
      return; // 节点重建时 Toggle 会回调一次，值没变就忽略，避免误下发
    }
    if (!this.isAdmin) {
      this.toast('请先完成人脸验证');
      this.load();
      return;
    }
    const error: string = await IotGatewayAPI.setDo(item.ch, on);
    if (error.length > 0) {
      this.toast(error);
      this.onWriteDenied();
      return;
    }
    this.load();
  }

  private async setAll(on: boolean): Promise<void> {
    if (!this.isAdmin) {
      this.toast('请先完成人脸验证');
      return;
    }
    const error: string = await IotGatewayAPI.setAll(on);
    if (error.length > 0) {
      this.toast(error);
      this.onWriteDenied();
      return;
    }
    this.load();
  }

  private async toggleTcp(device: string, item: DoItem, on: boolean): Promise<void> {
    if (item.on === on) {
      return;
    }
    if (!this.isAdmin) {
      this.toast('请先完成人脸验证');
      this.load();
      return;
    }
    const error: string = await IotGatewayAPI.tcpCoil(device, item.ch, on);
    if (error.length > 0) {
      this.toast(error);
      this.onWriteDenied();
      return;
    }
    this.load();
  }

  @Builder
  loginView() {
    Column() {
      Column({ space: 14 }) {
        Text('物联网智慧网关')
          .fontSize(28)
          .fontColor(UiTheme.TEXT)
          .fontWeight(FontWeight.Bold)
          .gesture(
            LongPressGesture({ repeat: false })
              .onAction(() => {
                this.showUrl = !this.showUrl;
              })
          )
        Text('温室环境监控 · HarmonyOS 客户端')
          .fontSize(13)
          .fontColor(UiTheme.TEXT_SUB)

        if (this.showUrl) {
          Column({ space: 8 }) {
            Text('网关地址').fontSize(12).fontColor(UiTheme.TEXT_SUB).width('100%')
            TextInput({ text: this.gatewayUrl, placeholder: CommonConstants.DEFAULT_BASE_URL })
              .height(44)
              .backgroundColor(UiTheme.BG)
              .fontColor(UiTheme.TEXT)
              .borderRadius(10)
              .onChange((v: string) => {
                this.gatewayUrl = v;
              })
            Row() {
              Text('模拟器用 10.0.2.2:8000，真机填电脑局域网 IP')
                .fontSize(11)
                .fontColor(UiTheme.TEXT_MUTED)
                .layoutWeight(1)
              Text('恢复默认')
                .fontSize(12)
                .fontColor(UiTheme.BLUE)
                .onClick(() => {
                  this.gatewayUrl = CommonConstants.DEFAULT_BASE_URL;
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(UiTheme.SURFACE)
          .borderRadius(12)
        } else {
          Text('长按标题可修改网关地址')
            .fontSize(11)
            .fontColor(UiTheme.TEXT_MUTED)
        }

        TextInput({ text: this.user, placeholder: '网关账号' })
          .height(48)
          .backgroundColor(UiTheme.BG)
          .fontColor(UiTheme.TEXT)
          .borderRadius(10)
          .border({ width: 1, color: UiTheme.BORDER })
          .onChange((v: string) => {
            this.user = v;
          })
        TextInput({ text: this.pwd, placeholder: '网关密码' })
          .height(48)
          .type(InputType.Password)
          .backgroundColor(UiTheme.BG)
          .fontColor(UiTheme.TEXT)
          .borderRadius(10)
          .border({ width: 1, color: UiTheme.BORDER })
          .onChange((v: string) => {
            this.pwd = v;
          })

        if (this.err.length > 0) {
          Text(this.err).fontSize(12).fontColor(UiTheme.DANGER).width('100%')
        }

        Button(this.busy ? '登录中…' : '登 录')
          .width('100%')
          .height(52)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .backgroundColor(this.busy ? UiTheme.ORANGE_DIM : UiTheme.ORANGE)
          .fontColor('#ffffff')
          .borderRadius(10)
          .enabled(!this.busy)
          .onClick(() => {
            this.doLogin();
          })

        Text('登录后需通过人脸验证才能操作开关；TB 账号在主界面「TB 云端」入口')
          .fontSize(11)
          .fontColor(UiTheme.TEXT_MUTED)
          .textAlign(TextAlign.Center)
          .width('100%')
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
  }

  /** ForEach 的 key 必须带上数值，否则节点被复用、界面不刷新 */
  private sensorKey(s: SensorCard): string {
    let k: string = s.key;
    s.values.forEach((v: SensorValue) => {
      k += '|' + v.ch + '=' + v.value;
    });
    return k;
  }

  private tcpKey(dev: TcpCoilState): string {
    let k: string = dev.device + '|' + (dev.ok ? '1' : '0') + '|' + dev.ms;
    dev.chs.forEach((c: DoItem) => {
      k += '|' + c.ch + '=' + (c.on ? '1' : '0');
    });
    return k;
  }

  @Builder
  sensorCard(s: SensorCard) {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.sensorGlyph(s))
          .fontSize(12)
          .fontColor(this.sensorColor(s))
          .width(24)
          .height(24)
          .textAlign(TextAlign.Center)
          .backgroundColor(UiTheme.SURFACE_HI)
          .borderRadius(7)
        Text(this.sensorTitle(s))
          .fontSize(13)
          .fontColor(UiTheme.TEXT)
          .fontWeight(FontWeight.Medium)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')

      if (s.values.length === 0) {
        Text('--').fontSize(26).fontColor(UiTheme.TEXT_MUTED).fontWeight(FontWeight.Bold)
      } else if (s.values.length === 1) {
        Row({ space: 4 }) {
          Text(this.num(s.values[0].value))
            .fontSize(27)
            .fontColor(this.sensorColor(s))
            .fontWeight(FontWeight.Bold)
          Text(s.values[0].unit)
            .fontSize(11)
            .fontColor(UiTheme.TEXT_SUB)
            .margin({ bottom: 4 })
        }
        .alignItems(VerticalAlign.Bottom)
        .width('100%')
      } else {
        Column({ space: 6 }) {
          ForEach(s.values, (v: SensorValue) => {
            Row() {
              Text(this.chName(v)).fontSize(11).fontColor(UiTheme.TEXT_SUB)
              Blank()
              Text(this.num(v.value))
                .fontSize(20)
                .fontColor(this.sensorColor(s))
                .fontWeight(FontWeight.Bold)
              Text(v.unit).fontSize(10).fontColor(UiTheme.TEXT_SUB).margin({ bottom: 2 })
            }
            .alignItems(VerticalAlign.Bottom)
            .width('100%')
          }, (v: SensorValue) => v.ch + '=' + v.value)
        }
        .width('100%')
      }
    }
    .padding(12)
    .width('100%')
    .backgroundColor(UiTheme.SURFACE)
    .borderRadius(14)
    .border({ width: { left: 4 }, color: { left: this.sensorColor(s) } })
    .shadow({ radius: 10, color: UiTheme.SHADOW, offsetX: 0, offsetY: 4 })
  }

  @Builder
  sensorTab() {
    Column({ space: 10 }) {
      Row() {
        Text('环境数据').fontSize(14).fontColor(UiTheme.TEXT).fontWeight(FontWeight.Medium)
        Blank()
        Text('实时更新').fontSize(11).fontColor(UiTheme.TEXT_MUTED)
      }
      .width('100%')

      Grid() {
        ForEach(this.sensors, (s: SensorCard) => {
          GridItem() {
            this.sensorCard(s);
          }
        }, (s: SensorCard) => this.sensorKey(s))
      }
      .columnsTemplate('1fr 1fr')
      .columnsGap(10)
      .rowsGap(10)
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .padding({ left: 14, right: 14, top: 8 })
    .layoutWeight(1)
  }

  @Builder
  actuatorTab() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Button('全部开启')
          .layoutWeight(1).height(36).fontSize(12)
          .backgroundColor(UiTheme.SUCCESS)
          .fontColor('#082F2B')
          .borderRadius(18)
          .enabled(this.isAdmin)
          .onClick(() => {
            this.setAll(true);
          })
        Button('全部关闭')
          .layoutWeight(1).height(36).fontSize(12)
          .backgroundColor(UiTheme.SURFACE_HI)
          .fontColor(UiTheme.TEXT)
          .borderRadius(18)
          .border({ width: 1, color: UiTheme.BORDER })
          .enabled(this.isAdmin)
          .onClick(() => {
            this.setAll(false);
          })
      }
      .width('100%')

      Grid() {
        ForEach(this.dos, (d: DoItem) => {
          GridItem() {
            Column({ space: 8 }) {
              Text(d.name)
                .fontSize(13)
                .fontColor(UiTheme.TEXT)
                .fontWeight(FontWeight.Medium)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('通道 DO' + d.ch).fontSize(11).fontColor(UiTheme.TEXT_MUTED)
              Row() {
                Text(d.on ? '运行中' : '已关闭')
                  .fontSize(11)
                  .fontColor(d.on ? UiTheme.SUCCESS : UiTheme.TEXT_MUTED)
                Blank()
                Toggle({ type: ToggleType.Switch, isOn: d.on })
                  .selectedColor(UiTheme.SUCCESS)
                  .switchPointColor('#FFFFFF')
                  .enabled(this.isAdmin)
                  .onChange((v: boolean) => {
                    this.toggleDo(d, v);
                  })
              }
              .width('100%')
            }
            .padding(12)
            .width('100%')
            .backgroundColor(UiTheme.SURFACE)
            .borderRadius(14)
            .border({ width: 1, color: UiTheme.BORDER })
            .shadow({ radius: 10, color: UiTheme.SHADOW, offsetX: 0, offsetY: 4 })
          }
        }, (d: DoItem) => 'do' + d.ch + '=' + (d.on ? '1' : '0'))
      }
      .columnsTemplate('1fr 1fr')
      .columnsGap(10)
      .rowsGap(10)
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .padding({ left: 14, right: 14, top: 8 })
    .layoutWeight(1)
  }

  @Builder
  tcpTab() {
    Scroll() {
      Column({ space: 12 }) {
        if (this.tcpList.length === 0) {
          Text('配置里还没有 TCP 线圈设备').fontSize(12).fontColor(UiTheme.TEXT_MUTED)
        }
        ForEach(this.tcpList, (dev: TcpCoilState) => {
          Column({ space: 8 }) {
            Row() {
              Text(dev.device)
                .fontSize(15).fontColor(UiTheme.TEXT).fontWeight(FontWeight.Medium)
              Blank()
              Text(dev.ok ? ('在线 ' + dev.ms + 'ms') : ('离线：' + dev.error))
                .fontSize(11)
                .fontColor(dev.ok ? UiTheme.SUCCESS : UiTheme.DANGER)
            }
            .width('100%')

            Divider().color(UiTheme.BORDER).strokeWidth(1)

            ForEach(dev.chs, (d: DoItem) => {
              Row() {
                Column({ space: 2 }) {
                  Text(d.name).fontSize(13).fontColor(UiTheme.TEXT)
                  Text('通道 DO' + d.ch).fontSize(11).fontColor(UiTheme.TEXT_MUTED)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Text(d.on ? '开' : '关')
                  .fontSize(11)
                  .fontColor(d.on ? UiTheme.SUCCESS : UiTheme.TEXT_MUTED)
                  .margin({ right: 6 })
                Toggle({ type: ToggleType.Switch, isOn: d.on })
                  .selectedColor(UiTheme.SUCCESS)
                  .switchPointColor('#FFFFFF')
                  .enabled(this.isAdmin)
                  .onChange((v: boolean) => {
                    this.toggleTcp(dev.device, d, v);
                  })
              }
              .width('100%')
              .padding({ top: 4, bottom: 4 })
            }, (d: DoItem) => dev.device + '-' + d.ch + '=' + (d.on ? '1' : '0'))
          }
          .padding(14)
          .width('100%')
          .backgroundColor(UiTheme.SURFACE)
          .borderRadius(14)
          .border({ width: 1, color: UiTheme.BORDER })
          .shadow({ radius: 10, color: UiTheme.SHADOW, offsetX: 0, offsetY: 4 })
        }, (dev: TcpCoilState) => this.tcpKey(dev))
      }
      .padding({ left: 14, right: 14, top: 8, bottom: 12 })
      .width('100%')
    }
    .layoutWeight(1)
    .scrollBar(BarState.Off)
  }

  @Builder
  headerView() {
    Column({ space: 10 }) {
      Row() {
        Column({ space: 6 }) {
          Text('物联网智慧网关')
            .fontSize(23)
            .fontColor(UiTheme.TEXT)
            .fontWeight(FontWeight.Bold)
          Row({ space: 6 }) {
            Circle()
              .width(8)
              .height(8)
              .fill(this.online ? UiTheme.SUCCESS : UiTheme.DANGER)
              .opacity(this.online && !this.dotOn ? 0.3 : 1)
            Text(this.online ? '在线' : '离线')
              .fontSize(12)
              .fontColor(this.online ? UiTheme.SUCCESS : UiTheme.DANGER)
            Text('· 运行 ' + this.uptime).fontSize(12).fontColor(UiTheme.TEXT_SUB)
            Text('· ' + (this.isAdmin ? ('管理员 ' + (this.adminName.length > 0 ? this.adminName : '已认证')) : '只读'))
              .fontSize(12)
              .fontColor(this.isAdmin ? UiTheme.ORANGE : UiTheme.WARN)
          }

          Text('清除缓存')
            .fontSize(10)
            .fontColor(UiTheme.TEXT_MUTED)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor(UiTheme.SURFACE)
            .borderRadius(9)
            .border({ width: 1, color: UiTheme.BORDER })
            .onClick(() => {
              this.confirmClearCache();
            })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Stack() {
          Circle().width(46).height(46).fill(this.isAdmin ? UiTheme.ORANGE : UiTheme.SURFACE_HI)
          Text(this.adminInitial())
            .fontSize(18)
            .fontColor(this.isAdmin ? '#1B1206' : UiTheme.TEXT_SUB)
            .fontWeight(FontWeight.Bold)
        }
      }
      .width('100%')

      if (this.err.length > 0) {
        Text(this.err).fontSize(11).fontColor(UiTheme.DANGER).width('100%')
      }
    }
    .padding({ left: 18, right: 18, top: 22, bottom: 26 })
    .width('100%')
  }

  @Builder
  quickActions() {
    Row({ space: 4 }) {
      Row({ space: 5 }) {
        Text('验')
          .fontSize(10).fontColor('#1B1206')
          .width(18).height(18).textAlign(TextAlign.Center)
          .backgroundColor(UiTheme.ORANGE).borderRadius(9)
        Text('验证').fontSize(10).fontColor(UiTheme.TEXT)
      }
      .layoutWeight(1).height(38)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(UiTheme.SURFACE_HI)
      .borderRadius(19)
      .border({ width: 1, color: UiTheme.BORDER })
      .onClick(() => {
        this.goFaceVerify();
      })

      if (this.isAdmin) {
        Row({ space: 5 }) {
          Text('录')
            .fontSize(10).fontColor('#082F2B')
            .width(18).height(18).textAlign(TextAlign.Center)
            .backgroundColor(UiTheme.CYAN).borderRadius(9)
          Text('录入').fontSize(10).fontColor(UiTheme.TEXT)
        }
        .layoutWeight(1).height(38)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(UiTheme.SURFACE_HI)
        .borderRadius(19)
        .border({ width: 1, color: UiTheme.BORDER })
        .onClick(() => {
          router.pushUrl({ url: 'pages/FaceEnroll' });
        })
      }

      Row({ space: 5 }) {
        Text('植')
          .fontSize(10).fontColor('#0B3B36')
          .width(18).height(18).textAlign(TextAlign.Center)
          .backgroundColor(UiTheme.YELLOW_GREEN).borderRadius(9)
        Text('植物').fontSize(10).fontColor(UiTheme.TEXT)
      }
      .layoutWeight(1).height(38)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(UiTheme.SURFACE_HI)
      .borderRadius(19)
      .border({ width: 1, color: UiTheme.BORDER })
      .onClick(() => {
        router.pushUrl({ url: 'pages/PlantMonitor' });
      })

      Row({ space: 5 }) {
        Text('视')
          .fontSize(10).fontColor('#0B3B36')
          .width(18).height(18).textAlign(TextAlign.Center)
          .backgroundColor(UiTheme.BLUE_SOFT).borderRadius(9)
        Text('视频').fontSize(10).fontColor(UiTheme.TEXT)
      }
      .layoutWeight(1).height(38)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(UiTheme.SURFACE_HI)
      .borderRadius(19)
      .border({ width: 1, color: UiTheme.BORDER })
      .onClick(() => {
        router.pushUrl({ url: 'pages/MediaMonitor' });
      })

      Row({ space: 5 }) {
        Text('云')
          .fontSize(10).fontColor(UiTheme.PURPLE)
          .width(18).height(18).textAlign(TextAlign.Center)
          .backgroundColor(UiTheme.SURFACE).borderRadius(9)
        Text('云端').fontSize(10).fontColor(UiTheme.TEXT)
      }
      .layoutWeight(1).height(38)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(UiTheme.SURFACE_HI)
      .borderRadius(19)
      .border({ width: 1, color: UiTheme.BORDER })
      .onClick(() => {
        router.pushUrl({ url: 'pages/TbMonitor' });
      })

      Row({ space: 5 }) {
        Text('刷')
          .fontSize(10).fontColor(UiTheme.TEXT)
          .width(18).height(18).textAlign(TextAlign.Center)
          .backgroundColor(UiTheme.SURFACE).borderRadius(9)
        Text('刷新').fontSize(10).fontColor(UiTheme.TEXT)
      }
      .layoutWeight(1).height(38)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(UiTheme.SURFACE_HI)
      .borderRadius(19)
      .border({ width: 1, color: UiTheme.BORDER })
      .onClick(() => {
        this.load();
      })

      Row({ space: 5 }) {
        Text('退')
          .fontSize(10).fontColor(UiTheme.TEXT_SUB)
          .width(18).height(18).textAlign(TextAlign.Center)
          .backgroundColor(UiTheme.SURFACE).borderRadius(9)
        Text('退出').fontSize(10).fontColor(UiTheme.TEXT)
      }
      .layoutWeight(1).height(38)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(UiTheme.SURFACE_HI)
      .borderRadius(19)
      .border({ width: 1, color: UiTheme.BORDER })
      .onClick(() => {
        this.stopPoll();
        this.isAdmin = false;
        this.adminName = '';
        this.logged = false;
      })
    }
    .padding({ left: 14, right: 14 })
    .margin({ top: -18 })
    .width('100%')
  }

  @Builder
  tabBarItem(i: number, glyph: string, label: string) {
    Column({ space: 3 }) {
      Column()
        .width(i === this.curTab ? 22 : 0)
        .height(3)
        .borderRadius(2)
        .backgroundColor(i === this.curTab ? UiTheme.ORANGE : '#00000000')
      Text(glyph)
        .fontSize(16)
        .fontColor(i === this.curTab ? UiTheme.ORANGE : UiTheme.TEXT_SUB)
      Text(label)
        .fontSize(10)
        .fontColor(i === this.curTab ? UiTheme.ORANGE : UiTheme.TEXT_SUB)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  mainView() {
    Column() {
      this.headerView()
      this.quickActions()

      if (!this.isAdmin) {
        Text('请先完成人脸验证，开关与滑块暂不可用')
          .fontSize(11)
          .fontColor(UiTheme.WARN)
          .padding({ left: 16, top: 8 })
          .width('100%')
      }

      Tabs({ barPosition: BarPosition.End, index: this.curTab }) {
        TabContent() {
          this.sensorTab();
        }.tabBar(this.tabBarItem(0, '◉', '传感器'))

        TabContent() {
          this.actuatorTab();
        }.tabBar(this.tabBarItem(1, '⏻', '执行器'))

        TabContent() {
          this.tcpTab();
        }.tabBar(this.tabBarItem(2, '⇄', 'TCP'))
      }
      .layoutWeight(1)
      .barHeight(64)
      .barMode(BarMode.Fixed)
      .barBackgroundColor(UiTheme.BAR)
      .divider({ strokeWidth: 1, color: UiTheme.BORDER, startMargin: 16, endMargin: 16 })
      .onChange((i: number) => {
        this.curTab = i;
      })
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Column() {
      if (this.logged) {
        this.mainView();
      } else {
        this.loginView();
      }
    }
    .width('100%')
    .height('100%')
    .linearGradient({
      angle: 165,
      colors: [[UiTheme.BG_TOP, 0.0], [UiTheme.BG_BOTTOM, 1.0]]
    })
  }
}
