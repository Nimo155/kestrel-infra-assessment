# Stage 3 - Incident and decision

## Part A - Production incident

### 1. Root cause

Friday's "tidy up probes" change pointed the **liveness** probe at `/readyz` (which checks Redis) with a 1 second timeout. Redis is slow, so liveness now fails and Kubernetes restarts healthy pods. The chain, with evidence:

1. Only the api pods changed on Friday. The `kestrel-api` pods are 19h old, which matches Friday 15:20's deploy; the `kestrel-web` and `redis-0` pods are 6d old with 0 restarts.
2. Redis's disk is slow. `redis-0` runs a background save every 15 minutes (10:02, 10:17, 10:32), each followed by "Asynchronous AOF fsync is taking too long (disk is busy?)". Redis is `Running 1/1`, so it is slow, not down.
3. Because `/readyz` checks Redis, `/readyz` is slow, and the timestamps line up to the second: at 10:32:10 a save starts, at 10:32:12 the api logs a 1840 ms cache read, and at 10:32:14 the pod receives SIGTERM.
4. Friday's change set `livenessProbe` to `/readyz` with `timeoutSeconds: 1`, so liveness now effectively asks "is Redis fast?" and gives up after one second. `describe pod`: "Liveness probe failed: Get .../readyz: context deadline exceeded".
5. A failed liveness probe restarts the pod. One api pod is in `CrashLoopBackOff` (14 restarts), the other has restarted 12 times ("received SIGTERM, shutting down").
6. Customer impact: with one pod crash-looping and the other repeatedly restarting, requests that hit a restarting pod error out while others succeed, which looks "random".

Root cause: the liveness probe depending on a dependency (Redis) with a tight timeout. Redis slowness is the trigger; the probe change is what turned a readiness concern into pod restarts.

