import common from '@ohos.app.ability.common';
import photoAccessHelper from '@ohos.file.photoAccessHelper';
import cameraPicker from '@ohos.multimedia.cameraPicker';
import camera from '@ohos.multimedia.camera';
import fs from '@ohos.file.fs';
import util from '@ohos.util';

/** 取图结果：uri 为空表示用户取消或失败，error 给可读原因 */
export class UriOutcome {
  uri: string = '';
  error: string = '';
}

/** 图片转 data URL 的结果 */
export class ImageDataOutcome {
  ok: boolean = false;
  uri: string = '';
  dataUrl: string = '';
  error: string = '';
}

/**
 * 相册 / 相机取图 + 文件转 data URL 的公共实现。
 * 人脸录入、植物监控等页面共用，避免重复写系统选择器逻辑。
 */
export class ImagePicker {
  static readonly MAX_BYTES: number = 8 * 1024 * 1024;

  /** 系统相册选一张图，取消时 uri 为空 */
  static async pickFromAlbum(): Promise<UriOutcome> {
    const out = new UriOutcome();
    try {
      const picker = new photoAccessHelper.PhotoViewPicker();
      const res = await picker.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1
      });
      if (res.photoUris.length > 0) {
        out.uri = res.photoUris[0];
      }
    } catch (e) {
      out.error = '打开相册失败，请检查相册权限';
    }
    return out;
  }

  /** 系统相机拍一张，取消时 uri 为空 */
  static async takePhoto(ctx: common.Context): Promise<UriOutcome> {
    const out = new UriOutcome();
    try {
      const res = await cameraPicker.pick(ctx,
        [cameraPicker.PickerMediaType.PHOTO],
        { cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK });
      if (res.resultCode === 0 && res.resultUri.length > 0) {
        out.uri = res.resultUri;
      }
    } catch (e) {
      out.error = '打开相机失败，请检查设备相机是否可用';
    }
    return out;
  }

  /** 读取图片文件并转成 data URL，超过 maxBytes 直接拦下 */
  static loadAsDataUrl(uri: string, maxBytes: number = ImagePicker.MAX_BYTES): ImageDataOutcome {
    const out = new ImageDataOutcome();
    out.uri = uri;
    try {
      const stat = fs.statSync(uri);
      if (stat.size > maxBytes) {
        out.error = '图片超过 ' + Math.floor(maxBytes / 1024 / 1024) + 'MB，请换一张小一点的';
        return out;
      }
      const file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      const buf = new ArrayBuffer(stat.size);
      fs.readSync(file.fd, buf);
      fs.closeSync(file);
      const b64 = new util.Base64Helper().encodeToStringSync(new Uint8Array(buf));
      const lower: string = uri.toLowerCase();
      const mime: string = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
      out.dataUrl = 'data:' + mime + ';base64,' + b64;
      out.ok = true;
    } catch (e) {
      out.error = '读取图片失败，请重新选择';
    }
    return out;
  }
}
