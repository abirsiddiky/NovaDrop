/**
 * Cross-browser WebExtension API shim providing a unified Promise-based
 * interface across Chrome, Edge, Brave, and Firefox.
 */

const isFirefox =
  typeof navigator !== "undefined" &&
  String(navigator.userAgent || "").includes("Firefox/");
const raw =
  isFirefox && typeof globalThis.browser !== "undefined"
    ? globalThis.browser
    : globalThis.chrome || globalThis.browser;
const isPromiseNative = isFirefox && typeof globalThis.browser !== "undefined";

function promisify(target, methodName) {
  return (...args) => {
    if (!target || typeof target[methodName] !== "function") {
      return Promise.reject(new Error(`WebExtension API unavailable: ${methodName}`));
    }
    if (isPromiseNative) {
      return Promise.resolve(target[methodName](...args));
    }
    return new Promise((resolve, reject) => {
      try {
        target[methodName](...args, (result) => {
          const err = raw.runtime && raw.runtime.lastError;
          if (err) {
            reject(new Error(err.message || String(err)));
          } else {
            resolve(result);
          }
        });
      } catch (e) {
        reject(e);
      }
    });
  };
}

export const ext = {
  raw,
  runtime: {
    onInstalled: raw?.runtime?.onInstalled,
    onStartup: raw?.runtime?.onStartup,
    onMessage: raw?.runtime?.onMessage,
    getURL: (p) => raw.runtime.getURL(p),
    getManifest: () => (raw?.runtime?.getManifest ? raw.runtime.getManifest() : { version: "0.4.0" }),
    sendNativeMessage: promisify(raw?.runtime, "sendNativeMessage"),
    sendMessage: promisify(raw?.runtime, "sendMessage"),
    openOptionsPage: promisify(raw?.runtime, "openOptionsPage"),
  },
  downloads: {
    onCreated: raw?.downloads?.onCreated,
    onDeterminingFilename: raw?.downloads?.onDeterminingFilename,
    search: promisify(raw?.downloads, "search"),
    cancel: promisify(raw?.downloads, "cancel"),
    erase: promisify(raw?.downloads, "erase"),
    download: promisify(raw?.downloads, "download"),
  },
  cookies: {
    getAll: promisify(raw?.cookies, "getAll"),
  },
  storage: {
    syncGet: promisify(raw?.storage?.sync, "get"),
    syncSet: promisify(raw?.storage?.sync, "set"),
    localGet: promisify(raw?.storage?.local, "get"),
    localSet: promisify(raw?.storage?.local, "set"),
    onChanged: raw?.storage?.onChanged,
  },
  contextMenus: {
    onClicked: raw?.contextMenus?.onClicked,
    removeAll: promisify(raw?.contextMenus, "removeAll"),
    create: (props) => {
      try {
        raw.contextMenus.create(props, () => {
          void raw.runtime?.lastError;
        });
      } catch (_) {}
    },
  },
  action: {
    setIcon: promisify(raw?.action, "setIcon"),
    setBadgeText: promisify(raw?.action, "setBadgeText"),
    setBadgeBackgroundColor: promisify(raw?.action, "setBadgeBackgroundColor"),
  },
  tabs: {
    create: promisify(raw?.tabs, "create"),
    query: promisify(raw?.tabs, "query"),
  },
  scripting: {
    executeScript: promisify(raw?.scripting, "executeScript"),
  },
  alarms: {
    onAlarm: raw?.alarms?.onAlarm,
    create: (name, info) => {
      try {
        raw?.alarms?.create?.(name, info);
      } catch (_) {}
    },
  },
};
