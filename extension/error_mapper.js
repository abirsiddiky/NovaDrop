/**
 * Pure error-classification module mapping Chrome/Firefox native messaging
 * rejections and nmhost replies into honest, user-facing messages and hints.
 * Shared between extension/background.js and plain-Node unit tests.
 */

export const VIDEO_ERROR_MESSAGES = Object.freeze({
  HOST_MISSING: "NovaDrop is not installed correctly (native host not found)",
  DAEMON_NOT_RUNNING: "NovaDrop app is not running",
  TIMEOUT: "Request timed out",
  UNKNOWN: "Could not open video in NovaDrop",
});

/**
 * Classifies an error or non-ok reply from native messaging / nmhost.
 *
 * @param {object|Error|string|null|undefined} input
 * @returns {{ kind: string, message: string, hint: string, rawError: string }}
 */
export function mapVideoActionError(input) {
  let code = "";
  let rawError = "";

  if (typeof input === "string") {
    rawError = input.trim();
  } else if (input instanceof Error) {
    rawError = String(input.message || input).trim();
  } else if (input && typeof input === "object") {
    code = String(input.error || "").trim();
    rawError = String(input.detail || input.rawError || input.error || "").trim();
  }

  const lower = `${code} ${rawError}`.toLowerCase();

  // 1. Native messaging host missing or forbidden (chrome.runtime.lastError).
  if (
    lower.includes("native messaging host not found") ||
    lower.includes("specified native messaging host not found") ||
    lower.includes("access to the specified native messaging host is forbidden") ||
    lower.includes("host_not_found") ||
    lower.includes("host not found") ||
    lower.includes("native host has exited")
  ) {
    return {
      kind: "host_missing",
      message: VIDEO_ERROR_MESSAGES.HOST_MISSING,
      hint: "Open NovaDrop Options -> Browser and click Repair.",
      rawError: rawError || code || "native_host_not_found",
    };
  }

  // 2. Request timed out (15s extension wait or 10s nmhost HTTP client).
  if (
    code === "request_timeout" ||
    lower.includes("request_timeout") ||
    lower.includes("timed out") ||
    lower.includes("timeout") ||
    lower.includes("deadline exceeded")
  ) {
    return {
      kind: "timeout",
      message: VIDEO_ERROR_MESSAGES.TIMEOUT,
      hint: "Check that NovaDrop is responsive and try again.",
      rawError: rawError || code || "request_timeout",
    };
  }

  // 3. Daemon unreachable (novadropd not running).
  if (
    code === "daemon_unreachable" ||
    lower.includes("daemon_unreachable") ||
    lower.includes("connection refused") ||
    lower.includes("unreachable")
  ) {
    return {
      kind: "daemon_unreachable",
      message: VIDEO_ERROR_MESSAGES.DAEMON_NOT_RUNNING,
      hint: "Start NovaDrop and click the button again.",
      rawError: rawError || code || "daemon_unreachable",
    };
  }

  // 4. Fallback: surface the actual raw error without hiding it behind "unreachable".
  return {
    kind: "error",
    message: rawError || VIDEO_ERROR_MESSAGES.UNKNOWN,
    hint: "Open Details to inspect the error log.",
    rawError: rawError || code || "unknown_error",
  };
}
