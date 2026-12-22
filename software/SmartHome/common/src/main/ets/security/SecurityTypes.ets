// ============================================================
// common/security/SecurityTypes.ets
// 安全模块类型定义
//

//
// 定义安全模块的核心数据类型:
//   - TLS 配置参数
//   - 证书信息
//   - 加密算法标识常量
// ============================================================

/**
 * TLS 版本枚举
 */
export enum TLSVersion {
  /** TLS 1.2（最低要求） */
  V1_2 = 'TLSv1.2',
  /** TLS 1.3（优先使用） */
  V1_3 = 'TLSv1.3',
}

/**
 * 证书编码格式
 */
export enum CertEncodingFormat {
  PEM = 'PEM',
  DER = 'DER',
}

/**
 * 证书信息
 */
export interface CertInfo {
  /** 证书主题（Subject DN） */
  subject: string;
  /** 证书颁发者（Issuer DN） */
  issuer: string;
  /** 证书生效时间（ISO 8601） */
  notBefore: string;
  /** 证书过期时间（ISO 8601） */
  notAfter: string;
  /** 证书序列号 */
  serialNumber: string;
  /** 证书指纹（SHA-256） */
  fingerprint: string;
}

/**
 * TLS 会话信息
 */
export interface TLSSessionInfo {
  /** TLS 版本 */
  version: TLSVersion;
  /** 协商的加密套件 */
  cipherSuite: string;
  /** 服务端证书链 */
  serverCerts: CertInfo[];
  /** 握手完成时间 */
  handshakeTime: number;
}

/**
 * CA 证书加载结果
 */
export interface CertLoadResult {
  /** 是否成功 */
  success: boolean;
  /** 证书路径 */
  path: string;
  /** 证书信息 */
  certInfo?: CertInfo;
  /** 错误信息 */
  error?: string;
}

/**
 * 安全事件类型常量
 */
export class SecurityEventType {
  /** CA 根证书加载成功 */
  static readonly CERT_LOADED: string = 'CERT_LOADED';
  /** TLS 握手完成 */
  static readonly TLS_HANDSHAKE: string = 'TLS_HANDSHAKE';
  /** TLS 错误 */
  static readonly TLS_ERROR: string = 'TLS_ERROR';
  /** HUKS 密钥生成完成 */
  static readonly HUKS_KEY_GEN: string = 'HUKS_KEY_GEN';
  /** HUKS 密钥已导入 TEE */
  static readonly HUKS_KEY_IMPORTED: string = 'HUKS_KEY_IMPORTED';
  /** HUKS 密钥已删除 */
  static readonly HUKS_KEY_DELETED: string = 'HUKS_KEY_DELETED';
}
