# Solution: oom-kill

## What happened

{{.WorkloadName}}'s memory limit was reduced below its peak use under load. The
injection samples the largest recent working-set reading and starts with a
limit three times that value. If metrics are unavailable, it uses a request-
based estimate or a small-service default. If the first value does not cause a
kill, the injection halves it and tries again. The pod stays healthy at rest
and is OOM-killed - exit code 137, `Reason: OOMKilled` - once traffic arrives.
The request is set to half the active limit during the injection.

## Diagnosis path

```bash
kubectl get pods -n {{.WorkloadNamespace}}                 # RESTARTS climbing
kubectl describe pod -n {{.WorkloadNamespace}} <pod>       # Last State: OOMKilled, Exit Code 137
kubectl get deploy {{.WorkloadName}} -n {{.WorkloadNamespace}} \
  -o jsonpath='{.spec.template.spec.containers[0].resources}'
# compare the active limit and request with the previous rollout
```

In Grafana, open *Pod Resources*, pick the workload's namespace and read *Pod
memory working set*: the dashed line is each pod's memory limit. A pod killed
every ~20s leaves short stubs near that line, not a continuous trace. The
decisive evidence is in `kubectl describe pod`: Limits holds the limit, and Last
State shows `OOMKilled` with exit code 137.

## Fix

```bash
kubectl -n {{.WorkloadNamespace}} set resources deploy/{{.WorkloadName}} \
  --limits=memory=<above the peak you measured> --requests=memory=<the original request>
kubectl -n {{.WorkloadNamespace}} rollout status deploy/{{.WorkloadName}}
```

(`kubectl -n {{.WorkloadNamespace}} rollout history deploy/{{.WorkloadName}} --revision=<n>`
prints a revision's pod template; the revision before the change shows the
pre-fault values.)

The fault runs the k6 generator to create the load that makes the limit bite.
When the cluster cannot run the generator (its image cannot be pulled), the
fault sends the requests from this machine through the API server instead.
Fixing the limit closes the incident without running `resolve.sh`, so stop the
load yourself when you are done:

```bash
labctl traffic stop
```

`labctl incident resolve` also stops the requests sent from this machine; left
alone they stop by themselves after 30 minutes.

## Real-world parallel

This is the shape the failure really takes: the pod is perfectly healthy at
rest and dies only once traffic arrives, so it passes every check in a quiet
environment and falls over in production. Memory limits get tightened during
"cost optimization" passes, or a new library raises the baseline footprint past
an old limit. Exit code 137 is
the signature - always check `Last State` before reading app logs. Set
limits from observed usage plus headroom, and alert on
`kube_pod_container_status_last_terminated_reason{reason="OOMKilled"}`.

## How high is too high

Raising the limit until the kills stop is the fix; raising it to 4Gi "to be
safe" is not. The detection check accepts it (the container genuinely is no
longer being killed, and grading over-provisioning here would be grading a
different lesson), but you have only moved the problem.

A limit far above what the workload uses, sitting next to a request far below
it, is how a node gets overcommitted: the scheduler packs by *request* and
believes there is room, while the pods are free to grow into memory the node
does not have. The first one to actually use its limit takes the node's other
tenants with it.

Set the limit from the peak you measured under load, plus headroom you can
justify, and move the request up with it, so the scheduler is told the truth.
The `cost-right-sizing` scenario is the same question asked deliberately.
