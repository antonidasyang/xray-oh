import { Phase } from '../service/CommonEvents';
import { Profile, ProfileStore } from '../service/ProfileStore';
import { VpnController, isLive } from '../service/VpnController';
import { buildXrayConfig } from '../service/XrayConfig';

const PHASE_TEXT: Record<string, string> = {
  'DISCONNECTED': '未连接',
  'CONNECTING': '连接中',
  'CONNECTED': '已连接',
  'STOPPING': '断开中',
  'ERROR': '出错',
};

const PHASE_COLOR: Record<string, string> = {
  'DISCONNECTED': '#8A8F98',
  'CONNECTING': '#FF9500',
  'CONNECTED': '#30C26B',
  'STOPPING': '#FF9500',
  'ERROR': '#FF453A',
};

const ACCENT = '#0A84FF';

@Entry
@Component
struct Index {
  @StorageLink('vpnPhase') phase: Phase = 'DISCONNECTED';
  @StorageLink('vpnInfo') info: string = '';
  @StorageLink('xrayVersion') version: string = '';
  @StorageLink('activeProfileId') activeId: string = '';
  @StorageLink('profiles') profiles: Profile[] = [];
  @StorageLink('selectedProfileId') selectedId: string = '';

  private live(): boolean {
    return isLive(this.phase);
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message, duration: 3000 });
  }

  private async connect(p: Profile): Promise<void> {
    try {
      buildXrayConfig(p.config);
    } catch (e) {
      this.toast(`${p.name}：${(e as Error).message}`);
      return;
    }
    await VpnController.connect(p);
  }

  private onToggle(): void {
    if (this.live()) {
      VpnController.disconnect();
      return;
    }
    const p = ProfileStore.selected();
    if (p) this.connect(p);
  }

  // Selecting another profile while connected switches the tunnel to it.
  private onPick(p: Profile): void {
    ProfileStore.select(p.id);
    if (this.live() && this.activeId !== p.id && this.phase !== 'STOPPING') this.connect(p);
  }

  private openEditor(id: string): void {
    this.getUIContext().getRouter().pushUrl({ url: 'pages/Editor', params: { id } });
  }

  private confirmDelete(p: Profile): void {
    this.getUIContext().showAlertDialog({
      title: '删除配置',
      message: `删除“${p.name}”？`,
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: {
        value: '删除', fontColor: '#FF453A',
        action: (): void => {
          if (this.live() && this.activeId === p.id) VpnController.disconnect();
          ProfileStore.remove(p.id);
        },
      },
    });
  }

  @Builder
  rowMenu(p: Profile) {
    Menu() {
      MenuItem({ content: '编辑' }).onClick((): void => this.openEditor(p.id))
      MenuItem({ content: '删除' }).onClick((): void => this.confirmDelete(p))
    }
  }

  @Builder
  statusCard() {
    Row({ space: 10 }) {
      Circle({ width: 10, height: 10 }).fill(PHASE_COLOR[this.phase] ?? '#8A8F98')
      Column({ space: 2 }) {
        Text(PHASE_TEXT[this.phase] ?? this.phase).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
        Text(this.info || (ProfileStore.selected()?.name ?? '还没有配置'))
          .fontSize(12).fontColor($r('sys.color.ohos_id_color_text_secondary'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Button(this.live() ? '断开' : '连接')
        .height(30).fontSize(13).padding({ left: 16, right: 16 })
        .backgroundColor(this.live() ? '#FF453A' : ACCENT)
        .enabled(this.phase !== 'STOPPING' && (this.live() || this.selectedId !== ''))
        .onClick((): void => this.onToggle())
    }
    .width('100%')
    .padding(12)
    .borderRadius(12)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
  }

  @Builder
  profileRow(p: Profile) {
    Row({ space: 10 }) {
      Radio({ value: p.id, group: 'profiles' }).checked(p.id === this.selectedId)
        .width(16).height(16).hitTestBehavior(HitTestMode.None)
      Text(p.name).fontSize(14).layoutWeight(1).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor($r('sys.color.ohos_id_color_text_primary'))
      if (this.live() && p.id === this.activeId) {
        Text(PHASE_TEXT[this.phase]).fontSize(11).fontColor(PHASE_COLOR[this.phase])
      }
      Text('⋯').fontSize(18).width(28).textAlign(TextAlign.Center)
        .fontColor($r('sys.color.ohos_id_color_text_secondary'))
        .bindMenu(this.rowMenu(p))
    }
    .width('100%')
    .height(40)
    .padding({ left: 12, right: 6 })
    .onClick((): void => this.onPick(p))
  }

  build() {
    Column({ space: 12 }) {
      this.statusCard()

      Row() {
        Text('配置').fontSize(13).fontColor($r('sys.color.ohos_id_color_text_secondary')).layoutWeight(1)
        Text('＋ 添加').fontSize(13).fontColor(ACCENT).onClick((): void => this.openEditor(''))
      }.width('100%').padding({ left: 4, right: 4 })

      if (this.profiles.length === 0) {
        Column({ space: 8 }) {
          Text('还没有配置').fontSize(14).fontColor($r('sys.color.ohos_id_color_text_secondary'))
          Text('点“＋ 添加”导入 Xray JSON 配置文件，或直接粘贴').fontSize(12)
            .fontColor($r('sys.color.ohos_id_color_text_secondary'))
        }.layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.profiles, (p: Profile) => {
            ListItem() {
              this.profileRow(p)
            }
          }, (p: Profile): string => `${p.id}:${p.name}:${p.id === this.selectedId}`)
        }
        .layoutWeight(1)
        .width('100%')
        .borderRadius(12)
        .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
        .divider({ strokeWidth: 0.5, color: $r('sys.color.ohos_id_color_list_separator'), startMargin: 38 })
      }

      Row() {
        Text('日志').fontSize(12).fontColor(ACCENT)
          .onClick((): void => { this.getUIContext().getRouter().pushUrl({ url: 'pages/Logs' }); })
        Blank()
        Text(this.version ? `Xray ${this.version}` : '').fontSize(11)
          .fontColor($r('sys.color.ohos_id_color_text_secondary'))
      }.width('100%').padding({ left: 4, right: 4 })
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor($r('sys.color.ohos_id_color_sub_background'))
  }
}
