import fs from '@ohos.file.fs';
import util from '@ohos.util';

/** 目录取图结果：失败时 error 带可操作提示，dir 始终是实际扫描目录 */
export class DirImageResult {
  ok: boolean = false;
  uri: string = '';
  dataUrl: string = '';
  error: string = '';
  dir: string = '';
}

/**
 * 从 App 沙箱目录抓拍（无摄像头时模拟拍照）：
 * 扫描 filesDir 下 jpg/jpeg/png，取修改时间最新的一张转 data URL。
 * 不打印文件内容；大图先拦下，避免一次性读入内存。
 */
export class DirImage {
  static readonly MAX_BYTES: number = 5 * 1024 * 1024;

  private static isImage(name: string): boolean {
    const n: string = name.toLowerCase();
    return n.endsWith('.jpg') || n.endsWith('.jpeg') || n.endsWith('.png');
  }

  /** 返回修改时间最新的图片绝对路径，没有则空串 */
  static findLatest(filesDir: string): string {
    let latest: string = '';
    let latestTime: number = -1;
    const names: string[] = fs.listFileSync(filesDir);
    names.forEach((name: string) => {
      if (!DirImage.isImage(name)) {
        return;
      }
      const full: string = filesDir + '/' + name;
      try {
        const st: fs.Stat = fs.statSync(full);
        if (!st.isFile()) {
          return;
        }
        if (st.mtime > latestTime) {
          latestTime = st.mtime;
          latest = full;
        }
      } catch (e) {
        // 单个文件读不了就跳过，继续找下一张
      }
    });
    return latest;
  }

  /** 扫描并读取最新图片，统一转成 data:image/jpeg;base64,... */
  static loadLatest(filesDir: string, maxBytes: number = DirImage.MAX_BYTES): DirImageResult {
    const out = new DirImageResult();
    out.dir = filesDir;
    let latest: string = '';
    try {
      latest = DirImage.findLatest(filesDir);
    } catch (e) {
      out.error = '无法读取目录 ' + filesDir + '，请确认 App 有存储权限';
      return out;
    }
    if (latest.length === 0) {
      out.error = '目录为空：' + filesDir + ' 下没有 jpg/jpeg/png，请先把图片推到该目录';
      return out;
    }
    const name: string = latest.substring(latest.lastIndexOf('/') + 1);
    let size: number = 0;
    try {
      size = fs.statSync(latest).size;
    } catch (e) {
      out.error = '读取 ' + name + ' 失败，请检查文件是否完整';
      return out;
    }
    if (size > maxBytes) {
      const mb: string = (size / 1024 / 1024).toFixed(1);
      out.error = '最新图片 ' + name + ' 有 ' + mb + ' MB，超过 5 MB 限制，请压缩后再试';
      return out;
    }
    try {
      const file: fs.File = fs.openSync(latest, fs.OpenMode.READ_ONLY);
      const buf: ArrayBuffer = new ArrayBuffer(size);
      fs.readSync(file.fd, buf);
      fs.closeSync(file);
      const b64: string = new util.Base64Helper().encodeToStringSync(new Uint8Array(buf));
      out.dataUrl = 'data:image/jpeg;base64,' + b64;
      out.uri = latest;
      out.ok = true;
    } catch (e) {
      out.error = '读取 ' + name + ' 失败，请检查文件是否完整';
    }
    return out;
  }
}
