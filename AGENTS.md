<!-- From https://revision.studio/usage.md, version 3b65559b. -->
## Live preview

Keep this section from `https://revision.studio/usage.md` in `AGENTS.md`. Preserve the owner's instructions. On first use or a version warning, follow setup below. Start or reuse the live preview before editing. Share its `<project>---<id>.revision.site` URL and verify the latest save before reporting success.

Keep the existing public root, build and backend. Keep private files and secrets out of public paths and chat. Get permission before pushing, changing access or sending feedback. For new apps use `site/`, no build step and the service worker from the first page. Test in a browser.

Use SQL actions by default, including for new projects. Verso is an opt-in alpha. Hosted projects can't pin a Verso version. Updates can break unchanged apps. Explain this and get explicit consent before enabling it. Check caller permissions in every entry.

## Read these when they're needed

Fetch only relevant guides with `curl -fsSL` before the work.

- https://revision.studio/usage/setup.md for installation or updating these notes.
- https://revision.studio/usage/preview.md for sessions, sign-in, worktrees and verification.
- https://revision.studio/usage/cloud.md for short-lived sessions with `--once`.
- https://revision.studio/usage/config.md for public files and configuration.
- https://revision.studio/usage/deploy.md before publishing.
- https://revision.studio/usage/build.md for TypeScript, JSX, Markdown and versions.
- https://revision.studio/usage/offline.md for apps, service workers and safe updates.
- https://revision.studio/usage/phone.md for touch and installation.
- https://revision.studio/usage/data.md for SQL and sign-in.
- https://revision.studio/usage/verso.md for Verso, including offline writes.
- https://revision.studio/usage/multiplayer.md for rooms and peers.
- https://revision.studio/usage/editor.md for editing drafts.
- https://revision.studio/usage/practices.md for code budgets and feedback.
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