**Confidence:** high that the probe change is the cause (the diff, the restart events, the 19h pod age, and the timestamp match all point to Friday's deploy). Medium on why Redis's disk is slow.

### 2. Red herrings

- **"CPU looks spiky":** a symptom of the constant restarts and debug logging, not the cause.
- **`LOG_LEVEL: debug` (the other half of Friday's change):** adds noise and slight overhead, but it does not kill pods.
- **"Redis is broken":** Redis is `Running 1/1`. It is slow, not down. Restarting Redis would not fix the probe.

### 3. The next 15 minutes

Stop the bleeding by reverting Friday's change, make the fix stick in Git, then verify.

First, post in the incident channel: "Prod api restarts caused by Friday's probe change, rolling back now, update in 10 min."

```bash
# 0-2 min: confirm the hypothesis
kubectl -n kestrel-prod get deploy kestrel-api \
  -o jsonpath='{.spec.template.spec.containers[0].livenessProbe}'   # /readyz, timeout 1
kubectl -n kestrel-prod rollout history deployment/kestrel-api

# 2-5 min: stop the bleeding (revert to the last known-good revision)
kubectl -n kestrel-prod rollout undo deployment/kestrel-api

# Make it stick: prod is defined in Git, so if it is GitOps-managed the controller
# will re-apply Friday's config unless I also fix Git. Pause auto-sync for
# kestrel-api if a re-sync would beat the revert, then:
git revert <friday-commit> && git push

# 5-10 min: watch it stabilise
kubectl -n kestrel-prod rollout status deployment/kestrel-api
kubectl -n kestrel-prod get pods -w          # RESTARTS stops climbing, pods stay 1/1

# 10-13 min: confirm customers are OK
kubectl -n kestrel-prod get events --sort-by=.lastTimestamp | tail   # no new liveness failures

# 13-15 min: note the trigger for follow-up
kubectl -n kestrel-prod logs redis-0 --since=15m | tail
```

`rollout undo` reverts the whole bad change at once (liveness back to `/healthz`, timeout back to 5s, `LOG_LEVEL` back to `info`), so a slow Redis can no longer restart pods. A more surgical option is `kubectl edit` to set liveness back to `/healthz` with `timeoutSeconds: 5`.

How I will know it worked: RESTARTS stops increasing, both api pods are `READY 1/1` and stay that way, there are no new "Liveness probe failed / Killing" events, and customer errors return to normal.

### 4. Sam's and Alex's suggestions

- **Sam (scale to 10 replicas):** Thanks, but I'd hold off: the pods aren't overloaded, a liveness probe is killing them whenever Redis is slow, so 10 replicas would just be 10 pods getting killed and more load on Redis. Rolling back Friday's probe change now.
- **Alex (restore from backup):** I'd rather not. Nothing is lost or corrupted, so a full restore would cost data and time for a config problem that one `rollout undo` fixes. I'll update you in 15.

### 5. Next week (most important first)

1. Fix the probe pattern and make it a rule: liveness checks the process only (`/healthz`); dependency checks (`/readyz` to Redis) belong to readiness.
2. Fix Redis's slow disk (the "AOF fsync... disk is busy" trigger): faster storage or tune AOF/save timing. Don't just disable persistence, since Redis holds user sessions here (keys are `session:...`).
3. Add a CI or review guardrail that rejects liveness probes pointing at dependency endpoints or using too-tight timeouts.
4. Add alerting on pod restart rate and CrashLoopBackOff. This ran about 19 hours before a customer noticed; we should catch it in minutes.

## Part B - A decision under constraints

### 1. Recommendation

Build Halcyon the standard Kubernetes platform in their account (not the single-VM Compose setup), but commit to a realistic, access-gated timeline of about four weeks with a phased go-live, not the promised two.

### 2. Why, and what I am giving up

The 99.5% uptime target and the security requirements need the HA Kubernetes platform; a single VM makes 99.5% fragile, since one host failure, kernel patch or disk issue can use up the monthly 3.6 hours with no failover, and it is undocumented for customers. I am consciously giving up the two-week promise and some simplicity: a three-node cluster plus Vault is more for one half-time engineer to run, which is why I am asking for help on on-call. For a bank's first impression, a renegotiated date is far cheaper than a missed SLA or a security gap.

### 3. The three biggest risks

- **No access to Halcyon's Hetzner account or VPN yet**, so nothing can start. I would make granting access the day-one critical path, start the clock when access lands, and escalate immediately if it slips.
- **One half-time engineer cannot safely build, harden, backup-test, and be on-call for a bank in this window.** I would reuse the Stage 1 IaC to automate the build, ask for a second engineer or to come off other on-call for this, and start the SLA only after a short stabilisation period.
- **The security must-haves are new work beyond Stage 1** (production Vault rather than dev mode, a tested restore, VPN-only admin). I would treat these as hard go-live gates: build and test backup and restore in week one, run Vault properly sealed, and verify VPN-only access before launch. Because External Secrets syncs Vault values into Kubernetes Secrets, which etcd stores only base64-encoded by default, I would also enable etcd encryption at rest and use encrypted volumes to meet "no secrets unencrypted on disk".

### 4. Questions I would ask first

1. When can we get access to Halcyon's Hetzner account and VPN? (Blocks all work.)
2. Does "live in two weeks" mean serving real customers, or a demo or soft launch?
3. What exactly did Sales commit in writing: the date, the scope, and when the SLA starts?
4. Is the 99.5% SLA contractual from day one, or after a stabilisation period?
5. Can I get a second engineer or come off other on-call for this, and what is the server budget?

### 5. What I would say to Sales

The Kubernetes platform is the right fit for Halcyon's uptime and security needs, but one half-time engineer cannot safely stand it up, harden it, and prove a tested restore in their account in two weeks, and we do not have access yet. I can commit to a realistic go-live about four weeks after we get account and VPN access, with a demo environment sooner. Let's confirm exactly what was promised so we do not set Halcyon's first impression up for a missed SLA.
