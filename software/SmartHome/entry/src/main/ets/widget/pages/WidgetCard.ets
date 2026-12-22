/**
 * WidgetCard — 服务卡片 UI 布局
 *
 * 显示设备概览：总数、在线数、最后更新时间。
 *
 * 注：服务卡片页面不需要 @Entry 装饰器；
 *     @Entry 由 form_config.json 中的卡片配置隐式提供。
 */
@Entry
@Component
export struct WidgetCard {
  @LocalStorageProp('title') title: string = 'SmartHome';
  @LocalStorageProp('deviceCount') deviceCount: number = 0;
  @LocalStorageProp('onlineCount') onlineCount: number = 0;

  build() {
    Column() {
      Text(this.title)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .margin({ bottom: 4 })

      Text(`设备: ${this.deviceCount}`)
        .fontSize(14)

      Text(`在线: ${this.onlineCount}`)
        .fontSize(14)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .padding(8)
  }
}
