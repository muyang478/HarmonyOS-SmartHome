// ============================================================
// common 模块统一入口 —— 集中导出所有公共 API
// ============================================================

// ---- Network Types ----
export {
  ApiResponse,
  DeviceListResponse,
  DeviceInfo,
  DeviceActionRequest,
  DeviceActionResponse,
  DeviceRegisterRequest,
  DeviceRegisterResponse,
  WSSEvent,
  WSSEventData,
  RequestContext,
  NetworkMode,
  IoTDADeviceItem,
  IoTDADeviceListResponse,
  IoTDAPageInfo,
  IoTDAShadowResponse,
  IoTDAShadowItem,
  IoTDAShadowReported,
  IoTDACommandResponse,
  CloudDeviceState,
  IAMTokenResponse,
} from './network/NetworkTypes';

// ---- Network Services ----
export { NetworkService } from './network/NetworkService';
export { ApiEndpoints } from './network/ApiEndpoints';
export { RequestInterceptor } from './network/RequestInterceptor';
export { ResponseInterceptor, NetworkError } from './network/ResponseInterceptor';
export { WebSocketService } from './network/WebSocketService';
export { WSSEventHandler } from './network/WSSEventHandler';
export { GatewayDiscoverer } from './network/GatewayDiscoverer';
export { GatewayInfo } from './network/GatewayDiscoverer';
export { CloudApiService } from './network/CloudApiService';
export { CloudNetworkDetector } from './network/CloudNetworkDetector';

// ---- ThingModel ----
export { PropertyBag } from './thingmodel/PropertyBag';
export { ThingModelRegistry, TSLParseError } from './thingmodel/ThingModelRegistry';
export { ThingModelParser } from './thingmodel/ThingModelParser';
export { ComponentMapper } from './thingmodel/ComponentMapper';
export { ComponentType } from './thingmodel/ComponentMapper';
export { DeviceDetailHelper } from './thingmodel/DeviceDetailHelper';
export { PropertyGroups } from './thingmodel/DeviceDetailHelper';
export { GroupLabels } from './thingmodel/DeviceDetailHelper';
export { PropertyOverride } from './thingmodel/DeviceDetailHelper';
export { ServiceInvoker } from './thingmodel/ServiceInvoker';
export { ValidationResult } from './thingmodel/ServiceInvoker';
export { ValidationError } from './thingmodel/ServiceInvoker';
export {
  ThingModelDef,
  PropertyDef,
  PropertyType,
  PropertyRW,
  EnumOption,
  ServiceDef,
  EventDef,
  ParamDef,
  EventFieldDef,
} from './thingmodel/ThingModelTypes';

// ---- Security ----
export { SecurityProvider } from './security/SecurityProvider';
export { CryptoUtil } from './security/CryptoUtil';
export { HuksKeyManager } from './security/HuksKeyManager';
export { GeneratedKey } from './security/HuksKeyManager';
export { SecurityEventBus } from './security/SecurityEventBus';
export { SecurityLogEntry, SecurityLogLevel } from './security/SecurityLogEntry';
export {
  TLSVersion,
  CertEncodingFormat,
  CertInfo,
  CertLoadResult,
  TLSSessionInfo,
  SecurityEventType,
} from './security/SecurityTypes';

// ---- BLE ----
export { BLECharacteristics } from './ble/BLECharacteristics';
export { BLEScanner, isBluetoothEnabled } from './ble/BLEScanner';
export { BLEConnector } from './ble/BLEConnector';
export { BLEProvisioner } from './ble/BLEProvisioner';
export { ProvisionState } from './ble/BLEProvisioner';
export { ProvisionHelper } from './ble/ProvisionHelper';
export { DialogPhase } from './ble/ProvisionHelper';
export { CredentialValidation } from './ble/ProvisionHelper';
export {
  ScanResult,
  ProvisionData,
  ProvisionResult,
  WiFiCredential,
} from './ble/BLETypes';

// ---- Utils ----
export {
  EventHub,
  DeviceEvents,
  GatewayEvents,
  GlobalEvents,
  CloudEvents,
  DeviceStateChangedData,
  DeviceStatusChangedData,
  DeviceInitialSyncData,
  DeviceRegisteredData,
  DeviceRemovedData,
  DeviceUpdatedData,
  ToastData,
  GlobalErrorData,
  GatewayDiscoveredData,
  CloudNetworkModeChangedData,
} from './utils/EventHub';
export { Logger, LogLevel } from './utils/Logger';
export { TimeUtil } from './utils/TimeUtil';
export { UUIDUtil } from './utils/UUIDUtil';

// ---- Repository ----
export { UserPreferenceStore } from './repository/UserPreferenceStore';
export { DeviceRepository } from './repository/DeviceRepository';
export {
  StorageKeys,
  UserPreferences,
  StoreResult,
  DeviceCacheEntry,
  DeviceCacheMap,
} from './repository/RepositoryTypes';
