// ============================================================
// entry/components/ProvisionDialog.ets
// BLE 配网弹窗 — 配网过程中的 UI 弹窗和状态提示
//

//
// 核心职责:
//   1. WiFi 凭据输入表单（SSID 预填上次使用值 + 密码）
//   2. 5 种 UI 状态展示（INPUT / CONNECTING / PROVISIONING / REGISTERING / SUCCESS）
//   3. 用户操作: 确认配网 / 重试 / 取消
//   4. 错误提示与进度反馈
//   5. 配网成功后自动关闭弹窗回到主页
//
// 使用方式 (在 Index.ets 中):
//   const vm = BLEViewModel.getInstance();
//   await vm.loadSavedWiFiSSID();  // 预填 WiFi SSID
//   const provisionDialogController = new CustomDialogController({
//     builder: ProvisionDialog({ viewModel: vm }),
//     autoCancel: false,
//     alignment: DialogAlignment.Center,
//     customStyle: true,
//   });
//   provisionDialogController.open();
//   // 配网成功后自动关闭，回调节点通过 Index 的 EventHub 订阅驱动刷新
// ============================================================

import {
  BLEProvisioner,
  ProvisionState,
  ScanResult,
  ProvisionHelper,
  DialogPhase,
  CredentialValidation,
  Logger,
} from 'common';
import { BLEViewModel } from '../viewmodel/BLEViewModel';

const TAG = 'ProvisionDialog';

/**
 * BLE 配网弹窗
 *
 * 根据 BLEProvisioner 的状态自动切换 UI 展示：
 *   IDLE / FAILED → WiFi 输入表单
 *   CONNECTING    → 连接进度
 *   PROVISIONING  → 配网进度
 *   REGISTERING   → 注册进度
 *   COMPLETED     → 成功展示（1.5s 后自动关闭）
 */
@CustomDialog
export struct ProvisionDialog {
  controller: CustomDialogController;
  viewModel: BLEViewModel = new BLEViewModel();
  onClosed?: () => void;

  /** 本地状态快照（用于触发 UI 刷新） */
  @State currentState: string = ProvisionState.IDLE;
  @State errorMessage: string = '';
  @State deviceNameText: string = '';
  @State deviceIpText: string = '';
  @State wifiSSIDDisplay: string = '';
  @State wifiPasswordInput: string = '';
  @State credentialError: string = '';
  /** 自动关闭定时器（取消时清除，防止重复关闭） */
  private autoCloseTimer: number | null = null;

  aboutToAppear(): void {
    this.syncFromViewModel();
    this.wifiSSIDDisplay = this.viewModel.wifiSSID;
    this.wifiPasswordInput = this.viewModel.wifiPassword;

    // 预填上次使用的 WiFi SSID
    this.viewModel.loadSavedWiFiSSID().then(() => {
      this.wifiSSIDDisplay = this.viewModel.wifiSSID;
    });

    // 启动配网流程（生成 HUKS 密钥）
    this.viewModel.startProvisioning();
  }

  /**
   * 从 ViewModel 同步状态到本地 @State
   */
  private syncFromViewModel(): void {
    this.currentState = this.viewModel.provisioner.state;
    this.errorMessage = this.viewModel.provisioner.errorMessage;
    this.deviceNameText = ProvisionHelper.formatDeviceDisplayName(
      this.viewModel.selectedDevice || this.viewModel.provisioner.discoveredDevice
    );
    this.deviceIpText = ProvisionHelper.formatDeviceIP(
      this.viewModel.provisioner.provisionResult?.ip
    );
  }

  build() {
    Column() {
      // ---- 标题 ----
      Text(this.getTitle())
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .padding({ top: 20, bottom: 8 })
        .textAlign(TextAlign.Center)

      // ---- 描述 ----
      Text(this.getDescription())
        .fontSize(13)
        .fontColor('#999999')
        .textAlign(TextAlign.Center)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ bottom: 16, left: 8, right: 8 })

      // ---- 内容区：根据阶段显示不同内容 ----
      this.ContentArea()

      // ---- 分隔线 ----
      if (this.shouldShowDivider()) {
        Divider()
          .margin({ top: 16, bottom: 12 })
          .strokeWidth(0.5)
          .color('#E0E0E0')
      }

