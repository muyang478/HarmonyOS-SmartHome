// ============================================================
// entry/pages/DeviceScanPage.ets
// BLE 设备扫描页面 — 实时扫描周围 SmartHome_ 设备
//
// 4 种页面状态:
//   1. 蓝牙关闭 → ContentBluetoothOff()
//   2. 扫描中   → ContentScanning()
//   3. 有设备   → ContentWithDevices()
//   4. 空状态   → ContentEmpty()
//
// 配网流程使用页面内浮层弹窗（非 CustomDialog）
// ============================================================

import { common, Want } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { access } from '@kit.ConnectivityKit';
import { abilityAccessCtrl, Permissions } from '@kit.AbilityKit';
import {
  BLEProvisioner,
  BLEScanner,
  isBluetoothEnabled,
  ScanResult,
  ProvisionHelper,
  ProvisionState,
  DialogPhase,
  CredentialValidation,
  Logger,
} from 'common';
import { BLEViewModel } from '../viewmodel/BLEViewModel';

const TAG = 'DeviceScanPage';

/** 主色调 — 与全站保持一致 */
const BLUE = '#4A90D9';
const BLUE_LIGHT = '#E8F1FB';
const TEXT_PRIMARY = '#1A1A1A';
const TEXT_SECONDARY = '#8C8C8C';
const TEXT_HINT = '#BFBFBF';
const CARD_BG = '#FFFFFF';
const SIDEBAR_BG = '#F7F8FA';
const DIVIDER = '#EEEEEE';

@Entry
@Component
struct DeviceScanPage {
  @State devices: ScanResult[] = [];
  @State isScanning: boolean = false;
  @State scanFinished: boolean = false;
  @State bluetoothOff: boolean = false;
  @State errorMessage: string = '';

  // ---- 浮层弹窗状态 ----
  @State showOverlay: boolean = false;
  @State overlayState: string = ProvisionState.IDLE;
  @State overlayError: string = '';
  @State overlayDeviceName: string = '';
  @State overlayDeviceIp: string = '';
  @State wifiSSID: string = '';
  @State wifiPassword: string = '';
  @State credentialError: string = '';
  private overlayViewModel: BLEViewModel = new BLEViewModel();
  private overlayPollingTimer: number | null = null;
  /** 正在配网的设备 ID，配网完成后从列表中移除 */
  private provisioningDeviceId: string = '';

  private btStateCallback: ((data: access.BluetoothState) => void) | null = null;

  aboutToAppear(): void {
    this.startScan();
  }

  aboutToDisappear(): void {
    this.unregisterBluetoothListener();
    BLEViewModel.getInstance().stopDeviceScan();
    this.clearOverlayTimers();
  }

  // ============================================================
  // 扫描控制
  // ============================================================

  private startScan(): void {
    if (!isBluetoothEnabled()) {
      this.bluetoothOff = true;
      this.showBluetoothAlert();
      this.registerBluetoothListener();
      return;
    }

    this.requestBluetoothPermission(() => {
      this.beginScan();
    });
  }

  private requestBluetoothPermission(onGranted: () => void): void {
    const atManager = abilityAccessCtrl.createAtManager();
    const permissions: Array<Permissions> = ['ohos.permission.ACCESS_BLUETOOTH'];

    try {
      const tokenId: number = (getContext(this) as common.UIAbilityContext).applicationInfo.accessTokenId;
      const grantStatus = atManager.checkAccessTokenSync(tokenId, 'ohos.permission.ACCESS_BLUETOOTH');
      if (grantStatus === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
        onGranted();
        return;
      }
    } catch (err) {
      // 检查失败，走申请流程
    }

    const context = getContext(this) as common.UIAbilityContext;
    atManager.requestPermissionsFromUser(context, permissions).then((data) => {
      if (data.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
        Logger.info(TAG, 'ACCESS_BLUETOOTH 权限已授予');
        onGranted();
      } else {
        Logger.warn(TAG, '用户拒绝了 ACCESS_BLUETOOTH 权限');
        this.bluetoothOff = true;
        this.errorMessage = '蓝牙权限被拒绝，请在设置中授权';
      }
    });
  }

