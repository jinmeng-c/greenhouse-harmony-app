/**
 * TB 设备 ↔ 网关执行器的映射（照搬网页网关 config.yaml 的逻辑）
 *
 * 控制器 8 路继电器（gateway 设备下，通道固定）：
 *   0 氮报警灯 n_alarm   1 磷报警灯 p_alarm   2 钾报警灯 k_alarm
 *   3 水肥一体机          4 二氧化碳钢瓶       5 风扇
 *   6 温湿度报警灯        7 门锁
 * 补光灯 light_strip：5 通道，RPC 用 setLight {channel, value}
 */

export class TbCtrlSpec {
  method: string = '';
  /** 继电器通道号；-1 表示不是继电器 */
  ch: number = -1;
  /** 灯带通道数；0 表示不是灯带 */
  lights: number = 0;
}

const DO_NAMES: string[] = ['alarm_light1', 'alarm_light2', 'alarm_light3', 'fertilizer',
  'cylinder_co2', 'fan', 'alarm_light4', 'door_lock'];
const DO_CH: number[] = [0, 1, 2, 3, 4, 5, 6, 7];
const DO_LABEL: string[] = ['氮报警灯', '磷报警灯', '钾报警灯', '水肥一体机',
  '二氧化碳钢瓶', '风扇', '温湿度报警灯', '门锁'];

const LIGHT_KEYS: string[] = ['red1', 'red2', 'blue1', 'blue2', 'white'];
const LIGHT_LABELS: string[] = ['红-1', '红-2', '蓝-1', '蓝-2', '白'];

const SENSOR_NAME: string[] = ['soil_th', 'NPK', 'cylinder_co2', 'light'];
const SENSOR_CN: string[] = ['土壤温湿度', '土壤氮磷钾', '二氧化碳', '光照'];

/** 报警灯设备名 → 新站实际上报的状态遥测键（已用 /values/timeseries 核对） */
const DO_STATE_DEVICE: string[] = ['alarm_light1', 'alarm_light2', 'alarm_light3', 'alarm_light4'];
const DO_STATE_KEY: string[] = ['n_alarm', 'p_alarm', 'k_alarm', 'th_alarm'];

const KEY_CN: string[] = ['temperature', 'humidity', 'N', 'P', 'K', 'co2', 'light',
  'door_lock', 'fan', 'fertilizer', 'n_alarm', 'p_alarm', 'k_alarm', 'th_alarm',
  'red1', 'red2', 'blue1', 'blue2', 'white', 'white1', 'enable', 'probe',
  'soil_th_temperature', 'soil_th_humidity', 'device6_light'];
const KEY_LABEL: string[] = ['温度', '湿度', '氮 (N)', '磷 (P)', '钾 (K)', 'CO₂ 浓度', '光照',
  '门锁', '风扇', '水肥一体机', '氮报警灯', '磷报警灯', '钾报警灯', '温湿度报警灯',
  '红-1', '红-2', '蓝-1', '蓝-2', '白', '白-1', '使能', '探针',
  '土壤温度', '土壤湿度', '光照'];

const KEY_UNIT_NAMES: string[] = ['temperature', 'humidity', 'N', 'P', 'K', 'co2', 'light'];
const KEY_UNIT: string[] = ['℃', '%RH', 'mg/kg', 'mg/kg', 'mg/kg', 'ppm', 'lux'];

export class TbDeviceMap {
  /** 执行器控制方式；undefined = 不是执行器 */
  static ctrl(name: string): TbCtrlSpec | undefined {
    const i: number = DO_NAMES.indexOf(name);
    if (i >= 0) {
      const s: TbCtrlSpec = new TbCtrlSpec();
      s.method = 'setDO';
      s.ch = DO_CH[i];
      return s;
    }
    if (TbDeviceMap.isLight(name)) {
      const s: TbCtrlSpec = new TbCtrlSpec();
      s.method = 'setLight';
      s.lights = LIGHT_KEYS.length;
      return s;
    }
    return undefined;
  }

  static isLight(name: string): boolean {
    return name.startsWith('led_strip') || name.includes('light_strip');
  }

  /** 执行器中文名（按 TB 设备名），查不到用 TB 的 label/name */
  static actName(name: string, label: string): string {
    const i: number = DO_NAMES.indexOf(name);
    if (i >= 0) {
      return DO_LABEL[i];
    }
    if (TbDeviceMap.isLight(name)) {
      return '补光灯';
    }
    return label.length > 0 ? label : name;
  }

  /** 传感器卡片标题：TB label 优先，其次内置中文名，最后设备名 */
  static sensorName(name: string, label: string): string {
    if (label.length > 0) {
      return label;
    }
    const i: number = SENSOR_NAME.indexOf(name);
    if (i >= 0) {
      return SENSOR_CN[i];
    }
    return name;
  }

  /** 继电器状态遥测键；不是报警灯返回空串 */
  static stateKey(name: string): string {
    const i: number = DO_STATE_DEVICE.indexOf(name);
    return i >= 0 ? DO_STATE_KEY[i] : '';
  }

  /** 遥测键中文名；查不到就用键名本身 */
  static keyLabel(key: string): string {
    const i: number = KEY_CN.indexOf(key);
    return i >= 0 ? KEY_LABEL[i] : key;
  }

  /** 遥测键单位；查不到返回空 */
  static keyUnit(key: string): string {
    const i: number = KEY_UNIT_NAMES.indexOf(key);
    return i >= 0 ? KEY_UNIT[i] : '';
  }

  static lightKeys(): string[] {
    return LIGHT_KEYS;
  }

  static lightLabels(): string[] {
    return LIGHT_LABELS;
  }
}
