import { media } from '@kit.MediaKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@ohos.base';
import router from '@ohos.router';
import { MediaApi } from '../api/MediaApi';
import { AdminStatus, IotGatewayAPI } from '../api/IotGatewayAPI';
import { MediaActionResult, MediaChannelRaw, MediaStatusRaw } from '../model/MediaBeans';
import { UiTheme } from '../common/theme/UiTheme';

/**
 * 音视频监控页
 *
 * 规则（与网关一致）：
 * - 只有 admin（已通过人脸验证）能开始/停止监控、录像、截图；
 * - 监控按需启停，停止后网关立即释放摄像头；
 * - 本页退出只释放本地播放器，不停止监控（多端同时看，一个人退出不能掐别人的流）。
 */
@Entry
@Component
struct MediaMonitor {
  @StorageLink('gwIsAdmin') isAdmin: boolean = false;
  @State surfaceId: string = '';
  @State surfaceReady: boolean = false;
  @State running: boolean = false;
  @State online: boolean = false;
  @State chId: string = 'ch1';
  @State chName: string = '视频监控';
  @State resolution: string = '--';
  @State fps: number = 0;
  @State hasAudio: boolean = false;
  @State segments: number = 0;
  @State startedBy: string = '';
  @State startedAt: string = '';
  @State lastError: string = '';
  @State tip: string = '';
  @State muted: boolean = false;
  @State playing: boolean = false;
  @State recording: boolean = false;
  @State recSeconds: number = 0;
  @State busy: boolean = false;
  @State playUrl: string = '';
  /** AVPlayer 当前状态（idle/initialized/prepared/playing/paused/completed/stopped/error） */
  @State playerState: string = '';
  /** 是否已经从服务端读到了有效的通道信息（避免卡片显示初值） */
  @State statusLoaded: boolean = false;

  private lastPlayerError: number = 0;
  /** 连续起播失败次数：达到上限后暂停自动重试，避免每 3 秒空转建播放器 */
  private playFailCount: number = 0;
  /** 本次进页面是否已处理过"自动开启监控"：管理员打开本页=要看监控（与网页端一致），手动停止过不再自作主张重启 */
  private autoStartDone: boolean = false;

  private player: media.AVPlayer | undefined = undefined;
  private attaching: boolean = false;
  private xController: XComponentController = new XComponentController();
  private timerId: number = -1;
  private recTimerId: number = -1;
  private static readonly TAG: string = 'MediaMonitor';

  aboutToAppear(): void {
    this.timerId = setInterval(() => {
      this.refresh();
    }, 3000);
    this.refresh();
  }

  aboutToDisappear(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
    this.stopRecTimer();
    this.attaching = false;
    this.releasePlayer('page-exit');
  }

  // ------------------------------------------------ 状态
  private async refresh(): Promise<void> {
    // 权限以服务端 role 为准：本地标志可能因 admin 到期而过期，这里每轮都对齐
    const a: AdminStatus = await IotGatewayAPI.adminStatus();
    if (a.ok) {
      this.isAdmin = a.role === 'admin';
    }
    if (!this.isAdmin && this.player !== undefined) {
      // 权限已过期：停掉本地播放，交给遮罩提示去验证
      this.playing = false;
      this.attaching = false;
      await this.releasePlayer('perm-lost');
    }
    const st: MediaStatusRaw | undefined = await MediaApi.status();
    if (st === undefined) {
      this.tip = '读取监控状态失败，检查网关地址';
      return;
    }
    this.running = st.running === true;
    this.startedBy = st.started_by !== undefined ? st.started_by : '';
    this.startedAt = st.started_at !== undefined ? st.started_at : '';
    const chs: MediaChannelRaw[] = st.channels !== undefined ? st.channels : [];
    if (chs.length === 0) {
      // 网关自动开启的瞬间会返回空 channels，保持上一次状态，别把卡片清成默认值
      return;
    }
    // 不能盲取 chs[0]：配置里可能有 disabled 的演示通道，取错了就会去拉一个没在跑的
    // 通道的 m3u8（409），AVPlayer 只报 5400103 IO Error。优先 enabled+online。
    let pick: MediaChannelRaw = chs[0];
    let best: number = -1;    for (let i = 0; i < chs.length; i++) {
      const c: MediaChannelRaw = chs[i];
      let score: number = 0;
      if (c.enabled === true) {
        score += 2;
      }
      if (c.online === true) {
        score += 4;
      }
      if (c.id === this.chId) {
        score += 1;
      }
      if (score > best) {
        best = score;
        pick = c;
      }
    }
    this.apply(pick);
    this.statusLoaded = true;
    this.maybeAutoStart();
  }