  private beginScan(): void {
    this.isScanning = true;
    this.scanFinished = false;
    this.bluetoothOff = false;
    this.errorMessage = '';
    this.devices = [];

    const vm: BLEViewModel = BLEViewModel.getInstance();
    vm.resetAll();

    const onDeviceFound: (device: ScanResult) => void = (device: ScanResult) => {
      const idx: number = this.devices.findIndex((d: ScanResult) => d.deviceId === device.deviceId);
      if (idx >= 0) {
        this.devices[idx] = device;
        this.devices = [...this.devices];
      } else {
        this.devices.push(device);
      }
    };

    vm.startDeviceScan(onDeviceFound).then(() => {
      this.isScanning = false;
      this.scanFinished = true;
      this.errorMessage = vm.scanError;
    });
  }

  private restartScan(): void {
    BLEViewModel.getInstance().stopDeviceScan();
    this.startScan();
  }

  // ============================================================
  // 蓝牙状态监听
  // ============================================================

  private registerBluetoothListener(): void {
    if (this.btStateCallback !== null) {
      return;
    }
    this.btStateCallback = (state: access.BluetoothState) => {
      if (state === access.BluetoothState.STATE_ON) {
        this.bluetoothOff = false;
        this.unregisterBluetoothListener();
        this.beginScan();
      }
    };
    access.on('stateChange', this.btStateCallback);
  }

  private unregisterBluetoothListener(): void {
    if (this.btStateCallback !== null) {
      access.off('stateChange', this.btStateCallback);
      this.btStateCallback = null;
    }
  }

  private showBluetoothAlert(): void {
    AlertDialog.show({
      title: '蓝牙未开启',
      message: '蓝牙未开启，请先打开蓝牙后再搜索设备',
      confirm: {
        value: '前往设置',
        action: () => {
          this.openBluetoothSettings();
        },
      },
      cancel: () => {
        Logger.info(TAG, '用户取消蓝牙提示');
      },
    });
  }

  private openBluetoothSettings(): void {
    try {
      const want: Want = {
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility',
        uri: 'bluetooth_entry',
      };
      const context = getContext(this) as common.UIAbilityContext;
      context.startAbility(want);
    } catch (err) {
      Logger.error(TAG, '无法打开蓝牙设置');
    }
  }

  // ============================================================
  // 页面主体
  // ============================================================

