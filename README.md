# Drift-to-PR: Terraform Drift Detector with LLM-Generated Remediation

Terraform state drift detection and remediation, combined with LLM-assisted explanation/codegen, showing the candidate can build the exact reconciliation loop Brainboard sells.

**Live demo:** https://brainboard.ashanpraba.com

The demo runs entirely in the browser against seeded data — no API keys,
no accounts, and no external services required.

## Stack

- Terraform
- AWS
- Go
- Python
- LangChain
- Bedrock (or local LLM stand-in)
- CI/CD tooling

## How it works

- Provision one trivial AWS resource (S3 bucket or SG) via terraform apply, commit the .tf file to a local git repo.
- Manually drift it out-of-band using aws-cli (change a tag/policy).
- Run `terraform plan -json` and pipe output into a small Go program that extracts the diff nodes.
- Feed the diff into a Python/LangChain script (Bedrock or local LLM) that produces a plain-English drift summary and a suggested HCL patch.
- Show `terraform apply` reconciling state back to source of truth, and print a git diff as the 'PR' Brainboard would open.
- Record a single take: drift → detect → explain → patch → apply.

## Running locally

```bash
cd src
bash run.sh
```

Then open the printed URL. A prebuilt static version of the UI lives in
`src/web/` and can be opened directly with no server.
