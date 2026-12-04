# Review: "Add kestrel-reports service to prod"

## 1. Findings

Ordered by severity. The six **Blockers** must be fixed before this is safe to merge. The **Should-fix** items are real reproducibility, reliability and security gaps that can go in a fast follow-up. The one **Nit** is minor. Things that look wrong but are actually fine are in "Looks fine" below.

| # | File and line | Severity | What's wrong | Why it matters | Suggested fix |
|---|---|---|---|---|---|
| 1 | `infra/terraform.tfstate` (whole file) | Blocker | Terraform state committed to Git | State stores resource values, including secrets, in plaintext. It leaks secrets into history and should never be in Git. | Remove it and add `*.tfstate` to `.gitignore` (local state is fine for this setup). Rotate any secret it exposed. For a shared or real environment, use a remote backend with locking. |
| 2 | `k8s/base/reports/deployment.yaml:25-26` | Blocker | `DB_PASSWORD` hardcoded (`"S3cure!pass"`) | A real password in Git, already pushed to the PR branch, so it is already exposed. | Rotate the password, then source it from the `kestrel-reports-secrets` secret (already defined in this PR) via `env.valueFrom.secretKeyRef`. |
| 3 | `k8s/base/reports/deployment.yaml:29` | Blocker | `privileged: true` | Gives the container near-root access to the node (container-escape risk), which undermines the `runAsNonRoot: true` on the line above. The "needed to write /tmp" justification is false: writing to /tmp only needs a writable volume, not privileges. | Remove `privileged`; mount an `emptyDir` at `/tmp` for writes. |
| 4 | `.github/workflows/ci.yml:3,10,13` | Blocker | `pull_request_target` runs the PR's head code with repo secrets (`REGISTRY_TOKEN`) | Untrusted PR code executes with access to secrets (a "pwn request"); a malicious PR could exfiltrate the token. | Use `on: pull_request` so PR code cannot reach secrets, add a restricted `permissions` block, and only pass `REGISTRY_TOKEN` to a step that genuinely needs it. |
| 5 | `k8s/overlays/prod/reports-patch.yaml:10-11` | Blocker | `maxSurge: 0` and `maxUnavailable: 0` | The API server rejects this outright (`maxUnavailable may not be 0 when maxSurge is 0`), so the prod apply fails and the service never deploys. Verified with `kubectl apply --dry-run=server`. | Set `maxSurge: 1` (keep `maxUnavailable: 0`) for a zero-downtime rollout that is actually valid. |
| 6 | `infra/main.tf:3-5,15-22` | Blocker | helm provider has no `version`, and the `set { }` block syntax only works on provider v2.x | The rest of the repo pins helm `~> 3.3`, where `set` is a list. This block syntax fails `tofu validate` ("Unsupported block type"), so CI fails and the infra cannot be applied. | Pin `~> 3.3` like the rest of the repo and convert to `set = [{ name = ..., value = ... }]`. |
| 7 | `infra/main.tf:9-13` | Should fix | `helm_release "vault"` has no chart `version` | The chart is not pinned, so applies are not reproducible and rollbacks are impossible. | Pin `version` (e.g. `0.35.0`, the version used elsewhere in the repo). |
| 8 | `k8s/base/reports/deployment.yaml:18-19` | Should fix | Image uses `:latest` | Not reproducible and no clean rollback. With `imagePullPolicy: IfNotPresent`, a node that already cached an earlier `:latest` will not pull the new build, so nodes can silently run different versions. | Pin to a specific version tag or digest. |
| 9 | `k8s/base/reports/deployment.yaml:32-36` | Should fix | `livenessProbe` hits `/readyz`, which checks the database | A database blip fails liveness and restarts the pod, which does not fix the DB and causes CrashLoopBackOff. (It will not fire during a healthy demo, but it is a real reliability bug.) | Point liveness at a dependency-free endpoint; keep `/readyz` for readiness only. |
| 10 | `k8s/base/reports/deployment.yaml` (spec) | Should fix | No resource requests or limits | Required on every Deployment; without limits one pod can starve others. | Add `resources.requests` and `resources.limits`. |
| 11 | `k8s/overlays/prod/reports-externalsecret.yaml:6` | Should fix | Comment claims `refreshInterval: 1m` lets pods "pick up a rotated password within a minute" | False. External Secrets updates the Kubernetes Secret within a minute, but a running pod's env var does not change until the pod restarts. (Confirmed by testing in Stage 1.) | Fix the comment; use Reloader or a mounted volume if live rotation is actually needed. |
| 12 | `k8s/base/reports/deployment.yaml:23-24` + overlays | Should fix | The reports Deployment is in `base/` with `DB_HOST` hardcoded to `mysql.kestrel-prod...`, but the ExternalSecret and NetworkPolicy exist only in the prod overlay. No MySQL is defined in the repo either. | If staging builds this base, staging reports would point at the prod database, and after fix 2 staging pods fail `CreateContainerConfigError` because the secret exists only in prod. | Move reports into the prod overlay only, or make `DB_HOST` and the ExternalSecret per-environment. Confirm the MySQL dependency exists. |
| 13 | `.github/workflows/ci.yml:14` | Should fix | `trivy-action@master` (unpinned) | An upstream change to `master` could alter or compromise the pipeline. | Pin to a release tag or commit SHA. |
| 14 | `.github/workflows/ci.yml:15` | Should fix | `continue-on-error: true` on the scan | The security scan can fail while the build still passes, so it never blocks anything. | Remove it (or gate on severity) so findings can fail CI. |
| 15 | `.github/workflows/ci.yml` (missing) | Should fix | No `permissions` block | The workflow token may default to broad access. | Add `permissions: contents: read` (least privilege). |
| 16 | `Makefile:2` | Should fix | `kind delete clusters --all` | `make down` deletes every kind cluster on the machine, including unrelated ones. | Scope by name: `kind delete cluster --name kestrel`. |
| 17 | `k8s/base/reports/deployment.yaml:36` | Nit | `livenessProbe timeoutSeconds: 1` | Very aggressive; a slightly slow response triggers a restart, compounding finding 9. | Raise the timeout after fixing the probe target. |