  build() {
    Stack() {
      Column() {
        this.NavigationBar()

        if (this.bluetoothOff) {
          this.ContentBluetoothOff()
        } else if (this.devices.length > 0) {
          this.ContentWithDevices()
        } else if (!this.isScanning && this.scanFinished) {
          this.ContentEmpty()
        } else {
          this.ContentScanning()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#F2F3F5')

      // ---- 配网浮层弹窗 ----
      if (this.showOverlay) {
        this.ProvisionOverlay()
      }
    }
    .width('100%')
    .height('100%')
  }

  // ============================================================
  // 导航栏
  // ============================================================

  @Builder NavigationBar() {
    Row() {
      Button() {
        Text('←')
          .fontSize(20)
          .fontColor(TEXT_PRIMARY)
      }
      .backgroundColor(Color.Transparent)
      .width(40)
      .height(40)
      .borderRadius(20)
      .onClick(() => {
        router.back();
      })

      Text('搜索设备')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(TEXT_PRIMARY)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)

      if (this.isScanning) {
        LoadingProgress()
          .width(22)
          .height(22)
          .color(BLUE)
      } else if (!this.bluetoothOff) {
        Button('⟳')
          .backgroundColor(Color.Transparent)
          .width(40)
          .height(40)
          .borderRadius(20)
          .fontSize(18)
          .fontColor(BLUE)
          .onClick(() => {
            this.restartScan();
          })
      } else {
        Row().width(40).height(40)
      }
    }
    .width('100%')
    .height(52)
    .padding({ left: 12, right: 12 })
    .backgroundColor(CARD_BG)
    .shadow({
      radius: 8,
      color: '#0000000D',
      offsetX: 0,
      offsetY: 1,
    })
  }

  // ============================================================
  // 有设备：卡片列表 + 底部栏
  // ============================================================

  @Builder ContentWithDevices() {
    List({ space: 0 }) {
      ForEach(this.devices, (device: ScanResult, index: number) => {
        ListItem() {
          Column() {
            if (index > 0) {
              Divider()
                .strokeWidth(0.5)
                .color(DIVIDER)
                .margin({ left: 76 })
            }
            this.DeviceCard(device)
          }
          .width('100%')
          .backgroundColor(CARD_BG)
        }
      }, (device: ScanResult) => device.deviceId)

      ListItem() {
        Divider()
          .strokeWidth(0.5)
          .color(DIVIDER)
          .margin({ left: 76 })
      }

      ListItem() {
        this.BottomStatusBar()
      }
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Auto)
    .edgeEffect(EdgeEffect.Spring)
  }

  // ============================================================
  // 空状态
  // ============================================================

  @Builder ContentEmpty() {
    Column() {
      Blank()

      Column() {
        this.EmptyIllustration()

        Text('未发现可用设备')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(TEXT_PRIMARY)
          .padding({ top: 20 })

        if (this.errorMessage) {
          Text(this.errorMessage)
            .fontSize(13)
            .fontColor('#E83A3A')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.Center)
            .padding({ top: 8, left: 24, right: 24 })
        }

        Text('请确认设备已通电并进入配网模式')
          .fontSize(13)
          .fontColor(TEXT_HINT)
          .padding({ top: 8 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)

      Blank()

      this.BottomStatusBar()
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder EmptyIllustration() {
    Stack() {
      Column()
        .width(72)
        .height(72)
        .borderRadius(36)
        .backgroundColor(BLUE_LIGHT)
        .border({ width: 2, color: BLUE, style: BorderStyle.Dashed })

      Column() {
        Text('⊙')
          .fontSize(28)
          .fontColor(BLUE)
      }
      .width(44)
      .height(44)
      .borderRadius(22)
      .backgroundColor(CARD_BG)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    }
    .width(72)
    .height(72)
    .alignContent(Alignment.Center)
  }

  // ============================================================
  // 扫描中状态
  // ============================================================

  @Builder ContentScanning() {
    Column() {
      Blank()

      Column() {
        this.ScanningIllustration()

        Text('正在搜索设备...')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(TEXT_PRIMARY)
          .padding({ top: 20 })

        Text('请确保设备已通电并进入配网模式')
          .fontSize(13)
          .fontColor(TEXT_HINT)
          .padding({ top: 8 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)

      Blank()

      this.BottomStatusBar()
    }
    .width('100%')
    .layoutWeight(1)
  }

  // ============================================================
  // 蓝牙关闭状态
  // ============================================================

  @Builder ContentBluetoothOff() {
    Column() {
      Blank()

      Column() {
        Text('蓝牙未开启')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(TEXT_PRIMARY)

        Text('请先开启蓝牙，系统将自动搜索设备')
          .fontSize(13)
          .fontColor(TEXT_HINT)
          .padding({ top: 12 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)

      Blank()

      this.BottomStatusBar()
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder ScanningIllustration() {
    Stack() {
      Column()
        .width(72)
        .height(72)
        .borderRadius(36)
        .backgroundColor(BLUE_LIGHT)
        .opacity(0.6)

      Column()
        .width(52)
        .height(52)
        .borderRadius(26)
        .backgroundColor('#D6E8FB')

      LoadingProgress()
        .width(28)
        .height(28)
        .color(BLUE)
    }
    .width(72)
    .height(72)
    .alignContent(Alignment.Center)
  }

  // ============================================================
  // 设备卡片
  // ============================================================

  @Builder DeviceCard(device: ScanResult) {
    Row() {
      this.DeviceIconCircle(device.deviceName)

      Column() {
        Text(this.getDeviceDisplayName(device))
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(TEXT_PRIMARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

      }
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 14 })
      .layoutWeight(1)

      Column() {
        this.SignalStrength(device.rssi)
      }
      .alignItems(HorizontalAlign.End)

      Text('›')
        .fontSize(18)
        .fontColor('#D0D0D0')
        .margin({ left: 10 })
        .fontWeight(FontWeight.Lighter)
    }
    .width('100%')
    .padding({ top: 16, bottom: 16, left: 16, right: 16 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(CARD_BG)
    .onClick(() => {
      this.handleDeviceSelected(device);
    })
  }

  @Builder DeviceIconCircle(deviceName: string) {
    Column() {
      Text(this.getDeviceIcon(deviceName))
        .fontSize(20)
    }
    .width(44)
    .height(44)
    .borderRadius(22)
    .backgroundColor(this.getDeviceColor(deviceName))
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder SignalStrength(rssi: number) {
    Row({ space: 2 }) {
      ForEach([0, 1, 2, 3], (idx: number) => {
        Column()
          .width(4)
          .height(6 + idx * 3.5)
          .borderRadius(1.5)
          .backgroundColor(this.getBarColor(rssi, idx))
      }, (idx: number) => String(idx))
    }
    .alignItems(VerticalAlign.Bottom)
  }

  // ============================================================
  // 底部状态边栏
  // ============================================================

  @Builder BottomStatusBar() {
    Row() {
      if (this.bluetoothOff) {
        Text('蓝牙未开启')
          .fontSize(13)
          .fontColor(TEXT_HINT)

        Blank()

        Button('打开蓝牙')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .backgroundColor(BLUE)
          .fontColor(Color.White)
          .borderRadius(16)
          .padding({ left: 14, right: 14 })
          .height(32)
          .onClick(() => {
            this.showBluetoothAlert();
          })
      } else if (this.isScanning) {
        LoadingProgress()
          .width(16)
          .height(16)
          .color(BLUE)
          .margin({ right: 8 })

        Text('正在搜索可用设备...')
          .fontSize(13)
          .fontColor(TEXT_SECONDARY)
      } else if (this.scanFinished) {
        Text(this.devices.length > 0
          ? `搜索完成，共发现 ${this.devices.length} 台设备`
          : '搜索完成，未发现设备')
          .fontSize(13)
          .fontColor(TEXT_HINT)

        Blank()

        Button('重新扫描')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .backgroundColor(Color.Transparent)
          .fontColor(BLUE)
          .border({ width: 1, color: BLUE, radius: 16 })
          .padding({ left: 14, right: 14 })
          .height(32)
          .onClick(() => {
            this.restartScan();
          })
      } else {
        Text('准备搜索...')
          .fontSize(13)
          .fontColor(TEXT_HINT)
      }
    }
    .width('100%')
    .height(46)
    .padding({ left: 16, right: 16 })
    .backgroundColor(SIDEBAR_BG)
    .border({
      width: { top: 0.5 },
      color: DIVIDER,
    })
  }

  // ============================================================
  // 配网浮层弹窗
  // ============================================================

  @Builder ProvisionOverlay() {
    Column() {
      this.ProvisionCard()
    }
    .width('100%')
    .height('100%')
    .backgroundColor('rgba(0,0,0,0.4)')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {
      // 仅 INPUT/FAILED 阶段允许点击遮罩关闭
      if (this.isOverlayInputPhase()) {
        this.closeOverlay();
      }
    })
  }

  @Builder ProvisionCard() {
    Column() {
      // 标题
      Text(this.getOverlayTitle())
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .padding({ top: 20, bottom: 8 })
        .textAlign(TextAlign.Center)

      // 描述
      Text(this.getOverlayDescription())
        .fontSize(13)
        .fontColor('#999999')
        .textAlign(TextAlign.Center)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ bottom: 16, left: 8, right: 8 })

      // 内容区
      if (this.isOverlayInputPhase()) {
        this.OverlayWiFiForm()
      } else if (this.isOverlayProgressPhase()) {
        this.OverlayProgressView()
      } else if (this.overlayState === ProvisionState.COMPLETED) {
        this.OverlaySuccessView()
      }

      // 分隔线 + 按钮
      if (this.shouldShowOverlayButtons()) {
        Divider()
          .margin({ top: 16, bottom: 12 })
          .strokeWidth(0.5)
          .color('#E0E0E0')

        this.OverlayButtons()
      }
    }
    .padding({ left: 20, right: 20, bottom: 20 })
    .width('85%')
    .backgroundColor(Color.White)
    .borderRadius(16)
    .shadow({
      radius: 20,
      color: '#00000030',
      offsetX: 0,
      offsetY: 4,
    })
  }

  // ---- WiFi 输入表单 ----
  @Builder OverlayWiFiForm() {
    Column() {
      if (this.overlayDeviceName && this.overlayDeviceName !== '--') {
        Row() {
          Text('配网设备:')
            .fontSize(13)
            .fontColor('#666666')
          Text(this.overlayDeviceName)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#333333')
            .margin({ left: 6 })
        }
        .width('100%')
        .padding({ bottom: 12 })
      }

      Row() {
        Text('WiFi 名称')
          .fontSize(14)
          .width(72)
          .fontColor('#333333')
        TextInput({ text: this.wifiSSID, placeholder: '请输入 WiFi 名称' })
          .onChange((value: string) => {
            this.wifiSSID = value;
            this.overlayViewModel.wifiSSID = value;
            this.credentialError = '';
          })
          .layoutWeight(1)
          .fontSize(14)
      }
      .width('100%')
      .padding({ top: 8, bottom: 8 })

      Row() {
        Text('WiFi 密码')
          .fontSize(14)
          .width(72)
          .fontColor('#333333')
        TextInput({ text: this.wifiPassword, placeholder: '请输入 WiFi 密码' })
          .type(InputType.Password)
          .onChange((value: string) => {
            this.wifiPassword = value;
            this.overlayViewModel.wifiPassword = value;
            this.credentialError = '';
          })
          .layoutWeight(1)
          .fontSize(14)
      }
      .width('100%')
      .padding({ top: 8, bottom: 8 })

      if (this.credentialError) {
        Text(this.credentialError)
          .fontSize(12)
          .fontColor('#FF4444')
          .padding({ top: 4 })
      }

      Text('AES 密钥将自动生成并通过蓝牙安全下发至设备')
        .fontSize(11)
        .fontColor('#999999')
        .padding({ top: 12, bottom: 4 })

      if (this.overlayState === ProvisionState.FAILED && this.overlayError) {
        Text(ProvisionHelper.getFailureHint(this.overlayError))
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

  // ---- 进度视图 ----
  @Builder OverlayProgressView() {
    Column() {
      LoadingProgress()
        .width(48)
        .height(48)
        .color('#4A90D9')

      Text(this.getOverlayProgressTitle())
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .padding({ top: 16 })

      Text(this.getOverlayProgressSubtitle())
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

  // ---- 成功视图 ----
  @Builder OverlaySuccessView() {
    Column() {
      Text('✓')
        .fontSize(48)
        .fontColor('#4CAF50')
        .fontWeight(FontWeight.Bold)

      Text('设备已成功接入家庭网络')
        .fontSize(14)
        .fontColor('#666666')
        .padding({ top: 12 })

      if (this.overlayDeviceIp && this.overlayDeviceIp !== '--') {
        Text(`IP 地址: ${this.overlayDeviceIp}`)
          .fontSize(13)
          .fontColor('#4A90D9')
          .padding({ top: 6 })
      }
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    .alignItems(HorizontalAlign.Center)
  }

  // ---- 按钮 ----
  @Builder OverlayButtons() {
    Row({ space: 12 }) {
      if (this.isOverlayInputPhase()) {
        Button('取消')
          .fontSize(14)
          .backgroundColor('#F0F0F0')
          .fontColor('#333333')
          .onClick(() => {
            this.closeOverlay();
          })
      }

      Button(this.getOverlayPrimaryLabel())
        .type(ButtonType.Capsule)
        .fontSize(14)
        .backgroundColor(this.isOverlayPrimaryEnabled() ? '#4A90D9' : '#CCCCCC')
        .fontColor(Color.White)
        .onClick(() => {
          this.handleOverlayPrimaryAction();
        })
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  // ============================================================
  // 浮层弹窗逻辑
  // ============================================================

  private handleDeviceSelected(device: ScanResult): void {
    this.overlayViewModel = new BLEViewModel();
    const vm: BLEViewModel = this.overlayViewModel;
    vm.selectDevice(device);

    // 初始化弹窗状态
    this.showOverlay = true;
    this.provisioningDeviceId = device.deviceId;
    this.overlayState = ProvisionState.IDLE;
    this.overlayError = '';
    this.overlayDeviceName = ProvisionHelper.formatDeviceDisplayName(device);
    this.overlayDeviceIp = '--';
    this.wifiSSID = vm.wifiSSID;
    this.wifiPassword = vm.wifiPassword;
    this.credentialError = '';

    // 启动配网流程（生成 HUKS 密钥 + 自动填充系统 WiFi SSID）
    vm.startProvisioning().then(() => {
      this.wifiSSID = vm.wifiSSID;
    });
  }

  private syncOverlayFromViewModel(): void {
    const vm = this.overlayViewModel;
    this.overlayState = vm.provisioner.state;
    this.overlayError = vm.provisioner.errorMessage;
    this.overlayDeviceName = ProvisionHelper.formatDeviceDisplayName(
      vm.selectedDevice || vm.provisioner.discoveredDevice
    );
    this.overlayDeviceIp = ProvisionHelper.formatDeviceIP(
      vm.provisioner.provisionResult?.ip
    );
  }

  private isOverlayInputPhase(): boolean {
    const phase = ProvisionHelper.toDialogPhase(this.overlayState as ProvisionState);
    return phase === DialogPhase.INPUT;
  }

  private isOverlayProgressPhase(): boolean {
    const state = this.overlayState;
    return state === ProvisionState.CONNECTING ||
           state === ProvisionState.PROVISIONING ||
           state === ProvisionState.REGISTERING;
  }

  private shouldShowOverlayButtons(): boolean {
    return this.isOverlayInputPhase() || this.overlayState === ProvisionState.COMPLETED;
  }

  private closeOverlay(): void {
    this.clearOverlayTimers();
    this.overlayViewModel.cancelProvision();
    this.showOverlay = false;
  }

  private clearOverlayTimers(): void {
    if (this.overlayPollingTimer !== null) {
      clearInterval(this.overlayPollingTimer);
      this.overlayPollingTimer = null;
    }
  }

  private getOverlayTitle(): string {
    if (this.overlayState === ProvisionState.COMPLETED) return '配网成功';
    if (this.overlayState === ProvisionState.CONNECTING) return '正在连接设备';
    if (this.overlayState === ProvisionState.PROVISIONING) return '正在配网';
    if (this.overlayState === ProvisionState.REGISTERING) return '正在注册';
    return '添加新设备';
  }

  private getOverlayDescription(): string {
    if (this.isOverlayInputPhase()) return '通过蓝牙将设备接入家庭网络';
    if (this.overlayState === ProvisionState.COMPLETED) {
      return this.overlayDeviceIp !== '--'
        ? `设备已成功接入家庭网络，IP 地址: ${this.overlayDeviceIp}`
        : '设备已成功接入家庭网络';
    }
    return '';
  }

  private getOverlayProgressTitle(): string {
    switch (this.overlayState) {
      case ProvisionState.CONNECTING: return '正在建立蓝牙连接...';
      case ProvisionState.PROVISIONING: return '正在下发 WiFi 凭证与加密密钥...';
      case ProvisionState.REGISTERING: return '设备入网成功，正在向网关注册...';
      default: return '请稍候...';
    }
  }

  private getOverlayProgressSubtitle(): string {
    switch (this.overlayState) {
      case ProvisionState.CONNECTING:
        return this.overlayDeviceName
          ? `请保持 ${this.overlayDeviceName} 在有效范围内`
          : '请保持设备在有效范围内';
      case ProvisionState.PROVISIONING:
        return this.overlayDeviceName ? `设备: ${this.overlayDeviceName}` : '请稍候...';
      case ProvisionState.REGISTERING:
        return '请稍候...';
      default:
        return '';
    }
  }

  private getOverlayPrimaryLabel(): string {
    if (this.overlayState === ProvisionState.FAILED) return '重试';
    if (this.overlayState === ProvisionState.COMPLETED) return '完成';
    return '开始配网';
  }

  private isOverlayPrimaryEnabled(): boolean {
    if (this.overlayState === ProvisionState.FAILED) return true;
    if (this.overlayState === ProvisionState.COMPLETED) return true;
    return this.wifiSSID.trim().length > 0 && this.wifiPassword.length >= 8;
  }

  private async handleOverlayPrimaryAction(): Promise<void> {
    if (this.overlayState === ProvisionState.FAILED) {
      this.credentialError = '';
      this.overlayState = ProvisionState.IDLE;
      await this.overlayViewModel.retryProvision();
      this.syncOverlayFromViewModel();
    } else if (this.overlayState === ProvisionState.COMPLETED) {
      // 从扫描列表中移除已配网设备
      this.devices = this.devices.filter((d: ScanResult) => d.deviceId !== this.provisioningDeviceId);
      this.overlayViewModel.closeProvisionDialog();
      this.showOverlay = false;
    } else {
      // 校验凭据
      const validation: CredentialValidation = ProvisionHelper.validateWiFiCredential(
        this.wifiSSID, this.wifiPassword
      );
      if (!validation.valid) {
        this.credentialError = validation.errors[0];
        return;
      }

      this.credentialError = '';
      this.overlayViewModel.wifiSSID = this.wifiSSID;
      this.overlayViewModel.wifiPassword = this.wifiPassword;

      // 启动轮询同步状态到 @State
      this.overlayPollingTimer = setInterval(() => {
        this.syncOverlayFromViewModel();
        if (this.overlayState === ProvisionState.COMPLETED ||
            this.overlayState === ProvisionState.FAILED) {
          // 将在下面 await 后统一处理
        }
      }, 200);

      try {
        await this.overlayViewModel.confirmProvision();
      } finally {
        if (this.overlayPollingTimer !== null) {
          clearInterval(this.overlayPollingTimer);
          this.overlayPollingTimer = null;
        }
      }

      this.syncOverlayFromViewModel();
    }
  }

  // ============================================================
  // 设备类型 → 图标、颜色、标签
  // ============================================================

  private getDeviceIcon(deviceName: string): string {
    const type: string = BLEProvisioner.parseDeviceType(deviceName);
    switch (type) {
      case 'light':          return '💡';
      case 'door':           return '🚪';
      case 'air_conditioner': return '❄';
      case 'temp_humidity':  return '🌡';
      default:               return '?';
    }
  }

  private getDeviceColor(deviceName: string): string {
    const type: string = BLEProvisioner.parseDeviceType(deviceName);
    switch (type) {
      case 'light':          return '#FFF8E1';
      case 'door':           return '#E8F5E9';
      case 'air_conditioner': return '#E3F2FD';
      case 'temp_humidity':  return '#FCE4EC';
      default:               return '#F5F5F5';
    }
  }

  private getDeviceDisplayName(device: ScanResult): string {
    const type: string = BLEProvisioner.parseDeviceType(device.deviceName);
    const mac: string = BLEScanner.extractMacFromName(device.deviceName);
    const macSuffix: string = mac.length > 4 ? mac.substring(mac.length - 4) : mac;
    let chineseName: string;
    switch (type) {
      case 'light':           chineseName = '智能灯'; break;
      case 'door':            chineseName = '智能门锁'; break;
      case 'air_conditioner': chineseName = '智能空调'; break;
      case 'temp_humidity':   chineseName = '温湿度传感器'; break;
      default:                return device.deviceName;
    }
    return `${chineseName} (${macSuffix})`;
  }

  // ============================================================
  // 信号强度
  // ============================================================

  private getBarColor(rssi: number, barIndex: number): string {
    const count: number = this.getSignalBarCount(rssi);
    if (barIndex >= count) {
      return '#E8E8E8';
    }
    if (rssi >= -55)       return '#34C759';
    if (rssi >= -65)       return BLUE;
    if (rssi >= -75)       return '#FF9500';
    return '#FF3B30';
  }

  private getSignalBarCount(rssi: number): number {
    if (rssi >= -50) return 4;
    if (rssi >= -65) return 3;
    if (rssi >= -75) return 2;
    if (rssi >= -85) return 1;
    return 0;
  }
}
