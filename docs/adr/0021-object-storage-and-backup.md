# ADR 0021: SeaweedFS for object storage, Velero for backups

**Status:** Proposed
**Date:** 2027-01-01

## Context

`backup-restore-drill` backs up objects with `kubectl` and shows where that stops:
the data on a volume does not come back. The `disaster-recovery` scenario carries
on from there, with a whole namespace lost and its data restored. That takes a
backup tool that reads volumes, and a place outside the namespace to keep the
backups.

Backup tools for Kubernetes write to S3-compatible storage. The lab had none, and
it should not ask for a cloud account. MinIO, the usual answer, no longer
maintains its community edition, and its licence is AGPL.

The lab's default StorageClass cannot take volume snapshots on k3d or on kind.

## Decision

- Two new platform categories, `storage` and `backup`. Both are additive and
  install on demand: the bulk `labctl platform up` leaves them out.
- SeaweedFS is the first object store (`platform/storage/seaweedfs/`). It is
  Apache-2.0, released often, and its chart runs every part in one pod.
- Velero is the first backup tool (`platform/backup/velero/`). It is Apache-2.0,
  and its node agent copies the files on a volume, so no snapshot driver is
  needed.
- Velero's install makes its own bucket and reads the store's access key from the
  Secret the store's install made. No key is in the repository.
- Velero keeps its default of backing up volumes only on request. That a backup
  says Completed without the data is the first thing the scenario teaches.
- Velero's command line runs in its own pod through `kubectl exec`, so a learner
  installs nothing.

## Alternatives considered

| Alternative | Why rejected |
|---|---|
| MinIO | The community edition is no longer maintained, and is AGPL. |
| Garage | AGPL-3.0. |
| RustFS | Apache-2.0, and young: a choice to look at again. |
| A bucket outside the cluster | Needs an account and a network, and the lab runs on a laptop. |
| Volume snapshots through a CSI driver | A second storage driver with its own snapshot controller, for a lab that needs one small volume copied. |
| The store as part of `backup/velero` | Other content that needs S3 would depend on Velero. |

## Consequences

- The bucket is in the cluster it protects. The scenario says so: this covers a
  deleted namespace and not a lost cluster.
- A claim needs the annotation `volumeType: local` for Velero to read its volume,
  because the local-path provisioner makes hostPath volumes otherwise and Velero
  skips those.
- The store's first install makes the access key, and later installs keep it.
  Removing the store removes the key and every backup.
- Removing Velero leaves its backups in the bucket. Installed again, it lists them.
- Two charts and one plugin image more to keep current. The plugin's minor version
  goes with the server's.
