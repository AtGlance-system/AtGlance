# Cloud Connect onboarding files

Scripts and infrastructure-as-code templates that prepare a cloud account for **read-only** access by the
AtGlance Management Console (Cloud Connect, a premium feature of console 4.0.0 and later).

The console's **Cloud Connections** wizard prints a command that downloads a script from this folder, checks its
SHA-256 and runs it. You can read every file here before you run it, or download it yourself with the commands
below. atglance.live serves the same files at `https://atglance.live/integrations/<provider>/<version>/<file>`.

- One folder per version: `integrations/<provider>/<version>/`. A published version never changes; a change
  gets a new version folder.
- Use the version your console's wizard shows. Console 4.0.0 uses `4.0.0`.
- Check a download with `sha256sum <file>` (Linux, Cloud Shell) or `Get-FileHash <file>` (PowerShell) against
  the table below or the wizard.

## Microsoft Azure

Guide: https://atglance.live/docs/azure-cloud-connect. Run the script in [Azure Cloud Shell](https://shell.azure.com).

Bash:

```bash
curl -fsSLO https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/atglance-azure-onboard.sh
bash atglance-azure-onboard.sh --help
```

PowerShell:

```powershell
Invoke-WebRequest -Uri https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/atglance-azure-onboard.ps1 -OutFile atglance-azure-onboard.ps1
Get-Help ./atglance-azure-onboard.ps1 -Detailed
```

| File (4.0.0) | SHA-256 |
|---|---|
| [`atglance-azure-onboard.ps1`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/atglance-azure-onboard.ps1) | `62e58e601c2720ba70b0f18753ef0ab9e4e5424f4d10932087680503b4b58fac` |
| [`atglance-azure-onboard.sh`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/atglance-azure-onboard.sh) | `e6ba453958a9b120e05705142dcf74d5ebca973664bab1f000f2e182c951a8ab` |
| [`main.tf`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/main.tf) | `32006492edba06410e30ba958505305e9affd3a6756fdf39459f041c0154a273` |
| [`role-assignments-subscription.bicep`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/role-assignments-subscription.bicep) | `f17ec413300023971acdbd64304a2b6e4251312e6beac6814a9b64dc9dab38cf` |
| [`role-assignments.bicep`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/azure/4.0.0/role-assignments.bicep) | `ed919d194f5a06474e6e6c8fdfe9300f6ea873650deca3c6218a80b68e4cd1eb` |

## Amazon Web Services

Guide: https://atglance.live/docs/aws-cloud-connect. Run the script in [AWS CloudShell](https://console.aws.amazon.com/cloudshell/).

Bash:

```bash
curl -fsSLO https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/atglance-aws-onboard.sh
bash atglance-aws-onboard.sh --help
```

PowerShell:

```powershell
Invoke-WebRequest -Uri https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/atglance-aws-onboard.ps1 -OutFile atglance-aws-onboard.ps1
Get-Help ./atglance-aws-onboard.ps1 -Detailed
```

| File (4.0.0) | SHA-256 |
|---|---|
| [`atglance-aws-onboard.ps1`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/atglance-aws-onboard.ps1) | `9b7b57628faad7353ea8d29ad7a7ff8539de18aa23e591b9f3e21519d055c1a7` |
| [`atglance-aws-onboard.sh`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/atglance-aws-onboard.sh) | `926d116eef225bbc5379feec067f97a3e66dcd2868120b92d048ddc7958ebba3` |
| [`atglance-aws.tf`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/atglance-aws.tf) | `8ab4cfe3d3a72c2b2fa0c98948b15c5e589e9f9176ccea6c0c6bbf5c9c655821` |
| [`data-export.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/data-export.yaml) | `c0a4db7e79d9561a152137de90db43ed0d9365fbd9aafda86c2def9107703ec3` |
| [`hub-role.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/hub-role.yaml) | `b6e8664520d29074769d3d00a32fbe92ed5f6df99fa3091f51054ae39b439775` |
| [`member-role.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/member-role.yaml) | `9bdde4e1fd18c71fa311b9f2326bf833b77d5a397a936ec744ad3839933481d1` |
| [`resource-explorer.yaml`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/aws/4.0.0/resource-explorer.yaml) | `0442bfce6066393bb07279d3048adfa511ed4b8b10ad2c8668372ca00ff60833` |

## Google Cloud

Guide: https://atglance.live/docs/gcp-cloud-connect. Run the script in [Google Cloud Shell](https://shell.cloud.google.com).

Bash:

```bash
curl -fsSLO https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.0.0/atglance-gcp-onboard.sh
bash atglance-gcp-onboard.sh --help
```

PowerShell:

```powershell
Invoke-WebRequest -Uri https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.0.0/atglance-gcp-onboard.ps1 -OutFile atglance-gcp-onboard.ps1
Get-Help ./atglance-gcp-onboard.ps1 -Detailed
```

| File (4.0.0) | SHA-256 |
|---|---|
| [`atglance-gcp-onboard.ps1`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.0.0/atglance-gcp-onboard.ps1) | `2e698276f57e9f82744626590a91254609701a5684cad5ab2bc796a134bb54b7` |
| [`atglance-gcp-onboard.sh`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.0.0/atglance-gcp-onboard.sh) | `ef63bdb4cebe8d24c4af800f00fb8874949c7dbf3ed2f46f6b939643c7e2297f` |
| [`atglance-gcp.tf`](https://raw.githubusercontent.com/AtGlance-system/atGlance/main/integrations/gcp/4.0.0/atglance-gcp.tf) | `88f9e340603c516201a003962420ef6310990a4604486659497c979d4845fd74` |

## Use another copy

The console downloads from this repository by default. To use atglance.live or your own mirror (same folder
layout), set `CLOUD_CONNECT_FILES_URL` in the console's `.env`, for example
`CLOUD_CONNECT_FILES_URL=https://atglance.live`, and restart the app. The AWS script downloads its CloudFormation
templates from the same folder; `--template-base URL` (`-TemplateBase URL`) points it at another copy.