  /**
   * 管理员打开本页 = 明确要看监控（与网页端 /media 行为一致）：未开启就自动开。
   * 每次进页面只尝试一次；还没通过人脸验证时不标记，验证回来后仍会触发。
   */
  private maybeAutoStart(): void {
    if (this.autoStartDone || !this.isAdmin) {
      return;
    }
    this.autoStartDone = true;
    if (!this.running) {
      this.startMonitor();
    }
  }

  private apply(c: MediaChannelRaw): void {
    this.chId = c.id;
    this.chName = c.name;
    this.online = c.online;
    this.resolution = c.resolution;
    this.fps = c.fps_actual !== undefined ? c.fps_actual : c.fps;
    this.hasAudio = c.has_audio;
    this.segments = c.segments;
    this.lastError = c.last_error;

    if (c.recording) {
      if (!this.recording) {
        this.recording = true;
        this.recSeconds = c.record_seconds;
        this.startRecTimer();
      }
    } else if (this.recording) {
      this.recording = false;
      this.stopRecTimer();
    }

    if (this.online) {
      if (this.isAdmin && this.surfaceReady && this.player === undefined && !this.attaching) {
        this.play();
      }
    } else if (this.player !== undefined) {
      this.attaching = false;
      this.releasePlayer('offline');
    }
  }

  // ------------------------------------------------ 播放器
  private async play(): Promise<void> {
    if (this.attaching || this.playFailCount >= 5) {
      return; // 防重入：refresh/onLoad 可能同时触发；连续失败达上限也不再空转
    }
    this.attaching = true;
    hilog.info(0x0000, MediaMonitor.TAG, 'play start ch=%{public}s failCount=%{public}d', this.chId, this.playFailCount);
    await this.releasePlayer('replay');
    // 播放地址必须找网关要：AVPlayer 只带地址自身，带不上 Cookie / X-App-Token。
    // 以前把内存里的 App 令牌拼进地址，网关重启后令牌失效 → 播放器 401 →
    // 分片一帧都读不到 → 只报 5400102（黑屏）。现在地址里是网关签的无状态钥匙。
    const pu: MediaActionResult = await MediaApi.playUrl(this.chId);
    if (!this.attaching) {
      return; // 等待期间已被停止/释放（权限丢失、下线、退出页面）
    }
    if (!pu.ok) {
      if (pu.needFace || pu.needLogin) {
        this.isAdmin = false;
      }
      this.fail(`取不到播放地址：${pu.message}`);
      return;
    }
    this.playUrl = pu.url;
    // 先探一次 m3u8：AVPlayer 只会给 5400102，看不出 401/403/409/网络不通
    const chk: MediaActionResult = await MediaApi.probePlaylist(this.playUrl);
    if (!this.attaching) {
      return; // 等待期间已被停止/释放
    }
    if (!chk.ok) {
      if (chk.needFace || chk.needLogin) {
        this.isAdmin = false;
      }
      this.fail(`播放失败（${chk.message}）`);
      return;
    }
    try {
      const p: media.AVPlayer = await media.createAVPlayer();
      if (!this.attaching) {
        // 等待期间本次起播已被放弃：立即释放新实例，防止僵尸播放器
        try {
          await p.release();
        } catch (e) {
        }
        return;
      }
      this.player = p;
      this.playerState = 'idle';
      // 回调必须在设 url 之前绑好，否则会漏掉 initialized
      this.bindPlayer(p);
      // surfaceId 只能在 initialized 状态（设置 url 之后）设置，见 bindPlayer 的 initialized 分支。
      // 这里若在 idle 状态提前设置，AVPlayer 会记住该值但窗口并未真正绑定，
      // 反而让 initialized 分支的补设判断（===）被跳过，导致只有声音、画面黑屏。
      p.url = this.playUrl;
    } catch (e) {
      this.attaching = false;
      const be = e as BusinessError;
      this.tip = '播放器创建失败：' + be.code + ' ' + be.message;
    }
  }

