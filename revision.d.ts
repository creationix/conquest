// From /_revision/sql.d.ts, version ccee931c.
// The types of what revision gives a page. Keep this file in the project, and
// point TypeScript at it in tsconfig.json:
//   "include": [..., "revision.d.ts"]       for window.appUpdate, on every page
//   "paths": { "/_revision/sql.js": ["./revision.d.ts"] }   for imports of sql.js

/** What an action answered: the rows of its last statement, and what it changed. */
export interface Answer<Row = Record<string, unknown>> {
  rows: Row[];
  changes: number;
  lastInsertRowid: number;
}

/** Someone signed in to this app: an id that's theirs here only, and what to show for them. */
export interface User {
  id: string;
  name: string;
  picture?: string;
  /** What they signed in with, such as "github". */
  provider?: string;
}

/** What a call throws: the action's own refusal, a need to sign in, or what went wrong. */
export interface ActionError extends Error {
  status: number;
  signIn: boolean;
  refused: boolean;
}

/** Runs the project's action, and returns its rows. */
export function sql<Row = Record<string, unknown>>(
  name: string,
  params?: Record<string, unknown>,
): Promise<Row[]>;
/** Runs the project's action, and returns everything it answered. */
export function run<Row = Record<string, unknown>>(
  name: string,
  params?: Record<string, unknown>,
): Promise<Answer<Row>>;
/** Who's signed in to this app, or null. */
export function user(): Promise<User | null>;
/** Sends the browser to sign in, and back to `next`, this page unless said. */
export function signIn(next?: string): void;
export function signOut(): Promise<void>;

declare global {
  /** An "updatefound" event: there's a newer version of the app than the page's. */
  interface AppUpdateEvent extends Event {
    readonly oldVersion: string;
    readonly newVersion: string;
  }
  interface AppUpdate extends EventTarget {
    /** The version the page was loaded as. */
    readonly current: string;
    /** The newer version there is, or null. */
    readonly waiting: string | null;
    onupdatefound: ((event: AppUpdateEvent) => void) | null;
    /** Looks for a newer version now. Resolves to the one waiting, or null. */
    update(): Promise<string | null>;
    /** Gets the newer version, and reloads the page to it. */
    reload(): Promise<void>;
    /**
     * Resolves once revision's service worker keeps a whole version of the app
     * on the device, so it opens with no network. Never, without that worker.
     */
    readonly offlineReady: Promise<void>;
    addEventListener(
      type: "updatefound",
      listener: (event: AppUpdateEvent) => void,
      options?: boolean | AddEventListenerOptions,
    ): void;
  }
  /** Only on revision: `window.appUpdate?.` elsewhere. */
  var appUpdate: AppUpdate | undefined;
}
