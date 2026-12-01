@Entry
@Component
struct Notice {
  @StorageLink('noticeText') text: string = '';

  build() {
    Row({ space: 10 }) {
      Image($r('app.media.app_icon')).width(32).height(32)
      Text(this.text).fontSize(14).layoutWeight(1).maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor($r('sys.color.ohos_id_color_text_primary'))
    }
    .width('100%')
    .height('100%')
    .padding({ left: 14, right: 14 })
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
  }
}
