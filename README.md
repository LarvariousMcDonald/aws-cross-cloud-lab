# AWS Cross-Cloud Lab: Balerica Bank

Workforce access to AWS controlled from Microsoft Entra ID, using SAML 2.0 for sign-in, SCIM 2.0 for user and group sync, AWS IAM Identity Center permission sets, and AWS Managed Microsoft AD for the Windows server's domain.

| Folder | What it creates |
|---|---|
| `stage1-aws-foundation/` | VPC, AWS Managed Microsoft AD, domain-joined Windows server |
| `stage2-permission-set/` | Identity Center permission set and its group assignment |
| `stage3-entra-users/` | Entra test users in the operators group |
| `stage4-christmas-server/` | A private server that only one named user can operate |

`Show-LabAccess.ps1` is a read-only report of who can do what to each server.

## Running it

In each stage, copy `terraform.tfvars.example` to `terraform.tfvars`, fill in your own values, then run `terraform init`, `terraform plan` and `terraform apply`.

- SAML, SCIM and the Entra groups are set up by hand between stages 1 and 2. Stage 2 needs the operators group to have synced to AWS first.
- Destroy stage 4 before stage 1, because it uses the stage 1 VPC.
- AWS Managed Microsoft AD bills for as long as it exists. Destroy stage 1 when you are done.

## Secrets

Terraform state holds generated passwords in plaintext. State files, `.tfvars`, `secrets/` and `evidence/` are ignored by Git and must stay that way.
