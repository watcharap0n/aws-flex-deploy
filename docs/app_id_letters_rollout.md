# App ids with lowercase letters: live rollout

Migration 058 and `database/app_id_letters_patch.py` let an app id hold lowercase letters as well as digits
(for example `l2006620022`, KumoLab). The DB change alone is not enough: every runtime that parses a `batch_ref` must run
the patched code. The customer ingestion runtime is managed out-of-band. CloudFormation stack `CdpCustomerIngestionRuntime`
owns only task definition `:1` and no service, so a stack deploy neither applies nor reverts any of the steps below.

## Where the change must be live

| Runtime | Prod | Stg |
|---|---|---|
| Aurora CHECKs and functions | migration 058 | migration 058 |
| `cdp-landing-data` Lambda | patched 2026-12-04 12:13 ICT | `cdp-stg-landing-data` 12:02 |
| `cdp-ingestion-data` Lambda | patched 12:13 | `cdp-stg-ingestion-data` 12:03 |
| Ingestion task definition (Lambda fallback) | `CdpCustomerIngestionRuntimeTaskFBB1F3B2:8` | `CdpStgCustomerIngestionRuntimeTask78FEE55D:6` |
| **Warm ECS service `customer-ingestion-warm`** (cluster `cdp-stitcher-cluster`) | **moved `:7` → `:8` 2026-12-04 15:47 ICT** | none (stg has no warm service) |

Image of `:8` / stg `:6`: `customer-throughput-release-ingestion@sha256:abdc124132b9268467c2ee7fd2ccaaefb0c5ab6ff2f96f9a2a96cf28f0af1441`.
It differs from the `:7` image (`…@sha256:869cdd4371e2…`) only in the batch_ref regex in `lambda_function.py`
(`-([0-9]+)-` → `-([a-z0-9]+)-`). It also carries a stray local tooling dot-folder under `/app`; add a `.dockerignore` for dot-folders in the next build.

## What went wrong first

Only `:8` was registered, and the warm service, which takes most jobs, stayed on `:7`. KumoLab's first customer batch
(`2026-12-04-061125-l2006620022-a6c41222017e`) failed three times at 13:13 ICT with
`ValueError('Customer forward source batch_ref has no proven literal app')`. The worker logs only `error_type=ValueError`.

Fix:
1. `aws ecs update-service --cluster cdp-stitcher-cluster --service customer-ingestion-warm --task-definition CdpCustomerIngestionRuntimeTaskFBB1F3B2:8`
2. Requeue the failed job (RUNBOOK "Requeue a FAILED ingestion job"; keep `attempt_count`). Attempt 4 ingested 41,875 rows at
   15:54, and the members reached `cdp_customer.customer_profile` and `segment.customer_profile_current` by 16:15.

## Checklist for the next ingestion image or task definition

- Point **both** the Lambda env `CUSTOMER_INGESTION_TASK_DEFINITION` **and** the warm service at the new revision.
- Check that no runtime is left on a numeric-only rule: `python3 database/app_id_letters_patch.py <extracted /app>` exits 0.
- Rollback for letter app ids: `:7` and migration 058 rollback. That rollback fails once a letter app id is stored, and
  KumoLab's has been since 2026-12-04.
