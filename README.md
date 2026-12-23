# AWS three-tier deployment lab

[![GitHub Actions](https://github.com/thegreatmuneebahmed/aws-three-tier-devops-lab/actions/workflows/aws-three-tier.yml/badge.svg)](https://github.com/thegreatmuneebahmed/aws-three-tier-devops-lab/actions/workflows/aws-three-tier.yml)

This lab runs a web entry point, a Flask application that checks a real database connection, and a private PostgreSQL data tier. Docker Compose runs the demo locally. Terraform defines the AWS equivalents, and LocalStack exercises an S3 release-manifest workflow.

## Architecture

```mermaid
flowchart LR
  U[Client] -->|HTTPS 443| E[Public ALB in two edge subnets]
  E -->|TCP 8080 from edge security group| A[Private ECS Fargate tasks in two AZs]
  A -->|PostgreSQL 5432 from app security group| D[Private encrypted RDS PostgreSQL]
  A -.->|Outbound HTTPS| N[NAT gateway for image pulls and AWS APIs]
  D -.-> S[Secrets Manager managed database credential]
```

```mermaid
flowchart LR
  L[Local browser or test] -->|Loopback 8088| W[Nginx]
  W -->|web_app network| P[Flask and Gunicorn]
  P -->|Internal app_data network| Q[PostgreSQL]
  J[Jenkins manual local deployment] --> A[Ansible]
  G[GitHub Actions checks] --> A
  A --> W
  G -.-> T[Opt-in LocalStack S3 manifest test]
```

The AWS data subnets have no default internet route. Only the edge security group accepts inbound HTTPS from the configured CIDR. The application uses a managed RDS credential and verifies database TLS identity against a checksum-pinned AWS RDS CA bundle. This lab uses one NAT gateway and a single-AZ database instance. For production, use a least-privilege database role and review redundancy and credential rotation before deployment. Review and update the bundle checksum when AWS rotates the published CA bundle. Secret rotation requires refreshing ECS tasks that already received the old credential.

## Run locally

Run from this directory with Docker Engine, the Compose plugin, and Bash. On Windows, use an Ubuntu WSL shell with Docker Desktop integration for the Bash commands.

```bash
export COMPOSE_PROJECT_NAME=three-tier-local
export DEMO_PORT=8088
export DEMO_DB_PASSWORD="$(openssl rand -hex 24)"
docker compose up -d --build --wait
bash scripts/smoke.sh
docker compose down
```

Keep the same password when reusing a database volume. The local database uses an isolated Docker network with no published port. The proxy binds to loopback. The tests check the live database through Nginx, run the Python tests, and verify that the web tier cannot reach the database on port 5432. A local run creates no AWS resources. Use a throwaway project name for disposable state.

The equivalent deployment and verification via Ansible is:

```bash
ansible-playbook -i localhost, ansible/deploy.yml
ansible-playbook -i localhost, ansible/deploy.yml -e deployment_state=down
```

Install `ansible-core==2.19.8` in a Python virtual environment if Ansible is missing.

## CI and local CD

The GitHub Actions workflow runs Terraform formatting and validation, mocked AWS plan assertions, and an Ansible-driven Compose integration test on an isolated runner. The optional LocalStack job uses manual dispatch and the `LOCALSTACK_AUTH_TOKEN` repository secret. Standard CI has no cloud credentials and performs no AWS apply.

[Jenkinsfile](Jenkinsfile) manages local deployments. The default **cycle** action provisions a fresh Compose project with a dynamically assigned loopback port, runs health, unit, and network isolation checks, then removes its containers, networks, images and database volume. Cleanup runs after failures too. The **deploy** action starts the persistent demo on port 18089, **verify** tests it, and **stop** removes its containers and networks while retaining its database volume.

Use the [Jenkins controller image](jenkins/Dockerfile) for a local sandbox, or an existing Linux Jenkins agent labeled `docker` with Bash, Docker Compose, and Ansible. The sandbox image pins the Pipeline plugins and their transitive dependencies to the Jenkins LTS catalog and verifies their published checksums. It uses the host Docker daemon, so use it with trusted builds and keep the controller bound to loopback.

```bash
export DOCKER_SOCKET_GID="$(docker run --rm -v /var/run/docker.sock:/var/run/docker.sock:ro alpine:3.23 stat -c %g /var/run/docker.sock)"
docker compose -p three-tier-jenkins -f compose.jenkins.yaml up -d --build
```

If the default Jenkins mirror is unreachable, set `JENKINS_PLUGIN_MIRROR=https://archives.jenkins.io/plugins` before building.

Open Jenkins at `http://127.0.0.1:18091` and complete its setup wizard using the unlock password from the controller logs. Label its sandbox executor `docker` and add a Jenkins Secret Text credential named `three-tier-demo-db-password` with a generated password. Create a **Pipeline from SCM** for the trusted Git branch and set the script path to `Jenkinsfile`. Run the default **cycle** build. Its log ends with `Cleanup verified` after checking for leftover containers, networks, and volumes. Jenkins reaches the proxy from inside its container and checks that Docker published the port on loopback. To test from the host during a persistent deployment, open `http://127.0.0.1:18089/ready`.

## LocalStack

The [GitHub Student Developer Pack](https://education.github.com/pack/) lists a LocalStack student license. Actual eligibility is determined by GitHub Education and LocalStack when you redeem it. [Current images require an auth token](https://docs.localstack.cloud/aws/getting-started/auth-token/), including the free non-commercial Hobby plan. Supply your token to the shell or CI secret store. Keep it out of files and command history. Shut down other LocalStack instances on port 4566 before this test.

```bash
export COMPOSE_PROJECT_NAME=three-tier-emulator
read -rsp 'LocalStack auth token: ' LOCALSTACK_AUTH_TOKEN; export LOCALSTACK_AUTH_TOKEN; echo
bash scripts/localstack-smoke.sh
terraform -chdir=infra/localstack destroy
docker compose -f compose.localstack.yaml down
```

This exercises LocalStack's S3 API by provisioning a versioned bucket and reading back a Terraform-managed release manifest. The Terraform emulator root uses dummy credentials and a fixed loopback S3 endpoint. Docker Compose tests the real PostgreSQL and application path separately, and Terraform mock tests inspect the AWS topology. The LocalStack test does not emulate Fargate or RDS.

## AWS configuration

```bash
terraform -chdir=infra/aws init
terraform -chdir=infra/aws validate
terraform -chdir=infra/aws test
```

The test uses a mocked provider. For a future approved AWS deployment, use an isolated AWS account, review a plan with an ACM certificate ARN, a restricted ingress CIDR, and a pullable app image pinned by digest. Route the certificate's DNS hostname to the ALB. Configure remote state and review costs and cleanup before applying. ALB, Fargate, NAT gateway, RDS, EIPs and logs can incur charges. This configuration does not reuse the original stack's Terraform state. The database has deletion protection and a final snapshot policy.

## Main files

- [Application and unit tests](app/)
- [Compose runtime](compose.yaml)
- [Ansible local deployment](ansible/deploy.yml)
- [AWS Terraform and mocked tests](infra/aws/)
- [LocalStack Terraform](infra/localstack/)
