// ============================================================
// common/security/SecurityProvider.ets
// TLS CA 根证书加载与校验管理器
//

//
// 核心职责:
//   1. 从 rawfile/certs/ca.crt 加载预置的 CA 根证书 (PEM)
//   2. 校验证书格式合法性
//   3. 提供 CA 证书内容供 HTTPS/WSS 连接使用
//   4. 验证服务端证书（委托系统层）
//
// 使用流程:
//   EntryAbility.onCreate():
//     await SecurityProvider.getInstance().loadCACertificate(context);
//     → NetworkService.init()
// ============================================================

import cert from '@ohos.security.cert';
import { BusinessError } from '@ohos.base';
import util from '@ohos.util';
import fileIo from '@ohos.file.fs';
import { Logger } from '../utils/Logger';
import { CertLoadResult, CertInfo } from './SecurityTypes';

const TAG = 'SecurityProvider';

/**
 * TLS / CA 证书管理器
 *
 * 单例模式。在 EntryAbility.onCreate() 中加载 CA 根证书，
 * 确保证书已写入应用沙箱文件后，将路径传递给 NetworkService
 * 和 WebSocketService 用于 HTTPS/WSS 的 TLS 服务端证书校验。
 */
export class SecurityProvider {
  private static instance: SecurityProvider;

  /** CA 根证书 PEM 内容 */
  private caCertPem: string = '';

  /** 是否已成功加载 CA 证书 */
  private isInitialized: boolean = false;

  /** CA 证书文件在沙箱中的路径（写入后供 @ohos.net.http / @ohos.net.webSocket 使用） */
  private caFilePath: string = '';

  /** 证书指纹缓存（用于快速校验） */
  private certFingerprint: string = '';

  private constructor() {
    // 私有构造函数，确保单例
  }

  /**
   * 获取单例
   */
  static getInstance(): SecurityProvider {
    if (!SecurityProvider.instance) {
      SecurityProvider.instance = new SecurityProvider();
    }
    return SecurityProvider.instance;
  }

  // ============================================================
  // CA 证书加载
  // ============================================================

  /**
   * 从 rawfile 加载预置的 CA 根证书
   *
   * 在 EntryAbility.onCreate() 中最先调用，确保网络通信前证书已就绪。
   *
   * @param context 应用上下文（用于 resourceManager 访问）
   * @param certPath 证书在 rawfile 中的路径，默认 'certs/ca.crt'
   * @returns 加载结果（含证书信息或错误详情）
   */
  async loadCACertificate(context: Context, certPath: string = 'certs/ca.crt'): Promise<CertLoadResult> {
    const result: CertLoadResult = {
      success: false,
      path: certPath,
    };

    try {
      // 1. 读取 rawfile 中的证书文件
      const rawData: Uint8Array = await context.resourceManager.getRawFileContent(certPath);
      const textDecoder = util.TextDecoder.create('utf-8');
      this.caCertPem = textDecoder.decodeToString(rawData, { stream: false });

      if (!this.caCertPem || this.caCertPem.trim().length === 0) {
        result.error = 'CA 证书文件内容为空';
        Logger.error(TAG, result.error);
        return result;
      }

      // 2. 验证证书格式 (PEM → Uint8Array)
      const textEncoder = util.TextEncoder.create('utf-8');
      const certData: Uint8Array = textEncoder.encodeInto(this.caCertPem);
      const certObject = await cert.createX509Cert({
        data: certData,
        encodingFormat: cert.EncodingFormat.FORMAT_PEM,
      });

      if (!certObject) {
        result.error = 'CA 证书格式无效：无法解析为 X.509 证书';
        Logger.error(TAG, result.error);
        return result;
      }

      // 3. 提取证书信息
      try {
        result.certInfo = this.extractCertInfo(certObject);
      } catch (_err) {
        // 证书信息提取失败不阻塞加载流程
        Logger.warn(TAG, '证书信息提取失败（不影响证书使用）');
      }

      this.isInitialized = true;
      result.success = true;

      Logger.info(TAG, `CA 证书加载成功 (${certPath})` +
        (result.certInfo ? `: ${result.certInfo.subject}` : ''));

    } catch (err) {
      const error = err as BusinessError;
      result.error = `CA 证书加载失败: ${error.message || String(err)}`;

      // 区分常见错误场景
      if (error.code === 900001) {
        result.error = `CA 证书文件不存在 (rawfile/${certPath})，请确保证书已放入项目`;
      } else if (error.code === 900002) {
        result.error = 'CA 证书读取被拒绝，请检查文件权限';
      }

      Logger.error(TAG, result.error);
    }

    return result;
  }

