# Kronia Demo Infrastructure

Terraform configuration for a small FastAPI application behind an AWS Application Load Balancer (ALB), with EC2 Auto Scaling and an S3 assets bucket.

## Architecture

- A VPC with public subnets in `us-east-1a` and `us-east-1b`, routed through an internet gateway.
- An internet-facing ALB accepts HTTPS on port 443 and forwards requests to an EC2 target group on port 8080.
- The target group checks the app's `/health` endpoint.
- An EC2 Auto Scaling Group spans both public subnets. For this demo, its desired capacity is two `t3.small` instances with standard CPU credits; its minimum and maximum are one and two. No automatic scaling policy is configured, so Terraform sets the group to two instances. Each instance has a public IPv4 address for package downloads during startup.
- The ALB security group allows public HTTPS and sends app traffic to the instance security group on port 8080. The instance security group accepts app traffic only from the ALB and allows outbound TCP 80/443 for package downloads.
- An S3 bucket is defined for app assets.

## Changes made during the security review

- Removed hard-coded AWS access keys from the provider configuration. Local Terraform uses the normal AWS credential chain (such as an AWS profile or SSO); GitHub Actions should use OIDC rather than stored AWS access keys.
- Commented out the EC2 IAM role, instance profile, and policy because the app currently makes no AWS API calls. The commented DynamoDB policy is illustrative only and contains a placeholder table ARN; it is not deployed.
- Added a second public subnet and route-table association, and configured the ALB and Auto Scaling Group to use both Availability Zones.
- Matched the ALB target-group health check to the app's `/health` route.
- Required IMDSv2 in the EC2 launch template (`http_tokens = "required"`). In `app/app.py`, the metadata helper now sends a `PUT` request to `/latest/api/token`, then includes the returned token in the `X-aws-ec2-metadata-token` header of each metadata `GET` request.
- Replaced inline security-group rules with standalone rule resources. This preserves the intended ALB-to-instance traffic restrictions and avoids a Terraform dependency cycle.
- Restricted instance egress to TCP ports 80 and 443 for package downloads. This limits protocols, but destinations are still any IPv4 address.
- Added public IPv4 assignment to instances for this demo's direct internet egress. Instance ingress remains restricted to traffic from the ALB.
- Enabled ALB deletion protection and invalid-header dropping.
- Added an `Environment` tag to the Auto Scaling Group and configured it to propagate to launched instances.
- Made the HTTPS listener's ACM certificate ARN a required Terraform variable instead of hard-coding a placeholder.

## Prerequisites and validation

- Terraform `>= 1.10.0` and the AWS provider `~> 5.0`.
- `pre-commit`, Terraform, and TFLint installed locally. The Ruff hook installs its own pinned environment.
- AWS credentials configured locally using an AWS profile, SSO, or another supported credential source. Do not put access keys in Terraform files.
- An issued ACM certificate for the app's hostname in `us-east-1`. Supply its ARN as `certificate_arn` when planning.
- A globally unique S3 bucket name. The current `${var.app_name}-assets` name may already be taken by another AWS account.

## Terraform state and GitHub Actions

Terraform uses the S3 backend configured in `provider.tf`, with state stored under `kroniatech/terraform.tfstate`. The bucket has versioning and SSE-S3 encryption enabled, and Terraform's native S3 lock file is enabled. Terraform 1.10 or later is required for this locking option. Keep the bucket private; state can contain sensitive infrastructure details.

The PR workflow runs a backend-disabled, refresh-disabled plan preview without AWS credentials. This avoids giving untrusted PR code access to AWS or the state file, but the preview does not reflect deployed resources or drift. The current workflow is CI-only; it does not apply Terraform or authenticate to AWS.

If a local `terraform.tfstate` already exists, migrate it to the S3 backend before running an apply; do not initialize against an empty remote state and assume it contains existing resources.

Initialize and run local checks:

```sh
terraform init
pre-commit install
pre-commit run --all-files
terraform fmt -check -recursive
terraform validate
tflint --recursive
checkov -d . --framework terraform
```

The pre-commit hooks check Terraform formatting without rewriting files, run TFLint, and lint Python with Ruff. Checkov remains a separate command so its two documented findings do not block every commit.

For local checks and a plan, initialize the configured S3 backend using AWS credentials from your normal credential chain. Review any plan before applying:

```sh
terraform plan -var="certificate_arn=YOUR_ISSUED_ACM_CERTIFICATE_ARN"
```

The following local checks passed before configuring the S3 backend and the current CI workflow:

- `terraform fmt -check -recursive`: passed.
- `terraform validate`: passed.
- `tflint --recursive`: passed.
- Checkov: 42 passed, 2 failed.

The two remaining Checkov findings are known decisions: ALB access logging is deferred, and the public EC2 IP is used for this demo. The latter is not the preferred production design.

