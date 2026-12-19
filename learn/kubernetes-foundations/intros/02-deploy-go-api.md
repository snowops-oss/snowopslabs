# Module 2: Deploy go-api

## What you'll do

Build and deploy the `go-api` demo service: a small Go HTTP API that
exposes `/health`, `/metrics`, and a handful of endpoints used by later
scenarios.

## Background

The lab uses a Helm-based deploy strategy. `labctl app deploy` runs
`helm upgrade --install` in the app's namespace, so `helm list -n go-api`
shows the release afterwards. The app's container image is built locally via
Docker buildx and loaded directly into the cluster.

## Objective

Build and deploy go-api, then confirm it is reachable through the ingress.

```bash
labctl app build go-api
labctl app deploy go-api
curl http://go-api.{{.IngressURLSuffix}}/health
```

**Completion check:** `GET http://go-api.{{.IngressURLSuffix}}/health`
returns HTTP 200.
