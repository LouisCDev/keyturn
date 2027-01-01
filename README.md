# Keyturn

Rotates an API key on a schedule without downtime. A new key is staged, proven to work against the service, then promoted. The previous key keeps working until the next rotation, so clients have time to switch.

```mermaid
flowchart LR
  S[Monthly schedule] --> St[Stage] --> V{Verify against service}
  V -- accepted --> P[Promote]
  V -- rejected --> A[Abandon, keep old key]
```

- The key lives in one SSM Parameter Store `SecureString`. Terraform does not manage it, so it is not in the state file.
- Step outputs never include the key, so it is not in the execution history.
- Comparisons are constant-time.

## Deploy

```sh
node --test
terraform -chdir=terraform init && terraform -chdir=terraform apply
aws stepfunctions start-execution --state-machine-arn "$(terraform -chdir=terraform output -raw state_machine_arn)"
```

## Cost

Standard parameters, the default SSM encryption key, and this volume of Lambda and Step Functions are within free allowances.

## Limits

One key for one demonstration service. The service reads the parameter on every request, which suits low traffic only.
