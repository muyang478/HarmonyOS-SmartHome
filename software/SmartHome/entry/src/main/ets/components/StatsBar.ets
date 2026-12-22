// ============================================================
// entry/components/StatsBar.ets
// 统计概览栏 — 设备总数/在线/离线/异常计数
//

//
// 展示在设备列表页顶部，提供快速统计概览。
// 数据由父组件（Index.ets）通过 @Prop 传入。
// ============================================================

@Component
export struct StatsBar {
  @Prop totalCount: number = 0;
  @Prop onlineCount: number = 0;
  @Prop offlineCount: number = 0;

  build() {
    Row({ space: 0 }) {
      // 总数
      this.StatItem('设备总数', this.totalCount.toString(), '#4A90D9')

      // 分隔线
      Divider()
        .vertical(true)
        .height(32)
        .width(1)
        .color('#E8E8E8')

      // 在线
      this.StatItem('在线', this.onlineCount.toString(), '#4CAF50')

      // 分隔线
      Divider()
        .vertical(true)
        .height(32)
        .width(1)
        .color('#E8E8E8')

      // 离线
      this.StatItem('离线', this.offlineCount.toString(), '#CCCCCC')
    }
    .width('100%')
    .height(64)
    .backgroundColor('#FFFFFF')
    .borderRadius(12)
    .shadow({
      radius: 4,
      color: '#00000010',
      offsetX: 0,
      offsetY: 2,
    })
    .justifyContent(FlexAlign.SpaceEvenly)
  }

  @Builder StatItem(label: string, value: string, color: string) {
    Column() {
      Text(value)
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(color)
      Text(label)
        .fontSize(11)
        .fontColor('#999999')
        .margin({ top: 2 })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }
}
