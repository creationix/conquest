// From /_revision/peer.d.ts, version 9ed4c5a9.
// The types of /_revision/peer.js. Keep this file in the project, and point
// TypeScript at it in tsconfig.json:
//   "paths": { "/_revision/peer.js": ["./peer.d.ts"] }

type Handler = (...args: any[]) => void;

/** What went wrong: `error.type` says which. */
export interface PeerError extends Error {
  type: "peer-unavailable" | "unavailable-id" | "connection-failed" | "server-error" | "not-open-yet";
}

/** A connection to one other page, for data. */
export declare class DataConnection {
  /** The other page's id. */
  readonly peer: string;
  readonly label: string;
  readonly metadata: unknown;
  readonly connectionId: string;
  /** Whether data can be sent. */
  readonly open: boolean;
  on(type: "open" | "close", handler: () => void): this;
  on(type: "data", handler: (data: unknown) => void): this;
  on(type: "error", handler: (error: PeerError | Error) => void): this;
  on(type: string, handler: Handler): this;
  off(type: string, handler: Handler): this;
  once(type: string, handler: Handler): this;
  /** Objects and strings go as JSON; an ArrayBuffer, typed array or Blob as bytes. */
  send(data: unknown): void;
  close(): void;
}

export interface PeerOptions {
  iceServers?: RTCIceServer[];
}

/** This page, as others can reach it. */
export declare class Peer {
  constructor(id?: string, options?: PeerOptions);
  constructor(options?: PeerOptions);
  /** This page's id, once it's open. */
  readonly id: string | null;
  readonly open: boolean;
  readonly disconnected: boolean;
  readonly destroyed: boolean;
  /** Connections by the other page's id. */
  readonly connections: Record<string, DataConnection[]>;
  on(type: "open", handler: (id: string) => void): this;
  on(type: "connection", handler: (conn: DataConnection) => void): this;
  on(type: "disconnected", handler: (id: string | null) => void): this;
  /** Back with its id after a "disconnected". */
  on(type: "reconnected", handler: (id: string) => void): this;
  on(type: "close", handler: () => void): this;
  on(type: "error", handler: (error: PeerError) => void): this;
  on(type: string, handler: Handler): this;
  off(type: string, handler: Handler): this;
  once(type: string, handler: Handler): this;
  connect(id: string, options?: { label?: string; metadata?: unknown }): DataConnection;
  /** Leaves the server, keeping open connections; reconnect() comes back with the same id. */
  disconnect(): void;
  reconnect(): void;
  /** Closes every connection, and lets the id go at once. */
  destroy(): void;
}

export default Peer;
