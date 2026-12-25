# Cloud Connect onboarding files

Scripts and infrastructure-as-code templates that prepare a cloud account for **read-only** access by the
AtGlance Management Console (Cloud Connect, a premium feature of console 4.0.0 and later).

The console's **Cloud Connections** wizard prints a command that downloads a script from this folder, checks its
SHA-256 and runs it. You can read every file here before you run it, or download it yourself with the commands
below. atglance.live serves the same files at `https://atglance.live/integrations/<provider>/<version>/<file>`.

- One folder per version: `integrations/<provider>/<version>/`. A published version never changes; a change
  gets a new version folder.
- Use the version your console's wizard shows. Console 4.0.0 uses `4.1.0`; early 4.0.0 pre-release builds
  used `4.0.0`, which stays here unchanged.
- Check a download with `sha256sum <file>` (Linux, Cloud Shell) or `Get-FileHash <file>` (PowerShell) against
  the table below or the wizard.

## Security scanning (optional, 4.1.0 and later)

The console's security scanner checks the configuration of your cloud resources. Most checks work with the
read-only access the scripts always grant. For the rest, the scripts have an opt-in option that grants one more
**read-only** permission set:

| Provider | Option | What it adds |
|---|---|---|
| Microsoft Azure | `--security-scanning` (Bash), `-SecurityScanning` (PowerShell) | the built-in role **Security Reader** |
| Amazon Web Services | `--security-scanning` (Bash), `-SecurityScanning` (PowerShell) | the AWS managed policy **SecurityAudit** on `AtGlanceReader` |
| Google Cloud | `--security-scanning` (Bash), `-SecurityScanning` (PowerShell) | `roles/iam.securityReviewer` and `roles/viewer` on the scope |

In the wizard, tick **Security scanning (optional)** and the command gets the option. In Terraform set
`security_scanning = true`; in Bicep `securityScanning=true`; in CloudFormation `SecurityScanning=true`. Without
the option, checks that need it show as *Manual* in the console and name the missing permission. Running the
script again without the option does not remove it; `--revoke` (`-Revoke`) removes everything, this included.

## Microsoft Azure

Guide: https://atglance.live/docs/azure-cloud-connect. Run the script in [Azure Cloud Shell](https://shell.azure.com).

Bash:

```bash
curl -fsSLO https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.1.0/atglance-azure-onboard.sh
bash atglance-azure-onboard.sh --help
```

PowerShell:

```powershell
Invoke-WebRequest -Uri https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.1.0/atglance-azure-onboard.ps1 -OutFile atglance-azure-onboard.ps1
Get-Help ./atglance-azure-onboard.ps1 -Detailed
```

| File (4.1.0) | SHA-256 |
|---|---|
| [`atglance-azure-onboard.ps1`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.1.0/atglance-azure-onboard.ps1) | `608622cb38362dfbebad848abb42c4887e2132052caf10f0275bd224f7b1de48` |
| [`atglance-azure-onboard.sh`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.1.0/atglance-azure-onboard.sh) | `ba43c573977271a45bd0fb42e0d3cf12db9043aa835abff6e74adea49f70e7ab` |
| [`main.tf`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.1.0/main.tf) | `fedff1a7e3e7374ed8b59edce093e7f53070478bee2c9d312cc35e836ac9c290` |
| [`role-assignments-subscription.bicep`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.1.0/role-assignments-subscription.bicep) | `d254a373c4f717c4547d4712ad98127e7c87c352a05fc5e2ba33ef278d705c33` |
| [`role-assignments.bicep`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.1.0/role-assignments.bicep) | `736b6e9309f1253621946ccea8881abc905c06a71787f289949846c42cb90382` |

<details>
<summary>Version 4.0.0</summary>

| File (4.0.0) | SHA-256 |
|---|---|
| [`atglance-azure-onboard.ps1`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/atglance-azure-onboard.ps1) | `62e58e601c2720ba70b0f18753ef0ab9e4e5424f4d10932087680503b4b58fac` |
| [`atglance-azure-onboard.sh`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/atglance-azure-onboard.sh) | `e6ba453958a9b120e05705142dcf74d5ebca973664bab1f000f2e182c951a8ab` |
| [`main.tf`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/main.tf) | `32006492edba06410e30ba958505305e9affd3a6756fdf39459f041c0154a273` |
| [`role-assignments-subscription.bicep`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/role-assignments-subscription.bicep) | `f17ec413300023971acdbd64304a2b6e4251312e6beac6814a9b64dc9dab38cf` |
| [`role-assignments.bicep`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/role-assignments.bicep) | `ed919d194f5a06474e6e6c8fdfe9300f6ea873650deca3c6218a80b68e4cd1eb` |

</details>

## Amazon Web Services

Guide: https://atglance.live/docs/aws-cloud-connect. Run the script in [AWS CloudShell](https://console.aws.amazon.com/cloudshell/).

Bash:

```bash
curl -fsSLO https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.1.0/atglance-aws-onboard.sh
bash atglance-aws-onboard.sh --help
```

PowerShell:

```powershell
Invoke-WebRequest -Uri https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.1.0/atglance-aws-onboard.ps1 -OutFile atglance-aws-onboard.ps1
Get-Help ./atglance-aws-onboard.ps1 -Detailed
```

