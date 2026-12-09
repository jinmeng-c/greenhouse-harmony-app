import router from '@ohos.router';
import common from '@ohos.app.ability.common';
import promptAction from '@ohos.promptAction';
import { TbApi, TbResult } from '../api/TbApi';
import { TbDevice, TbPage, TbTelemetry, TbTsPoint } from '../model/TbBeans';
import { TbDeviceMap } from '../model/TbDeviceMap';
import { TbChannel, TbDevState } from '../model/TbDevState';
import { TbPrefs, TbPrefsData } from '../common/TbPrefs';
import { DemoReset } from '../common/DemoReset';
import { UiTheme } from '../common/theme/UiTheme';

const POLL_MS: number = 5000;

/** 一次设备列表拉取的结果 */
class TbLoadOutcome {
  ok: boolean = false;
  auth: boolean = false;
  error: string = '';
}

interface TbLoginParams {
  msg?: string;
}

/** twoway RPC 回执，字段都可能缺失，缺了按缺省处理，不能崩 */
interface TbRpcInner {
  ch?: number;
  on?: boolean;
  value?: number;
}

interface TbRpcReply {
  ok?: boolean;
  queued?: boolean;
  channel?: number;
  on?: boolean;
  value?: number;
  method?: string;
  result?: TbRpcInner;
}

type TbToggleFn = (st: TbDevState, on: boolean) => void;
type TbLightFn = (st: TbDevState, idx: number, v: number, end: boolean) => void;

/** 执行器卡片：继电器开关 / 灯带滑块 */
@Component
struct TbActCard {
  @ObjectLink st: TbDevState;
  onToggle: TbToggleFn = (st: TbDevState, on: boolean) => {
  };
  onLight: TbLightFn = (st: TbDevState, idx: number, v: number, end: boolean) => {
  };

  build() {
    Column({ space: 8 }) {
      Row() {
        Column({ space: 2 }) {
          Text(TbDeviceMap.actName(this.st.name, this.st.label))
            .fontSize(14).fontColor('#e2e8f0').fontWeight(FontWeight.Medium)
          Text(this.st.name).fontSize(10).fontColor('#64748b')
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        if (this.st.kind === 'do') {
          Row({ space: 6 }) {
            Text(this.st.busy ? '下发中…' : (this.st.on ? '开' : '关'))
              .fontSize(12).fontColor(this.st.on ? '#4ade80' : '#94a3b8')
            Toggle({ type: ToggleType.Switch, isOn: this.st.on })
              .enabled(!this.st.busy)
              .selectedColor(UiTheme.SUCCESS)
              .onChange((v: boolean) => {
                this.onToggle(this.st, v);
              })
          }
        }
      }
      .width('100%')

      if (this.st.kind === 'light') {
        ForEach(TbDeviceMap.lightLabels(), (name: string, idx: number) => {
          Column({ space: 2 }) {
            Row() {
              Text(name).fontSize(12).fontColor('#94a3b8')
              Blank()
              Text(String(Math.round(this.st.vals[idx])))
                .fontSize(12).fontColor(UiTheme.CYAN)
            }
            .width('100%')

            Slider({ value: this.st.vals[idx], min: 0, max: 255, step: 1 })
              .width('100%')
              .enabled(!this.st.busy)
              .selectedColor(UiTheme.SUCCESS)
              .onChange((v: number, mode: SliderChangeMode) => {
                this.onLight(this.st, idx, v, mode === SliderChangeMode.End);
              })
          }
          .width('100%')
        }, (name: string, idx: number) => this.st.name + '|' + name + '|' + idx)
      }

      Row() {
        Text(this.st.updated.length > 0 ? ('更新 ' + this.st.updated) : '暂无遥测数据')
          .fontSize(10).fontColor('#64748b')
        Blank()
        if (this.st.busy) {
          Text('指令下发中').fontSize(10).fontColor('#fbbf24')
        }
      }
      .width('100%')
    }
    .padding(12)
    .width('100%')
    .backgroundColor(UiTheme.SURFACE)
    .borderRadius(10)
  }
}

/** 只读设备卡片：未在 DO_NAMES 登记的设备，只显示遥测 */
@Component
struct TbReadCard {
  @ObjectLink st: TbDevState;