  /** 起播失败统一收口：计数到上限就停自动重试，别每 3 秒空转建播放器 */
  private fail(msg: string): void {
    this.playing = false;
    this.attaching = false;
    this.playFailCount = this.playFailCount + 1;
    hilog.warn(0x0000, MediaMonitor.TAG, 'play fail %{public}d: %{public}s', this.playFailCount, msg);
    this.tip = this.playFailCount >= 5
      ? `${msg}（连续失败 ${this.playFailCount} 次，已暂停自动重试：退出本页重进，或停止后重新开启监控）`
      : msg;
    // 释放后 player 为空，下一轮 refresh 检测到在线会自动重新起播
    this.releasePlayer('play-fail');
  }

  /**
   * 绑定回调：状态机只在这里推进，避免在 prepared 之前做非法操作。
   * setVolume/play 一律放到 prepared 之后（提前调就是 5400102）。
   *
   * 关键：每个回调先做 this.player !== p 的"陈旧回调"过滤。
   * releasePlayer 会先把 this.player 置空，但旧播放器已投递的 stateChange/error
   * 仍会晚到——不过滤的话，迟到的 initialized 回调会在已 release 的播放器上
   * 设 surfaceId，napi 层按"非 initialized 状态"拒绝，报的正是那个自相矛盾的
   * 5400102「SurfaceId can only be set in the initialized state」。
   */
  private bindPlayer(p: media.AVPlayer): void {
    p.on('error', (err: BusinessError) => {
      if (this.player !== p) {
        return; // 已释放/已替换的旧播放器报的错，与当前实例无关
      }
      this.lastPlayerError = err.code;
      this.fail(`播放器错误 ${err.code}（状态 ${this.playerState}）：${err.message}`);
    });
    p.on('stateChange', (state: string) => {
      if (this.player !== p) {
        hilog.info(0x0000, MediaMonitor.TAG, 'drop stale stateChange=%{public}s', state);
        return; // 旧播放器迟到的状态回调，一律丢弃
      }
      this.playerState = state;
      if (state === 'initialized') {
        // surfaceId 只能在 initialized 状态下设置（官方 API 约束）。
        // 必须无条件设置，不能靠 p.surfaceId !== this.surfaceId 判断：
        // idle 阶段若提前设过，getter 会返回旧值导致这里被跳过，视频窗口没绑上 → 黑屏。
        if (this.surfaceId.length > 0) {
          hilog.info(0x0000, MediaMonitor.TAG,
            'initialized: set surfaceId=%{public}s p.state=%{public}s', this.surfaceId, p.state);
          p.surfaceId = this.surfaceId;
        }
        // 直播低延迟：
        // - preferredBufferDurationForPlaying 是"起播水位线"（秒），默认要攒够
        //   0.3s~5s 码率的数据才出画面；局域网 1s 足够，能明显压低起播等待。
        // - preferredBufferDuration 是缓存上限（秒×1MB，合法 5~20），
        //   之前误传 800（=800MB，越界），取合法下限 5。
        // - showFirstFrameOnPrepare：prepare 阶段就渲染首帧。
        const strat: media.PlaybackStrategy = {
          preferredBufferDuration: 5,
          preferredBufferDurationForPlaying: 1,
          showFirstFrameOnPrepare: true
        };
        p.setPlaybackStrategy(strat).then(() => {
          p.prepare();
        }).catch((e: BusinessError) => {
          this.tip = `缓冲策略设置失败 ${e.code}，按默认缓冲起播`;
          p.prepare();
        });
      } else if (state === 'prepared') {
        // 只做真正的"切窗"（initialized 阶段已绑过 surface，XComponent 重建后换新 id）；
        // 若从未绑过，prepared 状态不允许首次绑定（napi 层会报 switch surface with no old surface）
        const boundSid: string = p.surfaceId ?? '';
        if (this.surfaceId.length > 0 && boundSid.length > 0 && boundSid !== this.surfaceId) {
          p.surfaceId = this.surfaceId;
        }
        // 音量只能在 prepared 之后设置
        try {
          p.setVolume(this.muted ? 0 : 1);
        } catch (e) {
          const be = e as BusinessError;
          this.tip = `音量设置失败 ${be.code}：${be.message}`;
        }
        p.play();
      } else if (state === 'playing') {
        this.playing = true;
        this.attaching = false;
        this.playFailCount = 0;
        this.tip = '';
      } else if (state === 'paused') {
        this.playing = false;
      } else if (state === 'completed') {
        // 直播流不该结束：等同异常，计数后让下一轮 refresh 决定要不要重试
        this.fail('直播流已结束');
      } else if (state === 'stopped' || state === 'released') {
        this.playing = false;
        this.attaching = false;
      } else if (state === 'error') {
        // 具体 code 与提示由 on('error') 统一处理，这里只收状态
        this.playing = false;
        this.attaching = false;
      }
    });
    p.on('videoSizeChange', (w: number, h: number) => {
      this.resolution = `${w}x${h}`;
    });
  }

