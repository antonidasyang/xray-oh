import { VpnController } from '../service/VpnController';

const ACCENT = '#0A84FF';

@Entry
@Component
struct Logs {
  @StorageLink('vpnLogs') logs: string[] = [];
  private scroller: Scroller = new Scroller();

  build() {
    Column({ space: 10 }) {
      Row() {
        Text('返回').fontSize(14).fontColor(ACCENT)
          .onClick((): void => this.getUIContext().getRouter().back())
        Text('日志').fontSize(15).fontWeight(FontWeight.Medium).layoutWeight(1).textAlign(TextAlign.Center)
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
        Text('清空').fontSize(14).fontColor(ACCENT).onClick((): void => VpnController.clearLogs())
      }.width('100%').height(32)

      List({ scroller: this.scroller }) {
        ForEach(this.logs, (line: string) => {
          ListItem() {
            Text(line).fontFamily('monospace').fontSize(11).copyOption(CopyOptions.LocalDevice)
              .fontColor($r('sys.color.ohos_id_color_text_primary'))
          }
        }, (line: string, i: number): string => `${i}:${line}`)
      }
      .layoutWeight(1)
      .width('100%')
      .padding(8)
      .borderRadius(12)
      .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
      .onAppear((): void => this.scroller.scrollEdge(Edge.Bottom))
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor($r('sys.color.ohos_id_color_sub_background'))
  }
}
