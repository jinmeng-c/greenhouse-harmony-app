/**
 * 温室主题统一色板：青绿渐变底 + 阳光橙强调
 * 所有页面从这里取色，避免色值漂移。
 */
export class UiTheme {
  /** 背景渐变（深青绿 → 稍亮青绿） */
  static readonly BG_TOP: string = '#0B3B36';
  static readonly BG_BOTTOM: string = '#10514A';
  static readonly BG: string = '#0B3B36';
  /** 卡片 / 输入框 / 底栏 */
  static readonly SURFACE: string = '#134A43';
  static readonly SURFACE_HI: string = '#1A5C53';
  static readonly BORDER: string = '#2A6E63';
  /** 文字层级：深底上用浅色，保证对比度 */
  static readonly TEXT: string = '#F0FBF7';
  static readonly TEXT_SUB: string = '#BFE3D9';
  static readonly TEXT_MUTED: string = '#8FC0B4';
  /** 强调色：阳光橙 */
  static readonly ORANGE: string = '#FF8A3D';
  static readonly ORANGE_DIM: string = '#E6732A';
  /** 功能色 */
  static readonly CYAN: string = '#4DD0C0';
  static readonly YELLOW_GREEN: string = '#C3D94E';
  static readonly PURPLE: string = '#8C9EFF';
  static readonly LIGHT: string = '#FFB25E';
  static readonly BLUE: string = '#4DD0C0';
  static readonly BLUE_SOFT: string = '#6FE3D6';
  /** 状态色 */
  static readonly DANGER: string = '#FF7B72';
  static readonly WARN: string = '#FFC857';
  static readonly SUCCESS: string = '#3DDC97';
  /** 底栏背景（比页面更深，形成独立条） */
  static readonly BAR: string = '#082F2B';
  /** 卡片阴影 */
  static readonly SHADOW: string = '#33000000';
}
