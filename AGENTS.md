# Codebase Guidelines

Lints, tests and CI enforce most conventions; their failure messages say what to do. This file holds only what they cannot check.

## DoubbleVision

This is the fork `trieloff/bb`. Its core work is DoubbleVision (earlier: bb Vision), the native SwiftUI bb app for Apple Vision Pro, iPhone, iPad, Mac and Apple Watch. The rest of the repository is upstream bb.

- Remotes: `origin` is the fork, `upstream` is `get-bb/bb`. Push and open pull requests on the fork; go to `get-bb/bb` only when asked.
- `main` is upstream's `main` plus the app as of its last TestFlight release. Work since then comes together in `merge/after`. Start there, even if your worktree was made from `main` (`git fetch origin && git switch -c feat/<name> origin/merge/after`), and open your pull request into `merge/after`.
- A coordinator joins the pull requests and makes the releases, so don't join your own. Take yours out of draft once it's done, and see that its checks are green: then it's in the next build.
- Many agents share the Mac this is built on. Run there only the tests of what you changed, as "Working side by side" in the app's README says. GitHub runs the rest.
- Read `apps/vision/README.md` first. It covers features, plugins, building, testing, TestFlight and the bridge to the web app.

| Path                           | What it has                                                    |
| ------------------------------ | -------------------------------------------------------------- |
| `apps/vision/Sources/Vision`   | Windows on Apple Vision Pro                                    |
| `apps/vision/Sources/Handheld` | Windows on iPhone, iPad and Mac                                |
| `apps/vision/Sources/*`        | Shared by all, by topic: `Tabs`, `Conversation`, `Composer`, … |
| `apps/vision/Watch`, `Widgets` | Watch app; widgets and Live Activity                           |
| `apps/vision/push`             | bb plugin that updates widgets and Live Activity               |
| `apps/vision/Tests`, `UITests` | Tests; run them with `Scripts/test.mjs`                        |
| `apps/vision/project.yml`      | Source of the Xcode project (XcodeGen)                         |
| `packages/vision-timeline`     | TypeScript that prepares a thread's timeline for the app       |
| `packages/mobile-bridge`       | Protocol between the web app and the native apps               |

The app also relies on plugins in repositories of their own; [README.md](README.md#doubblevision) lists them.

## Code And Contracts

- When renaming a domain concept, search project-wide for stale names in variables, files, query keys, constants, tests, and docs; TypeScript only catches type references.
- Parse and validate data at system boundaries, then pass typed values internally. Restrict `unknown` and `as X` casts to genuinely unknowable boundaries and narrow immediately.
- Keep one-off types local; share types only for real cross-package contracts.
- Optional or nullable fields must represent meaningful absence. Fill defaults once at the server boundary and pass explicit values through internal routes, commands, and persisted events.
- Delete accepted-but-ignored route or command fields, or implement them end to end.

## Server And Daemon

- The server owns product policy: defaults, instructions, manager behavior, tool lists, and thread behavior. The host daemon owns host-local primitives, provider translation, runtime/session management, and workspace execution. Return raw host-local data from the daemon and assemble product behavior on the server.

## CLI And Plugin API

- Before planning or changing Plugin SDK Next, read [the SDK decisions](docs/plugin-sdk-framework/decisions.md). Flag conflicts for agreement before reversing a decision.
- Every end-user feature must also be usable through the SDK and `bb` CLI; ship them with the UI and document them in the in-CLI guide (`packages/templates/src/templates/bb-guide-*.md`) or the owning plugin's skill.
- Keep a skill's `SKILL.md` to what most tasks need, and put new detail in the `references/` file it belongs to. The `skill-creator` skill has the rules.
- A plugin API that performs a core action must be the path core uses for that action: extract core's implementation and route core's controls, shortcuts, and the API through it. If core cannot use the API, it is not ready to ship.

## Data Access

- Use targeted `WHERE`/`JOIN` queries instead of loading all rows and filtering in JavaScript. Add indexes only when a query needs them.

## Build And Test

- Run builds, typechecks, and tests through Turbo so dependencies build first: `pnpm exec turbo run <task> --filter=<package name>` (add `-- <paths>` for specific test files). Lint with `pnpm exec oxlint <paths>`, format with `pnpm exec oxfmt <paths>`, and run `node scripts/check-repo-rules.mjs`.
- Test plausible failure modes; skip trivial getters/setters and framework wiring.

## Issues, Pull Requests, And Operations

- End every agent-created issue and PR body with `> AGENT GENERATED`; use `.github/PULL_REQUEST_TEMPLATE.md` for PRs.
- Never tail the production bb connect gate (`bb-connect`) with `wrangler tail` or live logs: attaching resets its Durable Objects and drops every tunnel. Query stored Workers Logs or the GraphQL Analytics API, or reproduce against `bb-connect-staging`.
