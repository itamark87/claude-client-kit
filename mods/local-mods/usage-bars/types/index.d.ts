export type Limit = { kind: string; percentUsed: number; resetsAt?: string }
export type Usage = { limits: Limit[]; now: number }

declare module 'claude-code' {
  interface PluginState {
    'usage-bars': { usage: Usage; isHidden: boolean; isCollapsed: boolean }
  }
}
