# AI Notes

## Tools used
- Claude (claude.ai): architecture guidance, writing and reviewing config files
- Cursor: code editing
- ChatGPT: cross-checking concepts
- Used multiple models (Claude Opus, Sonnet, GPT-4o) to cross-check results and verify suggestions before accepting them

## Suggestions I corrected or rejected

### 1. Helm chart versions (verified against the repo)
When pinning the Helm chart versions, I didn't take the suggested numbers at face value, since they can be out of date or wrong. I added the official Helm repos and ran `helm search repo <chart> --versions` to see what was actually published, then pinned to the confirmed latest stable releases: ingress-nginx `4.15.1`, hashicorp/vault `0.35.0`, external-secrets `2.15.0`. I checked the live repo index instead of trusting the suggested numbers.

### 2. Provider versions were a major version out of date
The suggested OpenTofu provider versions (kubernetes ~> 2.30, helm ~> 2.17) were a whole major version behind. I checked the OpenTofu registry and the current stable releases are kubernetes 3.6.0 and helm 3.3.0. v3 of the helm provider also changed the HCL syntax (the `kubernetes` block became an attribute, and `set` became a list), so I wrote the config to match v3 and confirmed it with `tofu validate`.

### 3. Deprecated resource name caught by validate
`tofu validate` on kubernetes provider v3 flagged `kubernetes_namespace` as deprecated in favour of `kubernetes_namespace_v1`. The config was valid, but I switched to the versioned resource name so the project validates with no warnings. Found by running `tofu validate`, not assumed.

### 4. Verified podinfo flags against the binary
The brief warned not to trust an AI for podinfo's flags. Instead of assuming, I ran the actual pinned image (`docker run --entrypoint /home/app/podinfo ghcr.io/stefanprodan/podinfo:6.7.1 --help`) and confirmed them from source: `--cache-server` takes a Redis address as `tcp://<host>:<port>`, `--backend-url` is the backend service URL, and the HTTP port defaults to 9898. Verified, not guessed.

### 5. Trivy false positive on Kustomize patch fragments
`trivy config` over the raw files reported a HIGH "default security context" (KSV-0118) on the prod Deployment. That was wrong: trivy was scanning the Kustomize patch fragments on their own, and a fragment does not repeat the base's security context. I confirmed by scanning the rendered output (`kustomize build`), which shows 0 HIGH/CRITICAL, and set CI to scan the rendered manifests instead of the raw files.
