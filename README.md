# Hybrid identity lab

An on-premises Active Directory simulated with two Windows Server VMs in Azure, synced to Microsoft Entra ID with Microsoft Entra Cloud Sync. Built by hand in the Azure portal and the Microsoft Entra admin center.

Windows Server 2022 | AD DS | Microsoft Entra Cloud Sync | Azure Bastion Developer | ARM export

![Animated architecture diagram: test users created in OU=LabUsers on DC01 are read by the Cloud Sync agent on SYNC01 over LDAP, passed over outbound HTTPS 443 to Cloud Sync in Microsoft Entra ID, created there with password hash sync, and used to sign in to My Apps](docs/images/architecture.svg)

## Situation

A company runs Active Directory on premises and wants its users to sign in to Microsoft 365 and Azure with the same account and password, without exposing its servers to the internet.

## Objective

Build that hybrid identity from scratch: an AD forest on VMs, its users synced to Entra ID, and a synced user signing in with the on-prem password, with no public IPs on the servers.

## Action

| Component | What it does |
| --- | --- |
| DC01 | AD DS and DNS for hybridlab.internal, static IP 10.10.1.4, AD database, logs and SYSVOL on a separate data disk with host caching off |
| SYNC01 | Joined to the domain, runs the Cloud Sync provisioning agent as a group managed service account |
| vnet-onprem | 10.10.0.0/16, DNS points at DC01, which forwards other names to Azure DNS, default outbound access on |
| Bastion Developer | Admin RDP in the browser, so neither VM needs a public IP |
| Network security groups | The portal's `default-allow-rdp` rule, which allows RDP from any source, is deleted from both VMs' NSGs |
| Cloud Sync configuration | AD to Microsoft Entra ID sync, scoped to OU=LabUsers, password hash sync on |
| syncadmin | Cloud-only account with the Hybrid Identity Administrator role, used to install and configure the Cloud Sync agent |

## Result

- alex.rivera, created in on-prem AD, synced to Entra ID and signed in to My Apps with the on-prem password, which proves password hash sync end to end.
- Neither VM has a public IP. Cloud Sync needs only outbound connections from SYNC01.

## Repo map

- [Portal build guide](docs/runbooks/portal-build-guide.md): Phases 1 to 11, plus stopping and cleanup, with Microsoft Learn sources
- [`scripts/`](scripts/): the guide's PowerShell, one file per phase
- [`arm/`](arm/): the portal's ARM template export of the resource group, and what it does and doesn't cover
- [Diagram](docs/images/architecture.svg): animated SVG

| Script | Run on | Guide phase |
| --- | --- | --- |
| `05-dc01-format-data-disk.ps1` | DC01 | Phase 5, step 1 |
| `05-dc01-promote.ps1` | DC01 | Phase 5, step 2 |
| `06-dc01-prepare-ad.ps1` | DC01 | End of Phase 5, then Phase 6 |
| `08-sync01-join-domain.ps1` | SYNC01 | Phase 8 |
| `dc01-after-start-check.ps1` | DC01 | After any stop and start |

Paste each part into Windows PowerShell as administrator on the VM named, one part at a time, and check the output as the guide says. The scripts aren't written to run unattended.

## Running costs

The VMs bill for compute only while running. Stop both from the portal after each session; their disks still bill while stopped. Bastion Developer has no hourly charge. When you start the lab again, start DC01 first and run `dc01-after-start-check.ps1` before you start SYNC01.