  /**
   * 只负责释放播放器；attaching 防重入标志交给调用方，避免并发 play() 漏掉播放器实例。
   * 先把 this.player 置空再 release：此后旧实例迟到的回调都会被 bindPlayer 的
   * 陈旧回调过滤拦下，不会再在已释放的播放器上设 surfaceId / prepare。
   */
  private async releasePlayer(reason?: string): Promise<void> {
    const why: string = reason ?? '';
    this.playing = false;
    this.playerState = '';
    const p: media.AVPlayer | undefined = this.player;
    this.player = undefined;
    if (p !== undefined) {
      hilog.info(0x0000, MediaMonitor.TAG, 'release player, reason=%{public}s', why);
      try {
        await p.release();
      } catch (e) {
      }
    }
  }

  /** 静音开关：只有 prepared/playing/paused 才允许调 setVolume，否则会 5400102 */
  private async toggleSound(): Promise<void> {
    this.muted = !this.muted;
    const p: media.AVPlayer | undefined = this.player;
    const okState: boolean = this.playerState === 'prepared'
      || this.playerState === 'playing' || this.playerState === 'paused';
    if (p !== undefined && okState) {
      try {
        await p.setVolume(this.muted ? 0 : 1);
      } catch (e) {
        const be = e as BusinessError;
        this.tip = `音量设置失败 ${be.code}：${be.message}`;
      }
    }
  }

  // ------------------------------------------------ 操作
  private async startMonitor(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.playFailCount = 0;
    this.tip = '正在申请摄像头…';
    const r: MediaActionResult = await MediaApi.start();
    this.busy = false;
    if (r.needFace) {
      this.isAdmin = false;
    }
    this.tip = r.needFace ? '需要人脸验证：请先完成人脸验证再开监控' : r.message;
    await this.refresh();
    if (this.running && this.online && this.player === undefined) {
      this.play();
    }
  }

  private async stopMonitor(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    const r: MediaActionResult = await MediaApi.stop();
    this.busy = false;
    if (r.needFace) {
      this.isAdmin = false;
    }
    this.tip = r.needFace ? '需要人脸验证' : r.message;
    this.attaching = false;
    await this.releasePlayer('stop');
    await this.refresh();
  }

