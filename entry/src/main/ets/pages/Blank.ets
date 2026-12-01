// Page of the hidden keepalive BackGroundAbility; it only satisfies the window lifecycle.
@Entry
@Component
struct BlankPage {
  build() {
    Column() {}.width('100%').height('100%')
  }
}
