// Tauri's JavaScript API as injected into the page by the `tauri` crate and its plugins
// (`app.withGlobalTauri` in tauri.conf.json). Using the injected copy instead of the
// @tauri-apps/* npm packages means the JS always matches the Rust crates it talks to, so
// there are no npm and Cargo versions to keep in step. Only what the app uses is typed here.

export type UnlistenFn = () => void;

export interface Event<T> {
  event: string;
  id: number;
  payload: T;
}

interface CloseRequestedEvent {
  preventDefault(): void;
}

/** Physical (device) pixels; divide by devicePixelRatio for CSS pixels. */
interface PhysicalPosition {
  x: number;
  y: number;
}

export type DragDropEvent =
  | { type: 'enter'; paths: string[]; position: PhysicalPosition }
  | { type: 'over'; position: PhysicalPosition }
  | { type: 'drop'; paths: string[]; position: PhysicalPosition }
  | { type: 'leave' };

interface OpenDialogOptions {
  title?: string;
  defaultPath?: string;
  directory?: boolean;
  multiple?: boolean;
  filters?: { name: string; extensions: string[] }[];
}

interface AskDialogOptions {
  title?: string;
  kind?: 'info' | 'warning' | 'error';
}

interface TauriGlobal {
  core: { invoke<T>(cmd: string, args?: Record<string, unknown> | Uint8Array): Promise<T> };
  event: { listen<T>(event: string, handler: (e: Event<T>) => void): Promise<UnlistenFn> };
  window: {
    getCurrentWindow(): {
      onCloseRequested(handler: (e: CloseRequestedEvent) => void | Promise<void>): Promise<UnlistenFn>;
      destroy(): Promise<void>;
    };
  };
  webview: {
    getCurrentWebview(): { onDragDropEvent(handler: (e: Event<DragDropEvent>) => void): Promise<UnlistenFn> };
  };
  dialog: {
    open(options?: OpenDialogOptions): Promise<string | string[] | null>;
    ask(message: string, options?: AskDialogOptions): Promise<boolean>;
  };
}

declare global {
  interface Window {
    __TAURI__: TauriGlobal;
  }
}

// Looked up on each call rather than at import time, so the module can load before the
// global exists (it is injected before page scripts run, but tests swap in a fake).
const tauri = () => window.__TAURI__;

export const invoke = <T>(cmd: string, args?: Record<string, unknown> | Uint8Array) => tauri().core.invoke<T>(cmd, args);
export const listen = <T>(event: string, handler: (e: Event<T>) => void) => tauri().event.listen<T>(event, handler);
export const getCurrentWindow = () => tauri().window.getCurrentWindow();
export const getCurrentWebview = () => tauri().webview.getCurrentWebview();
export const open = (options?: OpenDialogOptions) => tauri().dialog.open(options);
export const ask = (message: string, options?: AskDialogOptions) => tauri().dialog.ask(message, options);