  private async snapshot(): Promise<void> {
    const r: MediaActionResult = await MediaApi.saveSnapshot(this.chId);
    if (r.needFace) {
      this.isAdmin = false;
    }
    this.tip = r.ok ? ('截图已保存：' + r.file) : (r.needFace ? '需要人脸验证' : r.message);
  }

  private async recordStart(): Promise<void> {
    const r: MediaActionResult = await MediaApi.recordStart(this.chId);
    if (r.needFace) {
      this.isAdmin = false;
    }
    if (r.ok) {
      this.recording = true;
      this.recSeconds = 0;
      this.startRecTimer();
    }
    this.tip = r.ok ? '开始录像' : (r.needFace ? '需要人脸验证' : r.message);
  }

  private async recordStop(): Promise<void> {
    this.tip = '正在合成录像…';
    const r: MediaActionResult = await MediaApi.recordStop(this.chId);
    if (r.needFace) {
      this.isAdmin = false;
    }
    this.recording = false;
    this.stopRecTimer();
    this.tip = r.ok ? (`录像已保存：${r.file}`) : (r.needFace ? '需要人脸验证' : r.message);
  }

  private startRecTimer(): void {
    this.stopRecTimer();
    this.recTimerId = setInterval(() => {
      this.recSeconds = this.recSeconds + 1;
    }, 1000);
  }

  private stopRecTimer(): void {
    if (this.recTimerId >= 0) {
      clearInterval(this.recTimerId);
      this.recTimerId = -1;
    }
  }

  private fmt(sec: number): string {
    const h: number = Math.floor(sec / 3600);
    const m: number = Math.floor((sec % 3600) / 60);
    const s: number = Math.floor(sec % 60);
    const p = (n: number): string => n < 10 ? ('0' + n) : ('' + n);
    return `${p(h)}:${p(m)}:${p(s)}`;
  }

  /** AVPlayer 原始状态转中文，状态卡上直接可读 */
  private playerStateLabel(): string {
    switch (this.playerState) {
      case 'playing':
        return '播放中';
      case 'prepared':
        return '已就绪';
      case 'initialized':
        return '初始化';
      case 'idle':
        return '创建中';
      case 'paused':
        return '已暂停';
      case 'completed':
        return '已结束';
      case 'stopped':
        return '已停止';
      case 'released':
        return '已释放';
      case 'error':
        return '异常';
      default:
        return '未起播';
    }
  }

  // ------------------------------------------------ UI
  @Builder
  statusRow(k: string, v: string, color: string) {
    Row() {
      Text(k).fontSize(12).fontColor(UiTheme.TEXT_MUTED)
      Blank()
      Text(v).fontSize(12).fontColor(color)
    }
    .width('100%')
    .padding({ top: 5, bottom: 5 })
  }

