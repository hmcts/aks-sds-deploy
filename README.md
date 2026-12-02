# aks-sds-deploy

Terraform code to deploy Shared Services AKS Cluster and underlying infrastructure.

## Post-deployment smoke tests

After bootstrap, the apply pipeline runs `scripts/pipeline-smoke-test.sh` against the environment's toffee endpoint. It checks that:

- HTTP `/` returns `301` with a `Location` header pointing to the same host over HTTPS.
- HTTPS `/health` returns a 2xx response with JSON `"status": "UP"`.
- HTTPS `/` returns `200`.

The HTTPS checks follow redirects. Each request has a 30-second timeout. The script runs all three checks, returns a non-zero exit code if any fail, and writes JUnit results. The pipeline publishes those results. A failure prevents dependent stages from proceeding.

These are endpoint checks. They do not verify the health of every cluster component.

### Run the tests locally

The scripts require Bash and `jq`. The live smoke test also requires `curl`.

Run the regression tests from the repository root:

```bash
bash scripts/tests/pipeline-smoke-test.test.sh
```

These tests supply fixture values for `APP_NAME`, `TEST_URL` and `JUNIT_OUTPUT_PATH`. They use a stub for `curl`, so they do not contact an endpoint. They check successful responses, incorrect redirects and status codes, invalid health responses, and a connection failure. The pipeline also runs them during PR prechecks.

To check the live SDS sandbox endpoint, run:

```bash
REPORT="$(mktemp "${TMPDIR:-/tmp}/sds-smoke.XXXXXX")"
APP_NAME=toffee TEST_URL=toffee.sandbox.platform.hmcts.net \
  JUNIT_OUTPUT_PATH="$REPORT" bash scripts/pipeline-smoke-test.sh
echo "JUnit report: $REPORT"
```

Set `TEST_URL` to a different host without a scheme or trailing slash to test another environment. The command makes HTTP requests; it does not change Azure resources. It does not validate the Azure pipeline configuration.

## AKS upgrades

Follow the [AKS upgrade runbook](https://hmcts.github.io/ops-runbooks/aks/upgrading-aks-clusters.html).
Run Pluto checks locally before upgrading clusters through Azure Portal. After each upgrade completes, raise a PR to make the code match, then run the environment deployment pipeline to reconcile Terraform state.

Updatecli and Pluto no longer run as GitHub Actions workflows in this repository. The files under `updatecli/` are retained for reference and are not invoked by CI.

## Warning

When merging to this repo please check your plans for AKS version changes.

If you see a change similar to 1.34.X -> 1.34 this will bring the cluster into a failed state when applied as it rebuilds the nodes and the PDBs in the cluster will block this.

When applying with a change like this in the plan you will need to delete the PDBs with allowed disruptions set to 0 from the cluster as it applies.

## Following resources are being deployed in each stage of the pipeline

    1) Genesis
        a) Creates a resource group called "genesis-rg"
        b) Creates a KV and update access policy
        
    2) Network
        a) Creates a resource group
        b) Creates Vnet, subnets & route tables
        c) Peers with hub and vpn vnets
        d) Updates private DNS
        
    3) AKS00
        a) Builds AKS cluster with default linux node pool
        b) Adds additional windows node pool

    3) AKS01
        a) Builds AKS cluster with default linux node pool
        b) Adds additional windows node pool
        
    4) Bootstrap
        a) Creates sshkeys for flux if required
        b) Implements RBAC
        c) Install flux and helm operator
