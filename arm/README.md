# ARM template export

`template.json` is the Azure portal's **Export template** output for the hartz-sandbox resource group, taken after the build. It covers the Azure side only: the virtual network and subnet, the network's DNS setting, both NICs (with DC01's static 10.10.1.4), both NSGs, both VMs and Bastion Developer.

It doesn't cover anything inside the VMs (the AD forest, users, domain join or sync agent) or anything in Microsoft Entra ID. The [build guide](../docs/runbooks/portal-build-guide.md) and [scripts](../scripts/) cover those.

One edit after export: the `default-allow-rdp` rule, which allowed RDP from any source, is removed from both NSGs. The guide deletes it in Phase 4, step 4.

## As built, compared with the guide

- SYNC01 is Standard_D2ls_v6: the same 2 vCPUs and 4 GiB as the guide's Standard_D2lds_v6, without the temporary disk.
- Both VMs use the image SKU 2022-datacenter-smalldisk-g2 (30 GiB OS disk) instead of Azure Edition.
- Both VMs are in availability zone 1.
- SYNC01 got the private IP 10.10.1.5.

## It won't redeploy as is

Microsoft warns that most exported templates need changes before they'll deploy ([export a template in the portal](https://learn.microsoft.com/azure/azure-resource-manager/templates/export-template-portal)). This one has no VM admin password parameter. DC01's data disk also isn't in it: the template only attaches dc01-adds as a disk that already exists.