  build() {
    Column() {
      // 顶部
      Row({ space: 10 }) {
        Text('‹')
          .fontSize(26).fontColor(UiTheme.TEXT).width(30)
          .onClick(() => {
            router.back();
          })
        Column() {
          Text('音视频监控').fontSize(17).fontWeight(FontWeight.Medium).fontColor(UiTheme.TEXT)
          Text(this.chName)
            .fontSize(11).fontColor(UiTheme.TEXT_MUTED).margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        Blank()
        Text(this.isAdmin ? '管理员' : '未验证')
          .fontSize(11)
          .fontColor(this.isAdmin ? UiTheme.ORANGE : UiTheme.WARN)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(9)
          .backgroundColor(UiTheme.SURFACE_HI)
          .onClick(() => {
            // 任何时候都能进验证页，管理员态也允许重新验证（admin 过期后靠它恢复）
            router.pushUrl({ url: 'pages/FaceVerify' });
          })
      }
      .width('100%')
      .padding({ left: 12, right: 14, top: 10, bottom: 8 })

      // 会话条
      Row({ space: 8 }) {
        Circle()
          .width(8).height(8)
          .fill(this.online ? UiTheme.SUCCESS : (this.running ? UiTheme.WARN : UiTheme.DANGER))
        Column() {
          Text(this.running ? (this.online ? '监控中' : '启动中…') : '监控未开启')
            .fontSize(13).fontColor(UiTheme.TEXT)
          Text(this.running ? `${this.startedAt} 由 ${this.startedBy} 开启` : '按需启停 · 需人脸验证')
            .fontSize(10).fontColor(UiTheme.TEXT_MUTED).margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (this.isAdmin) {
          Button(this.running ? '停止' : '开始监控')
            .fontSize(12).height(30)
            .backgroundColor(this.running ? UiTheme.DANGER : UiTheme.ORANGE)
            .fontColor(this.running ? '#FFFFFF' : '#2A1200')
            .enabled(!this.busy)
            .onClick(() => {
              if (this.running) {
                this.stopMonitor();
              } else {
                this.startMonitor();
              }
            })
        }
      }
      .width('100%')
      .padding(12)
      .backgroundColor(UiTheme.SURFACE)
      .borderRadius(10)
      .border({ width: 1, color: UiTheme.BORDER })

      // 画面
      Stack({ alignContent: Alignment.TopStart }) {
        XComponent({
          id: 'media_surface',
          type: XComponentType.SURFACE,
          controller: this.xController
        })
          .width('100%')
          .height('100%')
          .onLoad(() => {
            this.surfaceId = this.xController.getXComponentSurfaceId();
            this.surfaceReady = true;
            hilog.info(0x0000, MediaMonitor.TAG, 'XComponent onLoad surfaceId=%{public}s', this.surfaceId);
            const cur: media.AVPlayer | undefined = this.player;
            if (cur !== undefined) {
              // Surface 重建：把新 surfaceId 交给已有的播放器（只能在允许的状态设置）
              const boundSid: string = cur.surfaceId ?? '';
              if (cur.state === 'initialized') {
                cur.surfaceId = this.surfaceId;
              } else if (this.surfaceId.length > 0 && boundSid.length > 0
                && boundSid !== this.surfaceId) {
                // prepared/playing 等状态下仅允许真正的"切窗"（initialized 阶段已绑过）
                cur.surfaceId = this.surfaceId;
              }
            } else if (this.isAdmin && this.online) {
              this.play();
            }
          })
          .onDestroy(() => {
            this.surfaceReady = false;
            this.attaching = false;
            this.releasePlayer('surface-destroy');
          })

        if (!this.isAdmin) {
          Column({ space: 8 }) {
            Text('需要人脸验证').fontSize(15).fontColor(UiTheme.TEXT)
            Text('监控仅对已通过人脸验证的管理员开放，请返回首页完成验证')
              .fontSize(11).fontColor(UiTheme.TEXT_MUTED)
              .textAlign(TextAlign.Center).padding({ left: 30, right: 30 })
            Button('去验证')
              .fontSize(12).height(30)
              .backgroundColor(UiTheme.ORANGE).fontColor('#2A1200')
              .onClick(() => {
                router.pushUrl({ url: 'pages/FaceVerify' });
              })
          }
          .width('100%').height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor('#FF0B3B36')
        } else if (!this.online) {
          Column({ space: 6 }) {
            Text(this.running ? '画面启动中…' : '监控未开启')
              .fontSize(14).fontColor(UiTheme.TEXT)
            Text('点上方「开始监控」按需开启，停止后摄像头立即释放')
              .fontSize(11).fontColor(UiTheme.TEXT_MUTED)
          }
          .width('100%').height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor('#FF0B3B36')
        }

        // HUD
        if (this.online) {
          Row({ space: 8 }) {
            Text('● LIVE').fontSize(10).fontColor(UiTheme.SUCCESS).fontWeight(FontWeight.Bold)
            if (this.recording) {
              Text('● REC ' + this.fmt(this.recSeconds)).fontSize(10).fontColor(UiTheme.DANGER)
            }
          }
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor('#99000000')
          .borderRadius(4)
          .margin({ left: 10, top: 10 })
        }
      }
      .width('100%')
      .aspectRatio(16 / 9)
      .backgroundColor('#000000')
      .borderRadius(10)
      .clip(true)
      .border({ width: 1, color: UiTheme.BORDER })
      .margin({ top: 10 })

      // 状态
      Column() {
        this.statusRow('画面',
          this.statusLoaded ? (this.online ? '在线' : (this.running ? '启动中' : '未开启')) : '读取中…',
          this.statusLoaded
            ? (this.online ? UiTheme.SUCCESS : (this.running ? UiTheme.WARN : UiTheme.DANGER))
            : UiTheme.WARN)
        // 分辨率/帧率/音频/分片都以服务端通道信息为准，读到之前不显示 0 这类初值
        this.statusRow('分辨率 / 帧率',
          this.statusLoaded ? `${this.resolution} · ${this.fps}fps` : '读取中…', UiTheme.TEXT)
        this.statusRow('音频',
          this.statusLoaded ? (this.hasAudio ? 'AAC 44.1k 单声道' : '无音轨') : '读取中…',
          this.statusLoaded && this.hasAudio ? UiTheme.SUCCESS : UiTheme.WARN)
        this.statusRow('分片 / 音频输出',
          this.statusLoaded ? `${this.segments} 片 · ${this.muted ? '已静音' : '有声'}` : '读取中…',
          UiTheme.TEXT)
        this.statusRow('通道', this.chId, UiTheme.TEXT_MUTED)
        this.statusRow('播放器', this.playerStateLabel(),
          this.playing ? UiTheme.SUCCESS : UiTheme.WARN)
        if (this.playUrl.length > 0) {
          Text(this.playUrl)
            .fontSize(9).fontColor(UiTheme.TEXT_MUTED)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 2 })
        }
        if (this.lastError.length > 0 && !this.online) {
          Text(this.lastError)
            .fontSize(10).fontColor(UiTheme.LIGHT)
            .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 4 })
        }
      }
      .width('100%')
      .padding(12)
      .backgroundColor(UiTheme.SURFACE)
      .borderRadius(10)
      .border({ width: 1, color: UiTheme.BORDER })
      .margin({ top: 10 })

