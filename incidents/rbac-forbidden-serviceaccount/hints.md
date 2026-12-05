# Hints: rbac-forbidden-serviceaccount

## Hint 1
Start with the thing that is failing, not the app it reports on.
`kubectl -n ops get pods` shows the reporter restarting, and
`kubectl -n ops logs deploy/pod-reporter` shows why it stops. Read the whole
line: who made the request, what did it ask for, and where?

## Hint 2
The log names the account the API server saw and the resource and namespace it
refused. Ask the API server the same question yourself:

`kubectl auth can-i list pods -n {{.WorkloadNamespace}} --as=system:serviceaccount:ops:pod-reporter`

A `no` means nothing in `{{.WorkloadNamespace}}` grants that account the read.
Something there was meant to: `kubectl -n {{.WorkloadNamespace}} get role,rolebinding`.

## Hint 3
Read the RoleBinding with `-o yaml` and compare its `subjects` with the account
the reporter runs as:
`kubectl -n ops get deploy pod-reporter -o jsonpath='{.spec.template.spec.serviceAccountName}'`.
Fix the binding, not the reporter. Binding `cluster-admin`, granting `*`, or
granting the `default` account stops the errors and fails the check, which asks
for least privilege. A pod in CrashLoopBackOff retries on a growing delay, so
`kubectl -n ops rollout restart deploy/pod-reporter` tries again at once.
