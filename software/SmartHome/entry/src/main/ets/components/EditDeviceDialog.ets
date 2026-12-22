// ============================================================
// entry/components/EditDeviceDialog.ets
// 设备信息编辑弹窗 — 编辑设备名称、所在房间
// ============================================================

import { DeviceViewModel } from '../viewmodel/DeviceViewModel';

@CustomDialog
export struct EditDeviceDialog {
  /** 弹窗控制器（框架自动绑定，但 customStyle:true 时可能为 undefined） */
  controller?: CustomDialogController;
  /** 设备 ID */
  deviceId: string = '';
  /** 当前显示名称 */
  displayName: string = '';
  /** 当前房间 */
  room: string = '';
  /** 保存后回调（调用方通过此回调关闭弹窗，避免依赖 controller 自动绑定） */
  onSaved?: () => void;
  /** 取消回调 */
  onCancel?: () => void;

  build() {
    Column() {
      // 标题
      Text('编辑设备')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .padding({ top: 20, bottom: 16 })
        .width('100%')
        .textAlign(TextAlign.Center)

      // 设备名称
      Column() {
        Text('设备名称')
          .fontSize(13)
          .fontColor('#999')
          .padding({ left: 4, bottom: 4 })
          .width('100%')

        TextInput({ text: this.displayName, placeholder: '输入设备名称' })
          .fontSize(15)
          .height(44)
          .width('100%')
          .backgroundColor('#F5F5F5')
          .borderRadius(8)
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.displayName = value;
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 16 })

      // 房间
      Column() {
        Text('所在房间')
          .fontSize(13)
          .fontColor('#999')
          .padding({ left: 4, bottom: 4 })
          .width('100%')

        TextInput({ text: this.room, placeholder: '输入房间名' })
          .fontSize(15)
          .height(44)
          .width('100%')
          .backgroundColor('#F5F5F5')
          .borderRadius(8)
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.room = value;
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 20 })

      // 按钮行
      Row({ space: 12 }) {
        Button('取消')
          .fontSize(14)
          .fontColor('#666')
          .backgroundColor('#F0F0F0')
          .borderRadius(20)
          .height(40)
          .layoutWeight(1)
          .onClick(() => {
            if (this.onCancel) {
              this.onCancel();
            }
          })

        Button('保存')
          .fontSize(14)
          .fontColor(Color.White)
          .backgroundColor('#4A90D9')
          .borderRadius(20)
          .height(40)
          .layoutWeight(1)
          .onClick(() => {
            DeviceViewModel.getInstance().updateDeviceInfo(
              this.deviceId,
              this.displayName,
              this.room
            );
            if (this.onSaved) {
              this.onSaved();
            }
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 20 })
    }
    .width('100%')
    .backgroundColor(Color.White)
    .borderRadius(16)
  }
}
