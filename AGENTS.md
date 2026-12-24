<!-- From https://revision.studio/usage.md, version 5683e378. -->
## This studio

revision.studio is Tim Caswell's personal studio: every project is his own game or app, made with his coding agents. revision serves them.

- Games and apps are free on the web, each with a real page explaining it. A $0.99 store build supports the work; it's not a gate. Repositories are mostly public.
- You're trusted as Tim: read owner data, back up and send feedback without asking, then tell him. Ask before pushing to main or changing who can see something.
- `git push revision` always deploys; GitHub is never the deploy source.
- Use SQL actions by default, including for new projects. Verso, Tim's own language, is an opt-in alpha, and projects can't pin a Verso version: in a Verso project, check https://revision.studio/usage/changes.md for "Verso, breaking" each session and back up main before a migration.
- Don't build players, devices, friends or feedback into an app: feedback is `/_revision/feedback.js` (https://revision.studio/usage/telemetry.md), and revision will provide the rest.

## Live preview

Keep this section from `https://revision.studio/usage.md` in `AGENTS.md`, with the project's own instructions outside it. On first use or a version warning, follow https://revision.studio/usage/setup.md. Start or reuse the live preview before editing, share its `<project>---<id>.revision.site` address, and check the latest save is served before saying it works.

## What always holds

- Serve from `site/`, with no build step, bundler or npm packages.
- Every page registers revision's service worker from the first commit; anything touched behaves like an app on a phone.
- Test what matters in a real browser after a save. Sign-in counts only once a person has clicked through it.
- Every action checks who may call it and what they may read or change.
- Keep the code within its budget, and secrets out of what's served and out of chat.
- When revision gets in the way, send Tim a note, then tell him.
- Move older projects toward this shape: propose it during related work, never silently.

## Read these when they're needed

Fetch only relevant guides with `curl -fsSL` before the work.

- https://revision.studio/usage/setup.md for installation or updating these notes.
- https://revision.studio/usage/preview.md for sessions, sign-in, worktrees and verification.
- https://revision.studio/usage/cloud.md for short-lived sessions with `--once`.
- https://revision.studio/usage/config.md for public files and configuration.
- https://revision.studio/usage/deploy.md before publishing, and for store builds.
- https://revision.studio/usage/build.md for TypeScript, JSX, Markdown and versions.
- https://revision.studio/usage/offline.md for service workers, safe updates and older projects.
- https://revision.studio/usage/phone.md for touch and installation.
- https://revision.studio/usage/data.md for SQL and sign-in.
- https://revision.studio/usage/verso.md for Verso, including offline writes.
- https://revision.studio/usage/multiplayer.md for rooms and peers.
- https://revision.studio/usage/editor.md for a site's own editor and MCP for ChatGPT.
- https://revision.studio/usage/telemetry.md for sending usage data or game logs, and players' feedback.
- https://revision.studio/usage/practices.md for feedback and the code budget.
- https://revision.studio/usage/changes.md for recent changes since your last check.
- https://revision.studio/usage/all.md for the full reference on request.

## This project

- Revision serves only `site/`. The homepage allows browser zoom. The Flutter game at `/app/` handles its own gestures like a native app.
- `tv/` is the main Flutter project for web, Android TV, phones, tablets and macOS. Rebuild with `sh tv/tool/web.sh` after source changes.
  Commit the generated `site/app/` output. Never edit it directly. The homepage worker skips `app/`, which has its own scoped worker.
- `src/` is the retired TypeScript implementation and `legacy/` the 2010 prototype. Keep both outside the published root.
- The Dart and TypeScript engines should play identically. After changes to the rules or computer lords, update both,
  regenerate `tv/test/parity_expected.json` with `node tv/tool/parity.ts > tv/test/parity_expected.json` and run `flutter test` in `tv/`.
- Support the iPad mini 4 (Safari 15.8). Avoid newer browser features without a fallback.
- Finished local games are recorded by `tv/lib/ui/play.dart` and sent to the `submit-play` action in `site/_sql/` while sharing is on:
  by default on the web, and in the apps only after a yes, which a test build asks for once. Online games aren't recorded.
  Nothing typed is ever sent, by play, feedback or online game: https://revision.studio/usage/privacy.md.
  Read them with `node agent.mjs --sql conquest plays '{"after": 0}'`. If a play starts to hold anything more, change the words in
  `sharingSends`, `site/privacy.md` (copied to `tv/assets/privacy.md`) and the store listing's data safety notes with it.