  // ============================================================
  // 证书访问
  // ============================================================

  /**
   * 获取 CA 证书 PEM 内容
   *
   * 供 TLS 配置使用。调用前需确保已成功加载。
   *
   * @returns CA 证书 PEM 字符串
   * @throws Error 如果 SecurityProvider 未初始化
   */
  getCACertPem(): string {
    this.ensureReady();
    return this.caCertPem;
  }

  /**
   * CA 证书是否已成功加载
   */
  isReady(): boolean {
    return this.isInitialized;
  }

  /**
   * 获取证书指纹（用于快速比较）
   */
  getFingerprint(): string {
    this.ensureReady();
    return this.certFingerprint;
  }

  /**
   * 将 CA 证书写入应用沙箱临时文件，返回绝对路径
   *
   * @ohos.net.http 和 @ohos.net.webSocket 的 caPath 参数要求
   * 文件系统路径，不能直接接受 PEM 字符串。
   * 此方法将已加载的 PEM 内容写入沙箱 temp 目录，
   * 并缓存路径供后续 getCaPath() 返回。
   *
   * @param context 应用上下文
   * @returns CA 证书文件的绝对路径
   */
  async ensureCaFile(context: Context): Promise<string> {
    this.ensureReady();

    if (this.caFilePath) {
      return this.caFilePath;
    }

    const filePath: string = context.tempDir + '/ca.crt';
    try {
      const file = fileIo.openSync(filePath, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
      fileIo.writeSync(file.fd, this.caCertPem);
      fileIo.closeSync(file);
      this.caFilePath = filePath;
      Logger.info(TAG, 'CA 证书已写入');
    } catch (err) {
      Logger.error(TAG, 'CA 证书写入失败');
      throw new Error(`CA 证书写入失败: ${err}`);
    }

    return this.caFilePath;
  }

  /**
   * 获取已写入沙箱的 CA 证书文件路径
   *
   * 必须在 ensureCaFile() 之后调用，否则返回空字符串。
   */
  getCaPath(): string {
    return this.caFilePath;
  }

  // ============================================================
  // 私有方法
  // ============================================================

  /**
   * 确保证书已加载
   */
  private ensureReady(): void {
    if (!this.isInitialized) {
      throw new Error('SecurityProvider 未初始化，请先调用 loadCACertificate(context)');
    }
  }

  /**
   * 从 cert 对象提取证书信息
   */
  private extractCertInfo(certObject: cert.X509Cert): CertInfo {
    let subject = '';
    let issuer = '';
    let notBefore = '';
    let notAfter = '';
    let serialNumber = '';

    const textDecoder = util.TextDecoder.create('utf-8');

    try {
      const subjectBlob = certObject.getSubjectName();
      subject = textDecoder.decodeToString(subjectBlob.data, { stream: false });
    } catch (_e) { /* ignore */ }
    try {
      const issuerBlob = certObject.getIssuerName();
      issuer = textDecoder.decodeToString(issuerBlob.data, { stream: false });
    } catch (_e) { /* ignore */ }
    try {
      notBefore = certObject.getNotBeforeTime();
    } catch (_e) { /* ignore */ }
    try {
      notAfter = certObject.getNotAfterTime();
    } catch (_e) { /* ignore */ }
    try {
      serialNumber = String(certObject.getSerialNumber());
    } catch (_e) { /* ignore */ }

    const fingerprint = `${subject}|${serialNumber}`;
    this.certFingerprint = fingerprint;

    return {
      subject: subject,
      issuer: issuer,
      notBefore: notBefore,
      notAfter: notAfter,
      serialNumber: serialNumber,
      fingerprint: fingerprint,
    };
  }
}