      // ---- 底部按钮区 ----
      this.BottomButtons()
    }
    .padding({ left: 20, right: 20, bottom: 20 })
    .width('100%')
  }

  // ============================================================
  // 内容区：根据阶段切换
  // ============================================================

  @Builder ContentArea() {
    if (this.isPhase(DialogPhase.INPUT)) {
      this.WiFiInputForm()
    } else if (this.isPhase(DialogPhase.CONNECTING)) {
      this.ProgressView('正在建立蓝牙连接...', this.getDeviceHintText())
    } else if (this.isPhase(DialogPhase.PROVISIONING)) {
      this.ProgressView('正在下发 WiFi 凭证与加密密钥...',
        this.deviceNameText ? `设备: ${this.deviceNameText}` : '请稍候...')
    } else if (this.isPhase(DialogPhase.REGISTERING)) {
      this.ProgressView('设备入网成功，正在向网关注册...', '请稍候...')
    } else if (this.isPhase(DialogPhase.SUCCESS)) {
      this.SuccessView()
    }
  }

  private getDeviceHintText(): string {
    return this.deviceNameText
      ? `请保持 ${this.deviceNameText} 在有效范围内`
      : '请保持设备在有效范围内';
  }

  // ============================================================
  // WiFi 输入表单
  // ============================================================

  @Builder WiFiInputForm() {
    Column() {
      // 已选设备信息
      if (this.deviceNameText && this.deviceNameText !== '--') {
        Row() {
          Text('配网设备:')
            .fontSize(13)
            .fontColor('#666666')
          Text(this.deviceNameText)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#333333')
            .margin({ left: 6 })
        }
        .width('100%')
        .padding({ bottom: 12 })
      }

      // WiFi 名称输入
      Row() {
        Text('WiFi 名称')
          .fontSize(14)
          .width(72)
          .fontColor('#333333')
        TextInput({ text: this.wifiSSIDDisplay, placeholder: '请输入 WiFi 名称' })
          .onChange((value: string) => {
            this.wifiSSIDDisplay = value;
            this.viewModel.wifiSSID = value;
            this.credentialError = '';
          })
          .layoutWeight(1)
          .fontSize(14)
      }
      .width('100%')
      .padding({ top: 8, bottom: 8 })

      // WiFi 密码输入
      Row() {
        Text('WiFi 密码')
          .fontSize(14)
          .width(72)
          .fontColor('#333333')
        TextInput({ text: this.wifiPasswordInput, placeholder: '请输入 WiFi 密码' })
          .type(InputType.Password)
          .onChange((value: string) => {
            this.wifiPasswordInput = value;
            this.viewModel.wifiPassword = value;
            this.credentialError = '';
          })
          .layoutWeight(1)
          .fontSize(14)
      }
      .width('100%')
      .padding({ top: 8, bottom: 8 })

      // 凭据校验错误提示
      if (this.credentialError) {
        Text(this.credentialError)
          .fontSize(12)
          .fontColor('#FF4444')
          .padding({ top: 4 })
      }

      // AES 密钥说明
      Text('AES 密钥将自动生成并通过蓝牙安全下发至设备')
        .fontSize(11)
        .fontColor('#999999')
        .padding({ top: 12, bottom: 4 })

      // 错误信息展示 (FAILED 状态)
      if (this.currentState === ProvisionState.FAILED && this.errorMessage) {
        Text(ProvisionHelper.getFailureHint(this.errorMessage))
          .fontSize(13)
          .fontColor('#FF4444')
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Center)
          .padding({ top: 8, left: 4, right: 4 })
      }
    }
    .width('100%')
  }

  // ============================================================
  // 进度展示（连接 / 配网 / 注册）
  // ============================================================

  @Builder ProgressView(title: string, subtitle: string) {
    Column() {
      LoadingProgress()
        .width(48)
        .height(48)
        .color('#4A90D9')

      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .padding({ top: 16 })

      Text(subtitle)
        .fontSize(12)
        .fontColor('#999999')
        .padding({ top: 6 })
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    .alignItems(HorizontalAlign.Center)
  }

  // ============================================================
  // 成功展示
  // ============================================================

  @Builder SuccessView() {
    Column() {
      Text('✓')
        .fontSize(48)
        .fontColor('#4CAF50')
        .fontWeight(FontWeight.Bold)

      Text('设备已成功接入家庭网络')
        .fontSize(14)
        .fontColor('#666666')
        .padding({ top: 12 })

      if (this.deviceIpText && this.deviceIpText !== '--') {
        Text(`IP 地址: ${this.deviceIpText}`)
          .fontSize(13)
          .fontColor('#4A90D9')
          .padding({ top: 6 })
      }
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    .alignItems(HorizontalAlign.Center)
  }

  // ============================================================
  // 底部按钮
  // ============================================================

  @Builder BottomButtons() {
    Row({ space: 12 }) {
      // 取消按钮 (INPUT / FAILED 阶段显示)
      if (this.shouldShowCancelButton()) {
        Button('取消')
          .fontSize(14)
          .backgroundColor('#F0F0F0')
          .fontColor('#333333')
          .onClick(() => {
            if (this.autoCloseTimer !== null) {
              clearTimeout(this.autoCloseTimer);
              this.autoCloseTimer = null;
            }
            this.viewModel.cancelProvision();
            this.onClosed?.();
            this.controller.close();
          })
      }

      // 主按钮
      if (this.shouldShowPrimaryButton()) {
        Button(this.getPrimaryLabel())
          .type(ButtonType.Capsule)
          .fontSize(14)
          .backgroundColor(this.isPrimaryEnabled() ? '#4A90D9' : '#CCCCCC')
          .fontColor(Color.White)
          .onClick(() => {
            this.handlePrimaryAction();
          })
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  // ============================================================
  // 按钮逻辑
  // ============================================================

  private async handlePrimaryAction(): Promise<void> {
    if (this.currentState === ProvisionState.FAILED) {
      // 重试
      this.credentialError = '';
      this.currentState = ProvisionState.IDLE;  // 立即显示输入表单
      await this.viewModel.retryProvision();
      this.syncFromViewModel();
    } else if (this.isPhase(DialogPhase.SUCCESS)) {
      // 完成 → 取消自动关闭定时器，手动关闭弹窗回到主页
      if (this.autoCloseTimer !== null) {
        clearTimeout(this.autoCloseTimer);
        this.autoCloseTimer = null;
      }
      this.viewModel.closeProvisionDialog();
      this.onClosed?.();
      this.controller.close();
    } else if (this.isPhase(DialogPhase.INPUT)) {
      // 校验凭据
      const validation: CredentialValidation = ProvisionHelper.validateWiFiCredential(
        this.wifiSSIDDisplay, this.wifiPasswordInput
      );
      if (!validation.valid) {
        this.credentialError = validation.errors[0];
        return;
      }

      this.credentialError = '';
      // 同步凭据到 ViewModel
      this.viewModel.wifiSSID = this.wifiSSIDDisplay;
      this.viewModel.wifiPassword = this.wifiPasswordInput;

      // 启动配网（异步等待完成）
      // 关键：启动一个轮询定时器在后台同步 provisioner.state 到 @State currentState，
      // 确保配网过程中 UI 显示进度（CONNECTING → PROVISIONING → REGISTERING → COMPLETED）
      const pollingTimer = setInterval(() => {
        this.syncFromViewModel();
        // 配网完成或失败时停止轮询
        if (this.currentState === ProvisionState.COMPLETED ||
            this.currentState === ProvisionState.FAILED) {
          // COMPLETED/FAILED 在下面 await 后统一处理
        }
      }, 200);

      try {
        await this.viewModel.confirmProvision();
      } finally {
        clearInterval(pollingTimer);
      }

      // 配网完成后同步状态到本地（此时 provisioner.state 已是最新值）
      this.syncFromViewModel();

      // 配网成功自动关闭
      if (this.currentState === ProvisionState.COMPLETED) {
        if (this.autoCloseTimer !== null) {
          clearTimeout(this.autoCloseTimer);
        }
        this.autoCloseTimer = setTimeout(() => {
          this.autoCloseTimer = null;
          this.onClosed?.();
          this.controller.close();
        }, 1500);
      }
    }
  }

  private shouldShowCancelButton(): boolean {
    return this.isPhase(DialogPhase.INPUT) || this.currentState === ProvisionState.FAILED;
  }

  private shouldShowPrimaryButton(): boolean {
    return this.isPhase(DialogPhase.INPUT) ||
           this.currentState === ProvisionState.FAILED ||
           this.isPhase(DialogPhase.SUCCESS);
  }

  private getPrimaryLabel(): string {
    if (this.currentState === ProvisionState.FAILED) {
      return '重试';
    }
    if (this.isPhase(DialogPhase.SUCCESS)) {
      return '完成';
    }
    return '开始配网';
  }

  private isPrimaryEnabled(): boolean {
    if (this.currentState === ProvisionState.FAILED) {
      return true;
    }
    if (this.isPhase(DialogPhase.SUCCESS)) {
      return true;
    }
    // INPUT 阶段: 凭据非空
    return this.wifiSSIDDisplay.trim().length > 0 && this.wifiPasswordInput.length >= 8;
  }

  private shouldShowDivider(): boolean {
    return this.shouldShowPrimaryButton();
  }

  // ============================================================
  // 标题/描述生成
  // ============================================================

  private getTitle(): string {
    const phase: DialogPhase = ProvisionHelper.toDialogPhase(this.currentState as ProvisionState);
    return ProvisionHelper.getPhaseTitle(phase);
  }

  private getDescription(): string {
    const phase: DialogPhase = ProvisionHelper.toDialogPhase(this.currentState as ProvisionState);
    let detail: string = '';
    if (phase === DialogPhase.CONNECTING || phase === DialogPhase.PROVISIONING) {
      detail = this.deviceNameText;
    }
    if (phase === DialogPhase.SUCCESS) {
      detail = this.deviceIpText;
    }
    return ProvisionHelper.getPhaseDescription(phase, detail);
  }

  private isPhase(phase: DialogPhase): boolean {
    const current: DialogPhase = ProvisionHelper.toDialogPhase(this.currentState as ProvisionState);
    return current === phase;
  }
}