      // 操作
      Row({ space: 8 }) {
        Button(this.muted ? '开启声音' : '静音')
          .layoutWeight(1).height(34).fontSize(12)
          .backgroundColor(UiTheme.SURFACE_HI).fontColor(UiTheme.TEXT)
          .enabled(this.online)
          .onClick(() => {
            this.toggleSound();
          })
        Button('截图')
          .layoutWeight(1).height(34).fontSize(12)
          .backgroundColor(UiTheme.SURFACE_HI).fontColor(UiTheme.TEXT)
          .enabled(this.isAdmin && this.online)
          .onClick(() => {
            this.snapshot();
          })
        Button(this.recording ? '停止录像' : '开始录像')
          .layoutWeight(1).height(34).fontSize(12)
          .backgroundColor(this.recording ? UiTheme.DANGER : UiTheme.SURFACE_HI)
          .fontColor(this.recording ? '#FFFFFF' : UiTheme.TEXT)
          .enabled(this.isAdmin && this.online)
          .onClick(() => {
            if (this.recording) {
              this.recordStop();
            } else {
              this.recordStart();
            }
          })
      }
      .width('100%')
      .margin({ top: 10 })

      if (this.tip.length > 0) {
        Text(this.tip)
          .fontSize(11).fontColor(UiTheme.TEXT_SUB)
          .width('100%').margin({ top: 10 })
          .textAlign(TextAlign.Center)
      }

      Text('录像回放请到网关网页 /media 查看；本页退出只释放播放器，不会停止他人正在看的流')
        .fontSize(10).fontColor(UiTheme.TEXT_MUTED)
        .width('100%').margin({ top: 12 })
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 14, right: 14, bottom: 10 })
    .backgroundColor(UiTheme.BG)
  }
}
