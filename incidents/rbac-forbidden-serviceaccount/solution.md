# Solution: rbac-forbidden-serviceaccount

## What happened

The `pod-reporter` Deployment in the `ops` namespace lists the pods and
services of `{{.WorkloadNamespace}}` every 10 seconds, as the ServiceAccount
`pod-reporter`. A Role in `{{.WorkloadNamespace}}` grants that: `get`, `list` and
`watch` on pods and `list` on services. A RoleBinding, also named
`pod-reporter`, connects the Role to the account.

The binding now names the ServiceAccount `default` in `ops` instead of
`pod-reporter`. The Role is intact and the binding exists, so a quick look at
both finds nothing missing. The API server answers every request from
`pod-reporter` with `403 Forbidden`, the reporter exits on the first error, and
the kubelet restarts it with a growing delay.

## How this differs from the other incidents

The workload that fails is not the app, and nothing in the app's namespace
looks broken. The error is a line in the failing pod's log, and the cause is in
a different namespace from the pod.

## Diagnosis path

```bash
kubectl -n ops get pods                      # CrashLoopBackOff, restarts climbing
kubectl -n ops logs deploy/pod-reporter
#   Error from server (Forbidden): pods is forbidden: User
#   "system:serviceaccount:ops:pod-reporter" cannot list resource "pods"
#   in API group "" in the namespace "{{.WorkloadNamespace}}"

kubectl auth can-i list pods -n {{.WorkloadNamespace}} --as=system:serviceaccount:ops:pod-reporter   # no
kubectl -n ops get deploy pod-reporter -o jsonpath='{.spec.template.spec.serviceAccountName}'        # pod-reporter

kubectl -n {{.WorkloadNamespace}} get role,rolebinding
kubectl -n {{.WorkloadNamespace}} get rolebinding pod-reporter -o yaml
#   subjects:
#   - kind: ServiceAccount
#     name: default          <- not pod-reporter
#     namespace: ops
```

The Deployment's unavailable replica is what pages:
`LabFaultReporterUnavailable`.

## Fix

Name the right account in the binding:

```bash
kubectl -n {{.WorkloadNamespace}} patch rolebinding pod-reporter --type=json -p \
  '[{"op":"replace","path":"/subjects","value":[{"kind":"ServiceAccount","name":"pod-reporter","namespace":"ops"}]}]'
kubectl auth can-i list pods -n {{.WorkloadNamespace}} --as=system:serviceaccount:ops:pod-reporter   # yes
kubectl -n ops rollout restart deploy/pod-reporter
```

A pod in CrashLoopBackOff waits up to five minutes between restarts, so the
rollout restart saves the wait.

## The tempting wrong fixes

- **Bind `cluster-admin` (or `admin`, `edit`) to the reporter, or write a rule
  with `verbs: ["*"]` or `resources: ["*"]`.** The errors stop in seconds, and
  the reporter can now read every Secret and delete every pod. The detection
  check asks the API server what the account can do beyond reading pods and
  refuses all of these.
- **Grant the reads cluster-wide**, with a ClusterRoleBinding to `view` or to
  a ClusterRole of your own. The reporter works, and can now list the pods of
  every namespace, `kube-system` included. The check asks whether the account
  can list pods in every namespace, and fails if it can.
- **Grant the `default` ServiceAccount, or run the reporter as `default`.**
  Every pod in `ops` that names no account runs as `default`, so a grant to it
  is a grant to all of them. Adding `pod-reporter` to the binding while leaving
  `default` in it has the same problem. The check fails while `default` in
  `ops` can list pods in `{{.WorkloadNamespace}}`, and while the reporter runs
  as any account but `pod-reporter`.

## Do this on your own cluster

```bash
# Everything one account may do in one namespace:
kubectl auth can-i --list -n <namespace> --as=system:serviceaccount:<ns>:<name>

# Which account does a workload really run as?
kubectl -n <ns> get deploy <name> -o jsonpath='{.spec.template.spec.serviceAccountName}'

# Which accounts are bound to cluster-admin?
kubectl get clusterrolebinding -o json |
  jq -r '.items[] | select(.roleRef.name=="cluster-admin") | .metadata.name, (.subjects[]? | "  \(.kind) \(.namespace // "-")/\(.name)")'
```

Read a Forbidden error as a request for one verb and one resource for one
named account, and give exactly that.

## Real-world parallel

A binding copied from another service, a chart that sets `serviceAccount.name`
in one place and the binding in another, or a rename of the account that the
binding never followed. The Role looks right, the binding exists, and the
account in the error is the one nobody granted. The usual first response, a
`cluster-admin` binding to make it stop, turns a one-line mistake into a
standing risk.
