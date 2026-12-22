// From /_revision/sql.d.ts, version 0dbe3e4d.
// The types of what revision gives a page. Keep this file in the project, and
// point TypeScript at it in tsconfig.json:
//   "include": [..., "revision.d.ts"]       for window.appUpdate, on every page
//   "paths": { "/_revision/*.js": ["./revision.d.ts"] }   for sql.js, user.js, notify.js, sharing.js and feedback.js
// peer.js and Verso's server.js have types of their own: give each its own entry in "paths".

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

/** Device notifications from /_revision/notify.js. Call turnOn directly from a tap. */
export function notifications(): Promise<"on" | "off" | "denied" | "unsupported">;
export function turnOn(): Promise<"on" | "denied" | "unsupported">;
export function turnOff(): Promise<void>;

/** From /_revision/sharing.js: whether the app may send Tim a record of how it's used. */
export const sharing: {
  /** Whether to send now: the person's choice, or on except in a store build. Ask just before sending. */
  readonly on: boolean;
  /** What the person chose, or null if they haven't. */
  readonly choice: boolean | null;
  /** Which build this is. A native app says with `globalThis.revisionChannel`, "test" or "store". */
  readonly channel: "web" | "test" | "store";
  /** Keeps the person's choice on this device. False if it lasts only as long as this page. */
  set(on: boolean): boolean;
};

/** One of Tim's answers to a note sent with feedback.js. */
export interface FeedbackReply {
  id: string;
  /** The note it answers, and the start of what that said. */
  note: string;
  asked: string;
  at: string;
  text: string;
}

/** From /_revision/feedback.js: a note to Tim from the person using the app, and his answers. Never throws. */
export const feedback: {
  /** Sends a note, with a rating where there's a natural end, and the play it's about. */
  send(
    text: string,
    options?: { rating?: 1 | 2 | 3 | 4 | 5; play?: string },
  ): Promise<{ ok: true; id: string } | { ok: false; error: string }>;
  /** Answers to this person's notes that they haven't heard, oldest first: only for someone signed in, or on this device. */
  replies(): Promise<FeedbackReply[]>;
  /** Says these answers were shown, so they aren't again. */
  heard(ids: readonly string[]): Promise<void>;
};

declare global {
  /** Which build a native app's page is in, set before its scripts run. */
  var revisionChannel: "test" | "store" | undefined;
  /** Where a native app's own copy of feedback.js sends, such as "https://craft.revision.studio". */
  var revisionOrigin: string | undefined;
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
    addEventListener(
      type: string,
      listener: EventListenerOrEventListenerObject | null,
      options?: boolean | AddEventListenerOptions,
    ): void;
  }
  /** Only on revision: `window.appUpdate?.` elsewhere. */
  var appUpdate: AppUpdate | undefined;
}