| File (4.1.0) | SHA-256 |
|---|---|
| [`atglance-aws-onboard.ps1`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.1.0/atglance-aws-onboard.ps1) | `9d06b5338b9c54b96d332bf53db18dbf814b393a29da44d05026ff388c7086d2` |
| [`atglance-aws-onboard.sh`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.1.0/atglance-aws-onboard.sh) | `571d44893df9a90d404d47003b5728e9e57af2b580fc85e22bf5f2c0164a7ad3` |
| [`atglance-aws.tf`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.1.0/atglance-aws.tf) | `d2e0ac8bed65040525af1d17c481a18a06d5c27e9535c4c571068d419220b446` |
| [`data-export.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.1.0/data-export.yaml) | `c0a4db7e79d9561a152137de90db43ed0d9365fbd9aafda86c2def9107703ec3` |
| [`hub-role.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.1.0/hub-role.yaml) | `b6e8664520d29074769d3d00a32fbe92ed5f6df99fa3091f51054ae39b439775` |
| [`member-role.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.1.0/member-role.yaml) | `8583cff7c176a5a8b23541d49a4d1afac10b6ddfaf4c44f45e6c73616c2d2cb1` |
| [`resource-explorer.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.1.0/resource-explorer.yaml) | `0442bfce6066393bb07279d3048adfa511ed4b8b10ad2c8668372ca00ff60833` |

<details>
<summary>Version 4.0.0</summary>

| File (4.0.0) | SHA-256 |
|---|---|
| [`atglance-aws-onboard.ps1`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/atglance-aws-onboard.ps1) | `9b7b57628faad7353ea8d29ad7a7ff8539de18aa23e591b9f3e21519d055c1a7` |
| [`atglance-aws-onboard.sh`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/atglance-aws-onboard.sh) | `926d116eef225bbc5379feec067f97a3e66dcd2868120b92d048ddc7958ebba3` |
| [`atglance-aws.tf`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/atglance-aws.tf) | `8ab4cfe3d3a72c2b2fa0c98948b15c5e589e9f9176ccea6c0c6bbf5c9c655821` |
| [`data-export.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/data-export.yaml) | `c0a4db7e79d9561a152137de90db43ed0d9365fbd9aafda86c2def9107703ec3` |
| [`hub-role.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/hub-role.yaml) | `b6e8664520d29074769d3d00a32fbe92ed5f6df99fa3091f51054ae39b439775` |
| [`member-role.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/member-role.yaml) | `9bdde4e1fd18c71fa311b9f2326bf833b77d5a397a936ec744ad3839933481d1` |
| [`resource-explorer.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/resource-explorer.yaml) | `0442bfce6066393bb07279d3048adfa511ed4b8b10ad2c8668372ca00ff60833` |

</details>

## Google Cloud

Guide: https://atglance.live/docs/gcp-cloud-connect. Run the script in [Google Cloud Shell](https://shell.cloud.google.com).

Bash:

```bash
curl -fsSLO https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.1.0/atglance-gcp-onboard.sh
bash atglance-gcp-onboard.sh --help
```

PowerShell:

```powershell
Invoke-WebRequest -Uri https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.1.0/atglance-gcp-onboard.ps1 -OutFile atglance-gcp-onboard.ps1
Get-Help ./atglance-gcp-onboard.ps1 -Detailed
```

| File (4.1.0) | SHA-256 |
|---|---|
| [`atglance-gcp-onboard.ps1`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.1.0/atglance-gcp-onboard.ps1) | `50b41a4814979d1f31cec172de2d586636ebf7a73b1933bc7d40450c852cdd3e` |
| [`atglance-gcp-onboard.sh`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.1.0/atglance-gcp-onboard.sh) | `5629f54bf4de681dd38d1237c67a751870cd02184f73a32e6e292e384619285d` |
| [`atglance-gcp.tf`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.1.0/atglance-gcp.tf) | `4c674f620c1c3fc915d491ae9f37dddd3305551972d61bb87e12f99327b9d94e` |

<details>
<summary>Version 4.0.0</summary>

| File (4.0.0) | SHA-256 |
|---|---|
| [`atglance-gcp-onboard.ps1`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.0.0/atglance-gcp-onboard.ps1) | `2e698276f57e9f82744626590a91254609701a5684cad5ab2bc796a134bb54b7` |
| [`atglance-gcp-onboard.sh`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.0.0/atglance-gcp-onboard.sh) | `ef63bdb4cebe8d24c4af800f00fb8874949c7dbf3ed2f46f6b939643c7e2297f` |
| [`atglance-gcp.tf`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.0.0/atglance-gcp.tf) | `88f9e340603c516201a003962420ef6310990a4604486659497c979d4845fd74` |

</details>

## Use another copy

The console downloads from this repository (branch `main`) by default. To use atglance.live or a copy on your own
web server (same folder layout, for example inside a network without GitHub access), set
`CLOUD_CONNECT_FILES_URL` in the console's `.env`, for example `CLOUD_CONNECT_FILES_URL=https://atglance.live`,
and restart the app. The wizard then prints commands that download from there, and passes the same location to
the AWS script for its CloudFormation templates (`--template-base URL`, `-TemplateBase URL`; the scripts also read
`ATGLANCE_FILES_URL`). To check that every file is reachable and unchanged at that location, run
`php artisan cloud:check-files` in the console's app container.
