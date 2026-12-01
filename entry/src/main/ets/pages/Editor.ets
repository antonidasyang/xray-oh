import { picker, fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { ProfileStore } from '../service/ProfileStore';
import { VpnController } from '../service/VpnController';
import { buildXrayConfig } from '../service/XrayConfig';
import { logger } from '../util/Logger';

const log = logger('Editor');
const ACCENT = '#0A84FF';

interface EditorParams {
  id: string;
}

function readUri(uri: string): string {
  const f = fs.openSync(uri, fs.OpenMode.READ_ONLY);
  try {
    const size = fs.statSync(f.fd).size;
    const buf = new ArrayBuffer(size);
    fs.readSync(f.fd, buf);
    return util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf));
  } finally {
    fs.closeSync(f);
  }
}

// Adds a profile (id '') or edits one: a name and an Xray JSON config, typed,
// pasted, or read from a file.
@Entry
@Component
struct Editor {
  @State name: string = '';
  @State config: string = '';
  @State error: string = '';
  private profileId: string = '';

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as EditorParams | undefined;
    this.profileId = params?.id ?? '';
    const p = this.profileId ? ProfileStore.get(this.profileId) : undefined;
    if (p) {
      this.name = p.name;
      this.config = p.config;
    }
  }

  private async importFile(): Promise<void> {
    try {
      const opts = new picker.DocumentSelectOptions();
      opts.fileSuffixFilters = ['Xray 配置|.json', '所有文件|.*'];
      const uris = await new picker.DocumentViewPicker(this.getUIContext().getHostContext() as common.Context).select(opts);
      if (!uris || uris.length === 0) return;
      this.config = readUri(uris[0]);
      if (!this.name.trim()) {
        const file = decodeURIComponent(uris[0].substring(uris[0].lastIndexOf('/') + 1));
        this.name = file.replace(/\.json$/i, '');
      }
      this.validate();
    } catch (e) {
      log.error('import failed', e as Object);
      this.error = `读取文件失败：${(e as Error).message ?? String(e)}`;
    }
  }

  private validate(): boolean {
    try {
      buildXrayConfig(this.config);
      this.error = '';
      return true;
    } catch (e) {
      this.error = (e as Error).message;
      return false;
    }
  }

  private save(): void {
    if (!this.name.trim()) {
      this.error = '请给配置取个名字';
      return;
    }
    if (!this.validate()) return;
    if (this.profileId) {
      ProfileStore.update(this.profileId, this.name, this.config);
      const p = ProfileStore.get(this.profileId);
      // The running tunnel uses the old text; reconnect so the edit takes effect.
      if (p && VpnController.activeId() === this.profileId) VpnController.connect(p);
    } else {
      ProfileStore.add(this.name, this.config);
    }
    this.getUIContext().getRouter().back();
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        Text('取消').fontSize(14).fontColor(ACCENT)
          .onClick((): void => this.getUIContext().getRouter().back())
        Text(this.profileId ? '编辑配置' : '添加配置').fontSize(15).fontWeight(FontWeight.Medium)
          .layoutWeight(1).textAlign(TextAlign.Center)
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
        Text('保存').fontSize(14).fontColor(ACCENT).fontWeight(FontWeight.Medium)
          .onClick((): void => this.save())
      }.width('100%').height(32)

      TextInput({ text: this.name, placeholder: '名称，例如：香港' })
        .height(36).fontSize(14)
        .onChange((v: string): void => { this.name = v; })

      Row() {
        Text('Xray JSON 配置').fontSize(12).fontColor($r('sys.color.ohos_id_color_text_secondary'))
          .layoutWeight(1)
        Text('从文件导入…').fontSize(12).fontColor(ACCENT).onClick((): void => { this.importFile(); })
      }.width('100%').padding({ left: 4, right: 4 })

      TextArea({ text: this.config, placeholder: '粘贴完整配置，至少要有 outbounds；TUN 入站和 DNS 会自动补上' })
        .fontFamily('monospace')
        .fontSize(12)
        .layoutWeight(1)
        .onChange((v: string): void => { this.config = v; })

      if (this.error) {
        Text(this.error).fontSize(12).fontColor('#FF453A').width('100%').maxLines(4)
      }
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor($r('sys.color.ohos_id_color_sub_background'))
  }
}
