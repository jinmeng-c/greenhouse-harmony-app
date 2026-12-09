import { TbDevice } from './TbBeans';
import { TbCtrlSpec } from './TbDeviceMap';

/** 一个遥测通道（一卡一行） */
@Observed
export class TbChannel {
  key: string = '';
  label: string = '';
  unit: string = '';
  value: string = '--';
}

/**
 * 一台设备在界面上的实时状态。
 *
 * 用 @Observed + @ObjectLink 让 5 秒轮询只刷新对应卡片，
 * 不重建卡片数组，滚动位置和滑块状态都不会丢。
 */
@Observed
export class TbDevState {
  id: string = '';
  /** TB 设备 name，匹配与下发都用它 */
  name: string = '';
  /** TB label，仅用于显示 */
  label: string = '';
  /** 'do' 继电器 | 'light' 灯带 | 'read' 只读设备 */
  kind: string = 'read';
  /** 继电器通道号 */
  ch: number = -1;
  /** 灯带通道数 */
  lightCount: number = 0;
  /** 继电器当前开关状态（乐观更新） */
  on: boolean = false;
  /** 正在下发指令 */
  busy: boolean = false;
  /** 最近一次拿到遥测的时间（HH:mm:ss），空表示无数据 */
  updated: string = '';
  hasData: boolean = false;
  /** 只读设备的遥测通道 */
  chs: TbChannel[] = [];
  /** 灯带各通道当前值 0~255 */
  vals: number[] = [];

  static create(d: TbDevice, spec: TbCtrlSpec | undefined): TbDevState {
    const s: TbDevState = new TbDevState();
    s.id = d.id.id;
    s.name = d.name;
    s.label = d.label ?? '';
    if (spec === undefined) {
      s.kind = 'read';
    } else if (spec.method === 'setLight') {
      s.kind = 'light';
      s.lightCount = spec.lights;
      for (let i = 0; i < spec.lights; i++) {
        s.vals.push(0);
      }
    } else {
      s.kind = 'do';
      s.ch = spec.ch;
    }
    return s;
  }

  isActuator(): boolean {
    return this.kind !== 'read';
  }

  /** TB 设备定义变化时同步显示字段（不动遥测状态） */
  syncMeta(d: TbDevice, spec: TbCtrlSpec | undefined): void {
    this.id = d.id.id;
    this.label = d.label ?? '';
    if (spec === undefined) {
      this.kind = 'read';
    } else if (spec.method === 'setLight') {
      if (this.kind !== 'light') {
        this.kind = 'light';
        this.lightCount = spec.lights;
        const vals: number[] = [];
        for (let i = 0; i < spec.lights; i++) {
          vals.push(i < this.vals.length ? this.vals[i] : 0);
        }
        this.vals = vals;
      }
    } else {
      this.kind = 'do';
      this.ch = spec.ch;
    }
  }
}
