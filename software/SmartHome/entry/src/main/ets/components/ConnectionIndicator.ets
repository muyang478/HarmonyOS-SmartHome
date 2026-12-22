// ============================================================
// entry/components/ConnectionIndicator.ets
// 连接状态指示器 — WSS/网关连接状态的可视化指示
//

//
// 展示在导航栏或页面顶部，实时显示与网关的连接状态。
// 消费 AppStorage 中的 connectionStatus 全局状态。
// ============================================================

@Component
export struct ConnectionIndicator {
  @StorageLink('connectionStatus') connectionStatus: boolean = false;
  @Prop showLabel: boolean = true;

  build() {
    Row({ space: 4 }) {
      // 连接状态点
      Circle({ width: 8, height: 8 })
        .fill(this.connectionStatus ? '#4CAF50' : '#FF4444')

      if (this.showLabel) {
        Text(this.connectionStatus ? '已连接' : '未连接')
          .fontSize(11)
          .fontColor(this.connectionStatus ? '#4CAF50' : '#FF4444')
      }
    }
    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
    .borderRadius(12)
    .backgroundColor(this.connectionStatus ? '#4CAF5020' : '#FF444420')
  }
}