### Looks fine

- `deployment.yaml:15` `automountServiceAccountToken: false` - good hardening. It only disables the Kubernetes API token, not env-var or External Secrets access.
- `reports-externalsecret.yaml` - the External Secrets mechanism is correct (see finding 11 for the misleading comment and finding 12 for its overlay placement).
- `reports-networkpolicy.yaml` - correct. `policyTypes` lists only `Ingress`, so egress is unrestricted and the pod can still reach MySQL. No egress rule is needed.
- `Makefile` `restart-reports` - a valid manual workaround for secret rotation (a Reloader would make it automatic).
- `infra/main.tf:19-22` `devRootToken` - acceptable for an ephemeral, in-memory dev Vault on a laptop. It would be a blocker if this Vault ever ran outside local, since production must not use dev mode.

## 2. The AI bot's comments

1. **Disagree.** `automountServiceAccountToken: false` only disables the Kubernetes API token, not env-var or External Secrets access. Removing it would weaken security without fixing anything.
2. **Agree.** `latest` is not reproducible and blocks clean rollbacks, so the image should be pinned.
3. **Disagree.** A NetworkPolicy only governs the directions listed in `policyTypes`, which here is `Ingress` only, so egress is unrestricted and the pod can still reach the database. No egress rule is needed.
4. **Agree.** Pinning the action avoids an upstream change silently altering the pipeline. Worth noting this is minor next to the `pull_request_target` issue the bot did not flag.

## 3. Reply to Jordan

Requesting changes. I know Monday's demo matters, so here is the smallest set to make this safe:

1. Remove `infra/terraform.tfstate`, gitignore `*.tfstate`, and rotate anything it exposed.
2. `DB_PASSWORD` is hardcoded and already pushed, so rotate it and use `secretKeyRef` to `kestrel-reports-secrets`.
3. Drop `privileged: true`; an `emptyDir` at `/tmp` covers the PDF writes.
4. CI uses `pull_request_target` with the PR head and `REGISTRY_TOKEN`, which runs untrusted code with our secrets. Switch to `pull_request`.
5. `maxSurge: 0` with `maxUnavailable: 0` is rejected by the API server, so prod will not deploy. Use `maxSurge: 1`.
6. The Vault `set { }` blocks fail with our pinned helm provider v3, so `tofu validate` fails. Switch to the `set = [...]` list form.

Fix those and I'll approve. Pinning, the liveness probe, resource limits and CI hardening can follow next week. Happy to pair.
