# Adding a Hosting Provider

Smart Git Client abstracts Git hosting integrations behind
`HostingProvider` (`lib/hosting/hosting_provider.dart`) and maps parsed
remote URLs to providers via `ProviderRegistry`
(`lib/hosting/provider_registry.dart`).

Existing implementations:
- GitHub (`gh` CLI): `lib/hosting/github/gh_provider.dart`
- GitLab (`glab` CLI): `lib/hosting/gitlab/glab_provider.dart`

## Steps to add a new provider

1. **Implement `HostingProvider`**
   Create `lib/hosting/<name>/<cli>_provider.dart` implementing:
   - Identity & capabilities: `id`, `displayName`, `cliName`, `defaultHost`,
     `capabilities` (including `changeRequestNoun` and
     `changeRequestShortNoun` so the UI automatically switches wording, e.g.
     "Pull Request" vs "Merge Request").
   - Host matching: `handlesHost(String host)` matching `defaultHost` and any
     user-configured `selfManagedHosts`.
   - Auth: `checkCli()`, `authStatus(host)`, `loginWithToken(host, token)`,
     `logout(host)`, `loginWeb(host)`.
   - Reads: `listRepos`, `listChangeRequests`, `getChangeRequest`,
     `changeRequestDiff` (return a unified diff string parseable by
     `UnifiedDiffParser`), `checksForRef`, `listIssues`, `webUrl`.
   - Writes: `createChangeRequest`, `checkoutChangeRequest`,
     `mergeChangeRequest`, `review`.
   - Use `HostingRunner` (`lib/hosting/hosting_runner.dart`) so every CLI
     invocation runs non-interactively with `NO_COLOR=1`, `CLICOLOR=0`, and
     classified `HostingException` errors (`isOffline`, `isAuthError`,
     `isCliMissing`).

2. **Register the provider**
   Register the new instance with `ProviderRegistry` alongside `GhProvider`
   and `GlabProvider`, and persist its `selfManagedHosts` and optional custom
   executable path in `PreferencesService`.

3. **Settings UI**
   Surface CLI availability, auth status, custom executable path, and
   self-managed host entries in `HostingSettingsPage`.

4. **Tests with JSON fixtures (no network)**
   Add `test/<name>_provider_test.dart` using a fake `CommandRunner` that
   returns recorded JSON fixtures. Verify URL parsing (including subgroups
   and custom ports), error classification, and unified diff output.

---

## Sketches for future providers

### Gitea / Forgejo (`tea` CLI or REST API)

- **Host matching**: `gitea.com`, `codeberg.org`, or user-configured
  self-managed hosts.
- **CLI option (`tea`)**:
  - `tea login list --output json` for auth status.
  - `tea pulls list --output json` for PRs.
  - `tea pulls create --head H --base B --title T --description D`.
- **REST option**: `GET /api/v1/repos/{owner}/{repo}/pulls` with
  `Authorization: token <PAT>`.
- **Capabilities**: `changeRequestNoun: 'Pull Request'`,
  `changeRequestShortNoun: 'PR'`.

### Bitbucket (REST + app password)

- **Host matching**: `bitbucket.org` or Bitbucket Data Center hosts.
- **Auth**: Basic auth with username + app password (or HTTP access token
  for Data Center).
- **Endpoints**:
  - Cloud: `GET https://api.bitbucket.org/2.0/repositories/{workspace}/{repo}/pullrequests`
  - Diff: `GET .../pullrequests/{id}/diff` (already unified diff).
  - Create: `POST .../pullrequests` with `title`, `source.branch.name`,
    `destination.branch.name`.
- **Capabilities**: `changeRequestNoun: 'Pull Request'`,
  `changeRequestShortNoun: 'PR'`.

### Azure DevOps (`az repos pr`)

- **Host matching**: `dev.azure.com` and `*.visualstudio.com`.
- **URL parsing**: Azure DevOps remote URLs include `org/project/_git/repo`.
- **CLI commands**:
  - `az repos pr list --organization ORG --project PROJ --repository REPO --output json`
  - `az repos pr create --source-branch H --target-branch B --title T --description D --draft`
  - `az repos pr checkout --id N`
  - `az repos pr update --id N --status completed`
- **Capabilities**: `changeRequestNoun: 'Pull Request'`,
  `changeRequestShortNoun: 'PR'`.