  build() {
    Column({ space: 8 }) {
      Row() {
        Column({ space: 2 }) {
          Text(TbDeviceMap.sensorName(this.st.name, this.st.label))
            .fontSize(14).fontColor('#e2e8f0').fontWeight(FontWeight.Medium)
          Text(this.st.name).fontSize(10).fontColor('#64748b')
        }
        .alignItems(HorizontalAlign.Start)
        Blank()
        Text(this.st.updated.length > 0 ? ('更新 ' + this.st.updated) : '无数据')
          .fontSize(10).fontColor('#64748b')
      }
      .width('100%')

      if (this.st.chs.length === 0) {
        Text('暂无遥测数据').fontSize(12).fontColor('#64748b')
      }

      ForEach(this.st.chs, (c: TbChannel) => {
        Row() {
          Text(c.label).fontSize(12).fontColor('#94a3b8')
          Blank()
          Text(c.value + (c.unit.length > 0 ? ' ' + c.unit : ''))
            .fontSize(14).fontColor(UiTheme.CYAN)
        }
        .width('100%')
      }, (c: TbChannel) => c.key + '=' + c.value)
    }
    .padding(12)
    .width('100%')
    .backgroundColor(UiTheme.SURFACE)
    .borderRadius(10)
  }
}

/**
 * ThingsBoard 实时监控
 *
 * - 设备列表手动刷新：全量分页重拉，按 name 差异增删、顺序跟随 TB
 * - 5 秒轮询只更新每张卡片的遥测（@Observed），不重建列表
 * - 控制只按 name 匹配（TbDeviceMap），label 仅用于显示
 */
@Entry
@Component
struct TbMonitor {
  @State devs: TbDevState[] = [];
  @State err: string = '';
  @State ts: string = '';
  @State ready: boolean = false;
  @State refreshing: boolean = false;
  @State gatewayOk: boolean = false;

  private gatewayId: string = '';
  private timerId: number = -1;
  private polling: boolean = false;
  private leaving: boolean = false;

  async aboutToAppear(): Promise<void> {
    await this.boot();
  }

