# AGENTS.md

Guidance for AI agents (and humans) working in this repository.

## What this project is

`improved-yarn-audit` is a small CLI wrapper around `yarn audit` (Yarn 1
Classic) and `yarn npm audit` (Yarn 4 Berry) that fixes their usability
problems in CI pipelines. The yarn major version is auto-detected via
`yarn --version` (override with `--yarn-major`); any major other than 1 or 4
is rejected with an error:

- `yarn audit` cannot ignore/allowlist advisories → this tool supports exclusions
  via `-e/--exclude` (CSV of GHSA ids or npm advisory ids) and an `.iyarc` file
  in the working directory (one id per line or CSV, `#` comments allowed). CLI
  exclusions override `.iyarc`.
- `yarn audit` cannot filter by severity → this tool supports `-s/--min-severity`
  (low/moderate/high/critical).
- Dev-dependency advisories often can never be fixed → `-i/--ignore-dev-deps`
  filters findings whose paths match packages listed in `package.json` devDependencies.
- Stale exclusions pile up → `-f/--fail-on-missing-exclusions` exits with the count
  of exclusions that no longer match any advisory.
- Transient npm registry failures → `-r/--retry-on-network-failure`.

The exit code of the tool is the number of non-excluded advisories (or, with `-f`,
the number of missing exclusions). This exit-code contract is what every test
asserts.

## Repository layout

- `bin/improved-yarn-audit` — the entire tool, a single Node.js script. This is
  the only production code.
- `test/test.sh` — the hermetic test suite (plain bash, no test framework),
  driven entirely by the mock yarn.
- `test/integration.sh` — integration suite (also runnable standalone via
  `yarn test:integration`): installs the real yarn 1 and yarn 4 (npm temp
  prefix + corepack), builds a project for each with the latest express, and
  asserts the tool reports zero advisories against the real registry audit.
  Requires network. Node.js 25+ no longer ships corepack, so the suite falls
  back to installing corepack from npm when it isn't on `PATH` (Node 26, one
  of the CI-tested versions, has no corepack) — don't remove that fallback.
- `test/mocks/bin/yarn` — mock `yarn` binary placed on `PATH` during tests; prints
  audit fixtures instead of calling the real Yarn. Handles `--version`, the yarn 1
  `audit` command, and the yarn 4 `npm audit` command (including emulating
  `--environment production` dev-dependency filtering and yarn 4's
  non-zero-exit-on-findings semantics).
- `test/mocks/fixtures/*.ndjson` — mock audit output. `vulnerable.ndjson` /
  `huge.ndjson` / `empty.ndjson` are yarn 1 shape (NDJSON `auditAdvisory` lines +
  final `auditSummary`); `vulnerable-berry.ndjson` / `empty-berry.ndjson` are
  yarn 4 shape (NDJSON table-shape lines, one per advisory/package pair, no
  summary). Test 33 in `test/test.sh` guards that the berry fixtures keep
  matching the real `yarn npm audit --json` output shape (last verified
  against yarn 4.9.2).
- `test/mocks/test-*.iyarc`, `test-*.args` — exclusion-list fixtures used by
  individual tests.
- `test/vunerable-package.json`, `test/vunerable-yarn.lock`, `test/huge-*`,
  `test/vunerable-berry-*`, `test/unsupported-*` — fixture "projects" copied
  into a temp dir by the suite.
- `.github/workflows/build.yml` — CI: ubuntu-latest, matrix over the
  supported Node.js LTS versions (22 and 26), `nvm install && yarn test`.

## Running the tests

```bash
yarn test                # hermetic suite, then the real-yarn integration suite
yarn test:integration    # integration suite only - real yarn 1 + yarn 4, needs network
```

The suite needs no network, no real yarn, and no `yarn install`. The mock yarn is
driven by sentinel comments in the header of `yarn.lock` in the working
directory:

- `# mock-yarn: <major>` — which yarn version to emulate (1, 2, 3 or 4;
  defaults to 1). Majors 2/3 exist only to test that unsupported versions are
  rejected.
- `# mock-fixture: vulnerable` → `fixtures/vulnerable.ndjson` (12 advisories) or
  `fixtures/vulnerable-berry.ndjson` when emulating yarn 4 (same advisory set,
  berry output shape)
- `# mock-fixture: huge` → `fixtures/huge.ndjson` (52 high advisories)
- no `yarn.lock` → `fixtures/empty.ndjson` (zero advisories)

Note the two yarn dialects behave differently at the command level: yarn 1
`audit` exits 0 and the tool treats exit 1 as fatal, while yarn 4 `npm audit`
exits non-zero whenever advisories are reported and that is *not* an error.
Keep both paths exercised when changing audit invocation or exit handling.

If you change fixture advisory data, re-derive the expected exit codes in
`test/test.sh` — they are exact counts, and every mock exclusion list
(`test/mocks/test-*.iyarc`, `test-*.args`) must stay consistent with the fixture.

## Principles

1. **Zero dependencies.** The shipped package must have no runtime dependencies —
   the only production code is the Node script in `bin/`. Use only Node.js
   built-ins (currently `child_process`, `crypto`, `fs`, `path`, `process`).
   Never add a dependency to `package.json` without a very strong reason.
2. **Current LTS Node.js only.** The tool must run on the current LTS release of
   Node.js. Do not use experimental APIs, and avoid syntax/behaviour removed or
   changed across LTS boundaries; test against the LTS version before claiming
   compatibility.
3. **No build step.** This is a single-file CLI; there is nothing to compile,
   bundle, or transpile. Keep it that way — no TypeScript, no transpilers, no
   generators in the production path.
4. **`test/test.sh` is hermetic.** It must never touch the network or the real
   Yarn. New behaviour is tested by extending the mock fixtures and
   `test/test.sh`. Real-yarn coverage lives in `test/integration.sh`
   (non-hermetic, needs the npm registry); `yarn test` runs both, in that
   order.
5. **Exit codes are the API.** Any change to filtering, severity, or exclusion
   logic must preserve (or deliberately update, with the tests updated too) the
   exit-code contract: count of reported advisories, or count of missing
   exclusions with `-f`.
6. **Small and simple.** The tool exists to be trivially auditable and
   installable. Prefer more bash/Node built-ins over new machinery.
7. **Yarn 1 and Yarn 4 only.** These are the supported yarn major versions.
   Other majors (2, 3, 5+) must be rejected with a clear error, not
   mis-parsed — yarn 2/3 are EOL and yarn 4.0.0 had a third, short-lived
   `--json` format (yarnpkg/berry#5892).
8. **Don't break yarn 1 exit-code semantics for backwards compatibility.**
   Yarn 1 emits one advisory line per resolution, so the same advisory can be
   counted more than once in the exit code (e.g. via two dependency paths);
   yarn 4 output is deduped per advisory id. This discrepancy is deliberate —
   do not "fix" it by deduping the yarn 1 path without a major-version
   discussion.

## Conventions

- Commit messages: imperative subject, `test:`/`chore(readme):`-style prefixes are
  in use (see git log).
- `.nvmrc` pins the Node.js version for local development (currently `v26`,
  the current LTS). CI tests a matrix of supported versions instead; bump
  both when a new Node LTS lands.
- `yarn.lock` is empty by design (no dependencies) — don't be surprised by it,
  and don't delete it (the tests rely on its presence and sentinel line).
- The typo "vunerable" is baked into fixture filenames (`test/vunerable-*`);
  keep it for consistency unless you rename every reference.