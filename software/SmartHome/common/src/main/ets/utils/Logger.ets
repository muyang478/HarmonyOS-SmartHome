// ============================================================
// common/utils/Logger.ets
// 统一日志工具
//
// 封装 console 方法，提供 TAG 标记和级别过滤能力。
// 生产环境可通过 setLevel() 控制日志输出级别。
// ============================================================

export enum LogLevel {
  DEBUG = 0,
  INFO  = 1,
  WARN  = 2,
  ERROR = 3,
  NONE  = 4,
}

export class Logger {
  private static currentLevel: LogLevel = LogLevel.INFO;

  static setLevel(level: LogLevel): void {
    Logger.currentLevel = level;
  }

  static debug(tag: string, msg: string): void {
    if (Logger.currentLevel <= LogLevel.DEBUG) {
      console.debug(`[${tag}] ${msg}`);
    }
  }

  static info(tag: string, msg: string): void {
    if (Logger.currentLevel <= LogLevel.INFO) {
      console.info(`[${tag}] ${msg}`);
    }
  }

  static warn(tag: string, msg: string): void {
    if (Logger.currentLevel <= LogLevel.WARN) {
      console.warn(`[${tag}] ${msg}`);
    }
  }

  static error(tag: string, msg: string): void {
    if (Logger.currentLevel <= LogLevel.ERROR) {
      console.error(`[${tag}] ${msg}`);
    }
  }
}