  aboutToDisappear(): void {
    this.stopPoll();
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  private stopPoll(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private startPoll(): void {
    this.stopPoll();
    this.timerId = setInterval(() => {
      this.tick();
    }, POLL_MS);
  }

  /** 启动：本地 token 有效就直接连，否则去登录页 */
  private async boot(): Promise<void> {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    await TbPrefs.open(ctx);
    // 冷启动后的第一次进入 TB：按演示开关清 token（仅一次，登录后回来不会二次清）
    await DemoReset.onTbEntry(ctx);
    const d: TbPrefsData = await TbPrefs.load();
    if (d.token.length === 0) {
      router.replaceUrl({ url: 'pages/TbLogin' });
      return;
    }
    TbApi.setup(d.url, d.token);
    const o: TbLoadOutcome = await this.loadDevices();
    if (o.auth) {
      this.goLogin('登录已过期，请重新登录');
      return;
    }
    this.ready = true;
    if (!o.ok) {
      this.err = o.error;
      return;
    }
    await this.pullTelemetry();
    this.startPoll();
  }

  /** 401 / token 过期：清凭证并带提示回登录页 */
  private goLogin(msg: string): void {
    if (this.leaving) {
      return;
    }
    this.leaving = true;
    this.stopPoll();
    TbApi.clearAuth();
    TbPrefs.clearToken();
    const p: TbLoginParams = { msg: msg };
    router.replaceUrl({ url: 'pages/TbLogin', params: p });
  }

  private describe(r: TbResult): string {
    if (r.error.length > 0) {
      return r.error;
    }
    return 'HTTP ' + r.code;
  }

  /** 全量分页拉设备，按 name 做差异更新 */
  private async loadDevices(): Promise<TbLoadOutcome> {
    const out: TbLoadOutcome = new TbLoadOutcome();
    const all: TbDevice[] = [];
    let page: number = 0;
    while (page < 10) {
      const r: TbResult = await TbApi.get('/api/tenant/devices?pageSize=100&page=' + page);
      if (r.code === 401) {
        out.auth = true;
        out.error = '登录已过期，请重新登录';
        return out;
      }
      if (r.code !== 200) {
        out.error = this.describe(r);
        return out;
      }
      let body: TbPage;
      try {
        body = JSON.parse(r.body) as TbPage;
      } catch (e) {
        out.error = '设备列表解析失败';
        return out;
      }
      const data: TbDevice[] = body.data ?? [];
      data.forEach((d: TbDevice) => {
        all.push(d);
      });
      if (!(body.hasNext ?? false) || data.length === 0) {
        break;
      }
      page++;
    }
    this.applyDevices(all);
    out.ok = true;
    return out;
  }

  /**
   * 差异更新：同名复用状态对象（保留滑块/开关），新增创建，消失移除；
   * 控制设备在前，只读设备在后，组内保持 TB 返回顺序。
   */
  private applyDevices(list: TbDevice[]): void {
    const old: Map<string, TbDevState> = new Map<string, TbDevState>();
    this.devs.forEach((d: TbDevState) => {
      old.set(d.name, d);
    });

    const acts: TbDevState[] = [];
    const reads: TbDevState[] = [];
    let gw: string = '';
    list.forEach((d: TbDevice) => {
      if (d.name === 'gateway') {
        gw = d.id.id;
        return;
      }
      const spec = TbDeviceMap.ctrl(d.name);
      let st: TbDevState | undefined = old.get(d.name);
      if (st === undefined) {
        st = TbDevState.create(d, spec);
      } else {
        st.syncMeta(d, TbDeviceMap.ctrl(d.name));
      }
      if (st.isActuator()) {
        acts.push(st);
      } else {
        reads.push(st);
      }
    });

    const next: TbDevState[] = [];
    acts.forEach((d: TbDevState) => {
      next.push(d);
    });
    reads.forEach((d: TbDevState) => {
      next.push(d);
    });
    this.devs = next;
    this.gatewayId = gw;
    this.gatewayOk = gw.length > 0;
  }

  /** 5 秒一拍：只刷新遥测，不动卡片结构 */
  private async tick(): Promise<void> {
    if (this.polling || this.refreshing || this.leaving) {
      return;
    }
    await this.pullTelemetry();
  }

  private async pullTelemetry(): Promise<void> {
    if (this.leaving) {
      return;
    }
    this.polling = true;
    let err: string = '';
    for (let i = 0; i < this.devs.length; i++) {
      const r: TbResult = await this.refreshOne(this.devs[i]);
      if (r.code === 401) {
        this.polling = false;
        this.goLogin('登录已过期，请重新登录');
        return;
      }
      if (r.code !== 200 && err.length === 0) {
        err = this.describe(r);
      }
    }
    this.polling = false;
    this.err = err;
    this.ts = TbMonitor.now();
  }

  /** 拉单台遥测并写入卡片状态 */
  private async refreshOne(st: TbDevState): Promise<TbResult> {
    const r: TbResult = await TbApi.get('/api/plugins/telemetry/DEVICE/' + st.id
      + '/values/timeseries?useStrictDataTypes=false');
    if (r.code === 200) {
      this.applyTelemetry(st, r.body);
    }
    return r;
  }

  private async pullDevice(st: TbDevState): Promise<void> {
    const r: TbResult = await this.refreshOne(st);
    if (r.code === 401) {
      this.goLogin('登录已过期，请重新登录');
    }
  }

  private applyTelemetry(st: TbDevState, body: string): void {
    let t: TbTelemetry;
    try {
      t = JSON.parse(body) as TbTelemetry;
    } catch (e) {
      return;
    }
    const keys: string[] = Object.keys(t);
    let maxTs: number = 0;
    keys.forEach((k: string) => {
      const arr: TbTsPoint[] | undefined = t[k];
      if (arr !== undefined && arr.length > 0 && arr[0].ts > maxTs) {
        maxTs = arr[0].ts;
      }
    });

    if (st.kind === 'read') {
      const chs: TbChannel[] = [];
      keys.forEach((k: string) => {
        const c: TbChannel = new TbChannel();
        c.key = k;
        c.label = TbDeviceMap.keyLabel(k);
        c.unit = TbDeviceMap.keyUnit(k);
        const arr: TbTsPoint[] | undefined = t[k];
        if (arr !== undefined && arr.length > 0) {
          c.value = TbMonitor.fmt(arr[0].value);
        }
        chs.push(c);
      });
      st.chs = chs;
      st.hasData = chs.length > 0;
    } else if (st.kind === 'do') {
      const on: boolean | undefined = TbMonitor.pickOn(t, st.name);
      if (on !== undefined) {
        st.on = on;
      }
      st.hasData = keys.length > 0;
    } else {
      const lk: string[] = TbDeviceMap.lightKeys();
      const vals: number[] = [];
      let found: boolean = false;
      for (let i = 0; i < lk.length; i++) {
        let v: number = i < st.vals.length ? st.vals[i] : 0;
        const arr: TbTsPoint[] | undefined = t[lk[i]];
        if (arr !== undefined && arr.length > 0) {
          const n: number = parseInt(String(arr[0].value), 10);
          if (!isNaN(n)) {
            v = Math.max(0, Math.min(255, n));
            found = true;
          }
        }
        vals.push(v);
      }
      if (found) {
        st.vals = vals;
      }
      st.hasData = keys.length > 0;
    }

    st.updated = maxTs > 0 ? TbMonitor.hms(maxTs) : (keys.length > 0 ? TbMonitor.now() : '');
    if (keys.length === 0) {
      st.hasData = false;
    }
  }

  /** 继电器状态：先查设备专用状态键（报警灯），再按设备名/常见开关键兜底 */
  private static pickOn(t: TbTelemetry, name: string): boolean | undefined {
    const mapped: string = TbDeviceMap.stateKey(name);
    const keys: string[] = [];
    if (mapped.length > 0) {
      keys.push(mapped);
    }
    keys.push(name, 'on', 'power', 'state', 'status', 'enable', 'switch');
    for (let i = 0; i < keys.length; i++) {
      const arr: TbTsPoint[] | undefined = t[keys[i]];
      if (arr !== undefined && arr.length > 0) {
        const s: string = String(arr[0].value).trim().toLowerCase();
        if (s === 'true' || s === 'on') {
          return true;
        }
        if (s === 'false' || s === 'off') {
          return false;
        }
        const n: number = parseFloat(s);
        if (!isNaN(n)) {
          return n !== 0;
        }
      }
    }
    return undefined;
  }

  private async manualRefresh(): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    this.err = '';
    const o: TbLoadOutcome = await this.loadDevices();
    if (o.auth) {
      this.refreshing = false;
      this.goLogin('登录已过期，请重新登录');
      return;
    }
    if (!o.ok) {
      this.err = o.error;
      this.refreshing = false;
      return;
    }
    await this.pullTelemetry();
    this.refreshing = false;
    if (this.err.length === 0) {
      this.toast('已同步 ' + this.devs.length + ' 台设备');
    }
  }

  /** 继电器下发：乐观更新，失败回滚 */
  private async toggleDo(st: TbDevState, on: boolean): Promise<void> {
    if (st.busy) {
      return;
    }
    if (this.gatewayId.length === 0) {
      st.on = !on;
      this.toast('设备列表里没有 gateway，无法下发控制');
      return;
    }
    const prev: boolean = st.on;
    st.on = on;
    st.busy = true;
    const body: string = '{"method":"setDO","params":{"channel":' + st.ch
      + ',"on":' + (on ? 'true' : 'false') + '}}';
    const r: TbResult = await TbApi.postRpc('/api/plugins/rpc/twoway/' + this.gatewayId, body);
    st.busy = false;
    if (r.code === 401) {
      st.on = prev;
      this.goLogin('登录已过期，请重新登录');
      return;
    }
    if (r.code !== 200) {
      st.on = prev;
      this.toast('下发失败：' + this.describe(r));
      return;
    }
    const rp: TbRpcReply | undefined = TbMonitor.parseRpc(r.body);
    if (rp === undefined) {
      st.on = prev;
      this.toast('下发失败：网关回执无法解析');
      return;
    }
    if (rp.ok !== true) {
      st.on = prev;
      this.toast('下发失败：设备回执失败（ok=false）');
      return;
    }
    let ch: number = st.ch;
    if (rp.result !== undefined && rp.result.ch !== undefined) {
      ch = rp.result.ch;
    } else if (rp.channel !== undefined) {
      ch = rp.channel;
    }
    let actualOn: boolean = on;
    if (rp.on !== undefined) {
      actualOn = rp.on;
    } else if (rp.result !== undefined && rp.result.on !== undefined) {
      actualOn = rp.result.on;
    }
    st.on = actualOn;
    this.toast('指令已送达（通道 ' + ch + ' ' + (actualOn ? '开' : '关') + '）'
      + (rp.queued === true ? '，已排队' : ''));
    await this.pullDevice(st);
  }

  /** 灯带滑块：松手时下发，失败回滚 */
  private onSlider(st: TbDevState, idx: number, v: number, end: boolean): void {
    if (!end || st.busy) {
      return;
    }
    const prev: number = idx < st.vals.length ? st.vals[idx] : 0;
    const vals: number[] = [];
    for (let i = 0; i < st.vals.length; i++) {
      vals.push(i === idx ? Math.round(v) : st.vals[i]);
    }
    st.vals = vals;
    this.sendLight(st, idx, Math.round(v), prev);
  }

  private async sendLight(st: TbDevState, idx: number, v: number, prev: number): Promise<void> {
    if (this.gatewayId.length === 0) {
      this.setLightVal(st, idx, prev);
      this.toast('设备列表里没有 gateway，无法下发控制');
      return;
    }
    st.busy = true;
    const body: string = '{"method":"setLight","params":{"channel":' + idx + ',"value":' + v + '}}';
    const r: TbResult = await TbApi.postRpc('/api/plugins/rpc/twoway/' + this.gatewayId, body);
    st.busy = false;
    if (r.code === 401) {
      this.setLightVal(st, idx, prev);
      this.goLogin('登录已过期，请重新登录');
      return;
    }
    if (r.code !== 200) {
      this.setLightVal(st, idx, prev);
      this.toast('下发失败：' + this.describe(r));
      return;
    }
    const rp: TbRpcReply | undefined = TbMonitor.parseRpc(r.body);
    if (rp === undefined) {
      this.setLightVal(st, idx, prev);
      this.toast('下发失败：网关回执无法解析');
      return;
    }
    if (rp.ok !== true) {
      this.setLightVal(st, idx, prev);
      this.toast('下发失败：设备回执失败（ok=false）');
      return;
    }
    let got: number = v;
    if (rp.result !== undefined && rp.result.value !== undefined) {
      got = rp.result.value;
    } else if (rp.value !== undefined) {
      got = rp.value;
    }
    this.setLightVal(st, idx, got);
    this.toast('指令已送达（通道 ' + idx + ' 亮度 ' + got + '）'
      + (rp.queued === true ? '，已排队' : ''));
    await this.pullDevice(st);
  }

  private setLightVal(st: TbDevState, idx: number, v: number): void {
    const vals: number[] = [];
    for (let i = 0; i < st.vals.length; i++) {
      vals.push(i === idx ? v : st.vals[i]);
    }
    st.vals = vals;
  }

  /** 解析 twoway 回执；空体或非 JSON 返回 undefined（按失败处理） */
  private static parseRpc(body: string): TbRpcReply | undefined {
    if (body.trim().length === 0) {
      return undefined;
    }
    try {
      return JSON.parse(body) as TbRpcReply;
    } catch (e) {
      return undefined;
    }
  }

  private static fmt(v: string | number): string {
    let n: number = 0;
    if (typeof v === 'number') {
      n = v as number;
    } else {
      n = parseFloat(v as string);
    }
    if (isNaN(n)) {
      return String(v);
    }
    if (Math.abs(n - Math.round(n)) < 0.05) {
      return String(Math.round(n));
    }
    return n.toFixed(1);
  }

  private static pad(n: number): string {
    return n < 10 ? ('0' + n) : String(n);
  }

  private static hms(ms: number): string {
    const d: Date = new Date(ms);
    return TbMonitor.pad(d.getHours()) + ':' + TbMonitor.pad(d.getMinutes())
      + ':' + TbMonitor.pad(d.getSeconds());
  }

  private static now(): string {
    const d: Date = new Date();
    return TbMonitor.pad(d.getHours()) + ':' + TbMonitor.pad(d.getMinutes())
      + ':' + TbMonitor.pad(d.getSeconds());
  }

  private actList(): TbDevState[] {
    const out: TbDevState[] = [];
    this.devs.forEach((d: TbDevState) => {
      if (d.isActuator()) {
        out.push(d);
      }
    });
    return out;
  }

  private readList(): TbDevState[] {
    const out: TbDevState[] = [];
    this.devs.forEach((d: TbDevState) => {
      if (!d.isActuator()) {
        out.push(d);
      }
    });
    return out;
  }

  @Builder
  header() {
    Row({ space: 8 }) {
      Button('返回').height(30).fontSize(12).backgroundColor(UiTheme.SURFACE_HI)
        .onClick(() => {
          router.back();
        })
      Column({ space: 2 }) {
        Text('TB 实时监控').fontSize(15).fontColor('#e2e8f0').fontWeight(FontWeight.Bold)
        Text((this.err.length > 0 ? '部分数据异常' : ('设备 ' + this.devs.length + ' 台'))
          + (this.ts.length > 0 ? (' · ' + this.ts) : ''))
          .fontSize(11).fontColor(this.err.length > 0 ? '#f87171' : '#64748b')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Button(this.refreshing ? '刷新中…' : '刷新')
        .height(30).fontSize(12)
        .backgroundColor(this.refreshing ? UiTheme.SURFACE_HI : UiTheme.ORANGE)
        .enabled(!this.refreshing)
        .onClick(() => {
          this.manualRefresh();
        })
    }
    .padding(12)
    .width('100%')
  }

  @Builder
  errorBar() {
    if (this.err.length > 0) {
      Text(this.err).fontSize(11).fontColor('#f87171').width('100%')
        .padding({ left: 12, right: 12, bottom: 6 })
    }
    if (!this.gatewayOk && this.ready && this.devs.length > 0) {
      Text('未发现 gateway 设备：可以查看数据，但无法下发控制')
        .fontSize(11).fontColor('#fbbf24').width('100%')
        .padding({ left: 12, right: 12, bottom: 6 })
    }
  }

  @Builder
  sectionTitle(text: string, count: number) {
    Row() {
      Text(text).fontSize(12).fontColor('#94a3b8').fontWeight(FontWeight.Medium)
      Blank()
      Text(count + ' 台').fontSize(11).fontColor('#64748b')
    }
    .width('100%')
    .padding({ top: 4, bottom: 2, left: 2 })
  }

  @Builder
  body() {
    Scroll() {
      Column({ space: 10 }) {
        this.sectionTitle('执行器（开关区）', this.actList().length)
        if (this.actList().length === 0) {
          Text('暂无登记的执行器').fontSize(12).fontColor('#64748b').width('100%')
        }
        ForEach(this.actList(), (d: TbDevState) => {
          TbActCard({
            st: d,
            onToggle: (st: TbDevState, on: boolean) => {
              this.toggleDo(st, on);
            },
            onLight: (st: TbDevState, idx: number, v: number, end: boolean) => {
              this.onSlider(st, idx, v, end);
            }
          })
        }, (d: TbDevState) => d.name)

        this.sectionTitle('只读设备', this.readList().length)
        if (this.readList().length === 0) {
          Text('暂无只读设备').fontSize(12).fontColor('#64748b').width('100%')
        }
        ForEach(this.readList(), (d: TbDevState) => {
          TbReadCard({ st: d })
        }, (d: TbDevState) => d.name)
      }
      .padding(12)
      .width('100%')
    }
    .layoutWeight(1)
    .width('100%')
  }

  build() {
    Column() {
      this.header()
      this.errorBar()
      if (this.ready) {
        this.body()
      } else {
        Column({ space: 8 }) {
          LoadingProgress().width(36).height(36).color(UiTheme.ORANGE)
          Text('正在连接 ThingsBoard…').fontSize(12).fontColor('#94a3b8')
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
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
