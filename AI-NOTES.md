# AI Notes

## Tools used
- Claude (claude.ai) — architecture guidance, writing and reviewing config files
- Cursor — code editing
- ChatGPT — cross-checking concepts
- Used multiple models (Claude Opus, Sonnet, GPT-4o) to cross-check results and verify suggestions before accepting them

## Suggestions I corrected or rejected

### 1. Helm chart versions (verified against the repo)
When pinning the Helm chart versions, I didn't take the suggested numbers at face value, since they can be out of date or wrong. I added the official Helm repos and ran `helm search repo <chart> --versions` to see what was actually published, then pinned to the confirmed latest stable releases: ingress-nginx `4.15.1`, hashicorp/vault `0.35.0`, external-secrets `2.15.0`. I checked the live repo index instead of trusting the suggested numbers.
