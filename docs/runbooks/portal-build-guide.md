# Hybrid AD lab: portal build guide

Built and verified in December 2026.

Two Windows Server 2022 VMs in one Azure virtual network act as the on-prem site. DC01 runs AD DS and DNS for a new forest. SYNC01 runs the Microsoft Entra Cloud Sync agent, which copies the users in one OU into your Microsoft Entra tenant (shown here as contoso.onmicrosoft.com). Everything is built in the Azure portal and the Microsoft Entra admin center.

## Lab values

The steps below use these values. If you change one, change it everywhere it appears.

| Item | Value |
| --- | --- |
| Region | Central US |
| Resource group | hartz-sandbox |
| Virtual network | vnet-onprem, 10.10.0.0/16 |
| Subnet | snet-server, 10.10.1.0/24 |
| DC01 | Standard_D2lds_v6, static private IP 10.10.1.4 |
| SYNC01 | Standard_D2lds_v6, dynamic private IP |
| VM admin username | labadmin |
| AD domain | hybridlab.internal (NetBIOS name HYBRIDLAB) |
| Lab OU | OU=LabUsers,DC=hybridlab,DC=internal |
| Remote access | Azure Bastion, Developer tier |
| Entra tenant domain | contoso.onmicrosoft.com (use your tenant's) |

The steps assume DC01 gets 10.10.1.4. If Azure gives it a different address in Phase 3, use that address everywhere 10.10.1.4 appears.

## Before you start

Your subscription and tenant must allow four things. If it blocks one, the phase in brackets is where the build stops.

- **Region Central US** (Phase 4). Bastion Developer, the free tier used here, is offered only in some regions. Central US is on Microsoft’s list and East US is not ([Bastion SKU comparison](https://learn.microsoft.com/azure/bastion/bastion-sku-comparison)). Any region on that list works.
- **A VM size with at least 4 GB of RAM, and quota for it** (Phases 2 and 8). The server that runs the Cloud Sync agent needs at least 4 GB of RAM ([Cloud Sync prerequisites](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/how-to-prerequisites)). Standard_D2lds_v6 has 2 vCPUs and 4 GiB ([Dldsv6 sizes](https://learn.microsoft.com/azure/virtual-machines/sizes/general-purpose/dldsv6-series)) and comes with a temporary disk, which Phase 5 skips. The two VMs need 4 vCPUs of quota for that size’s family in your region; check it under **Quotas** > **Compute** > **My quotas** ([per-VM quota requests](https://learn.microsoft.com/azure/quotas/per-vm-quota-requests)). In the subscription this lab was built in, Central US had 0 for the Basv2 and Bsv2 families and 10 for Dldsv6.
- **A sync admin account in your tenant** (Phase 9). Use a cloud-only account (syncadmin) with the Hybrid Identity Administrator role; it can’t be a guest user ([Cloud Sync prerequisites](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/how-to-prerequisites)). Phase 9 says how to create it. Only the LabUsers OU syncs, so the tenant gains three test users. The last section covers turning sync back off.
- **Outbound internet from the VMs** (Phase 1). SYNC01 has to reach Microsoft’s sign-in and sync services over port 443 ([single forest tutorial](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/tutorial-single-forest)). Phase 1 turns this on.

## Phase 1: Resource group and virtual network

This phase builds the network both VMs share and turns its outbound internet access back on. Do all of it before you create any VM.

1. In the Azure portal search box, enter **Virtual networks** and select **Virtual networks**, then **+ Create** ([manage a virtual network](https://learn.microsoft.com/azure/virtual-network/manage-virtual-network)).
2. On the **Basics** tab, set:
   - **Subscription**: your sandbox subscription
   - **Resource group**: **Create new**, name it hartz-sandbox
   - **Name**: vnet-onprem
   - **Region**: Central US
3. Open the **IP Addresses** tab. Set **IPv4 address space** to 10.10.0.0/16. Set the subnet’s name to snet-server and its range to 10.10.1.0/24. The portal pre-fills a default subnet; edit that one.
4. Select **Review + create**, then **Create**.
5. Open vnet-onprem, select **Subnets**, then select snet-server. Set **Default outbound access** to **Enabled** and select **Save** ([default outbound access](https://learn.microsoft.com/azure/virtual-network/ip-services/default-outbound-access)). If your portal shows an **Enable private subnet** checkbox instead, make sure it’s unchecked.

Why step 5 matters: virtual networks created after March 31, 2026 get private subnets by default. VMs in a private subnet can’t reach the internet unless you add an outbound method ([default outbound access](https://learn.microsoft.com/azure/virtual-network/ip-services/default-outbound-access)). Turning default outbound access back on is free and fine for a lab. For production, Microsoft recommends an explicit method such as a NAT gateway.

## Phase 2: Create DC01

DC01 gets no public IP and no open inbound ports. You’ll reach it through Bastion in Phase 4.

1. Search for **virtual machines**, select **Virtual machines**, then **Create** > **Virtual machine** ([Windows VM quickstart](https://learn.microsoft.com/azure/virtual-machines/windows/quick-create-portal)).
2. On the **Basics** tab, set ([virtual network quickstart](https://learn.microsoft.com/azure/virtual-network/quick-create-portal)):
   - **Resource group**: hartz-sandbox
   - **Virtual machine name**: DC01
   - **Region**: Central US
   - **Availability options**: No infrastructure redundancy required
   - **Security type**: leave the default
   - **Image**: Windows Server 2022 Datacenter: Azure Edition - x64 Gen2
   - **Size**: Standard_D2lds_v6 (under D-Series v6 in **See all sizes**)
   - **Username**: labadmin
   - **Password**: at least 12 characters and complex. Write it down; it becomes the domain admin password.
   - **Public inbound ports**: None
3. On the **Networking** tab, set:
   - **Virtual network**: vnet-onprem
   - **Subnet**: snet-server (10.10.1.0/24)
   - **Public IP**: None
   - **NIC network security group**: Advanced, keeping the new security group it offers
4. On the **Management** tab, make sure **Enable auto-shutdown** is unchecked for DC01. The last section explains why.
5. Select **Review + create**, then **Create**. When it finishes, select **Go to resource**.

## Phase 3: Static IP and AD data disk on DC01

A domain controller needs a private IP that never changes, and its AD database needs a separate disk with host caching set to None ([AD DS in an Azure virtual network](https://learn.microsoft.com/azure/architecture/reference-architectures/identity/adds-extend-domain)).

**Static private IP** ([static private IP in the portal](https://learn.microsoft.com/azure/virtual-network/ip-services/virtual-networks-static-private-ip-arm-pportal))

1. On DC01, under **Networking**, select **Network settings**.
2. Select the network interface name shown next to **Network interface**.
3. Under **Settings**, select **IP configurations**, then **ipconfig1**.
4. Under **Assignment**, select **Static**. Keep the address it already has (expected 10.10.1.4) and select **Save**.

Set the address only in Azure, never inside Windows. Microsoft warns that an address set in the OS that doesn’t match the NIC can cut you off from the VM.

**Data disk for the AD database, logs and SYSVOL**

1. On DC01, select **Disks**, then **Create and attach a new disk** ([attach a data disk](https://learn.microsoft.com/azure/virtual-machines/windows/attach-managed-disk-portal)).
2. Name the disk DC01-adds. The smallest size offered is enough.
3. In that disk’s row, set **Host caching** to **None** ([disk cache exercise](https://learn.microsoft.com/training/modules/caching-and-performance-azure-storage-and-disks/4-exercise-enable-and-configure-azure-vm-disk-cache-by-using-the-azure-portal)).
4. Select **Apply** at the bottom of the page. Microsoft’s pages call this button Apply in one place and Save in another; use whichever you see.

## Phase 4: Connect with Bastion Developer

Bastion Developer gives you RDP to the VMs in your browser with no public IP, and Microsoft charges nothing for it. It allows one VM connection at a time and needs no AzureBastionSubnet ([Bastion SKU comparison](https://learn.microsoft.com/azure/bastion/bastion-sku-comparison)).

1. On DC01, select **Connect** > **Bastion** ([Bastion Developer quickstart](https://learn.microsoft.com/azure/bastion/quickstart-developer)).
2. Deploy Bastion with the **Developer** (free) option. Microsoft’s quickstart names this option but doesn’t list the clicks after it, so follow the prompts on that page. If you’re instead given a Bastion create form, set **Tier** to Developer and **Virtual network** to vnet-onprem ([virtual network quickstart](https://learn.microsoft.com/azure/virtual-network/quick-create-portal)).
3. When Bastion is ready, sign in as labadmin with your password and connect.
4. Delete the RDP rule that allows any source. In the portal, go to **Network security groups** > DC01-nsg > **Inbound security rules**, select **default-allow-rdp**, then select **Delete** and **Yes** ([manage NSGs](https://learn.microsoft.com/azure/virtual-network/manage-network-security-group)). Skip this if the rule isn't there. The NSG's default rules still allow inbound traffic from the virtual network and from the AzureLoadBalancer service tag ([NSG default rules](https://learn.microsoft.com/azure/virtual-network/network-security-groups-overview)). Disconnect, then connect through Bastion again to confirm it still works.

Copy and paste works in the Bastion web session, so you can paste the PowerShell blocks below. To switch VMs, disconnect first.

## Phase 5: Format the data disk and promote DC01

On DC01, open **Windows PowerShell** as administrator and run these two blocks in order.

**1. Format the new disk as F:** (adapted from Microsoft’s [attach a data disk with PowerShell](https://learn.microsoft.com/azure/virtual-machines/windows/attach-disk-ps) script)

```powershell
Get-Disk |
    Where-Object { $_.PartitionStyle -eq 'RAW' -and $_.FriendlyName -notlike '*NVMe Direct Disk*' } |
    Initialize-Disk -PartitionStyle GPT -PassThru |
    New-Partition -UseMaximumSize -DriveLetter F |
    Format-Volume -FileSystem NTFS -NewFileSystemLabel 'ADDS' -Confirm:$false -Force
Get-Volume -DriveLetter F
```

The last line should show an NTFS volume labeled ADDS. Disks under 2 TiB can use GPT or MBR ([attach a data disk](https://learn.microsoft.com/azure/virtual-machines/windows/attach-managed-disk-portal)).

DC01’s size also comes with a temporary disk, which Windows lists as Microsoft NVMe Direct Disk. Azure hands it over blank and wipes it whenever the VM stops, so the command above skips it ([FAQ for temp NVMe disks](https://learn.microsoft.com/azure/virtual-machines/enable-nvme-temp-faqs)). Never store anything on it.

**2. Install AD DS and create the forest** ([Install-ADDSForest](https://learn.microsoft.com/powershell/module/addsdeployment/install-addsforest))

```powershell
Install-WindowsFeature AD-Domain-Services -IncludeManagementTools
Install-ADDSForest `
    -DomainName 'hybridlab.internal' `
    -DomainNetbiosName 'HYBRIDLAB' `
    -InstallDns `
    -DatabasePath 'F:\NTDS' `
    -LogPath 'F:\NTDS' `
    -SysvolPath 'F:\SYSVOL' `
    -Force
```

- It asks for a Directory Services Restore Mode (DSRM) password. That’s a separate recovery password for the DC; save it.
- `-Force` only skips the confirmation prompt. DC01 restarts by itself when it finishes, which takes several minutes.

After the restart, reconnect through Bastion as **labadmin@hybridlab.internal** with the same password. Bastion needs this username@domain format for domain accounts ([Bastion troubleshooting](https://learn.microsoft.com/troubleshoot/azure/bastion/troubleshoot-authentication-problems)). Then confirm labadmin is a domain admin:

```powershell
Get-ADGroupMember 'Domain Admins' | Select-Object Name
```

If labadmin isn’t listed, stop here. Phase 9 needs a domain admin account.

## Phase 6: Prepare AD on DC01

Still on DC01 in an administrator PowerShell window.

**1. Forward outside DNS lookups to Azure DNS.** DC01 answers DNS for the domain and passes every other name to Azure’s resolver at 168.63.129.16 ([DNS in hybrid environments](https://learn.microsoft.com/training/modules/implement-hybrid-network-infrastructure/7-implement-domain-name-system-hybrid-environments), [Azure DNS IP](https://learn.microsoft.com/azure/architecture/networking/architecture/azure-dns-private-resolver), [Add-DnsServerForwarder](https://learn.microsoft.com/powershell/module/dnsserver/add-dnsserverforwarder)).

```powershell
Add-DnsServerForwarder -IPAddress 168.63.129.16 -PassThru
```

**2. Create the KDS root key.** The Cloud Sync agent runs as a group managed service account (gMSA), and a domain controller can’t create gMSA passwords without this key. The backdated form below is Microsoft’s method for a test domain with one DC ([KDS root key](https://learn.microsoft.com/windows-server/security/group-managed-service-accounts/create-the-key-distribution-services-kds-root-key)). Skipping it can make the agent install fail with “Unable to create gMSA because KDS may not be running” ([troubleshooting](https://learn.microsoft.com/troubleshoot/azure/active-directory/azure-ad-hybrid-sync-unable-create-gmsa-kds-domain-controller)).

```powershell
Add-KdsRootKey -EffectiveTime ((Get-Date).AddHours(-10))
Get-KdsRootKey
```

**3. Create the lab OU and three test users** ([New-ADOrganizationalUnit](https://learn.microsoft.com/powershell/module/activedirectory/new-adorganizationalunit), [New-ADUser](https://learn.microsoft.com/powershell/module/activedirectory/new-aduser)). Only this OU will sync.

```powershell
New-ADOrganizationalUnit -Name 'LabUsers' -Path 'DC=hybridlab,DC=internal'
$pw = Read-Host -AsSecureString 'Password for the test users'
foreach ($u in 'alex.rivera','sam.chen','pat.morgan') {
    New-ADUser -Name $u -SamAccountName $u `
        -UserPrincipalName "$u@hybridlab.internal" `
        -Path 'OU=LabUsers,DC=hybridlab,DC=internal' `
        -AccountPassword $pw -Enabled $true
}
Get-ADUser -Filter * -SearchBase 'OU=LabUsers,DC=hybridlab,DC=internal' | Select-Object Name
```

The password must meet the domain’s default complexity rules, or New-ADUser fails. The last line should list the three users.

## Phase 7: Point the network’s DNS at DC01

Every VM in vnet-onprem should use DC01 for DNS, or SYNC01 can’t find the domain to join it ([manage a virtual network](https://learn.microsoft.com/azure/virtual-network/manage-virtual-network)).

1. Open **Virtual networks** > vnet-onprem.
2. Under **Settings**, select **DNS servers**.
3. Select **Custom**, add 10.10.1.4, and select **Save**.

VMs that already exist keep their old DNS settings until they restart. SYNC01 doesn’t exist yet, so it picks up DC01 as its DNS server when you create it.

## Phase 8: Create SYNC01 and join it to the domain

1. Create a second VM exactly as in Phase 2, with these differences:
   - **Virtual machine name**: SYNC01
   - **Username** and **Password**: any local admin account. You’ll sign in as the domain admin after the join.
   - Skip Phase 3. SYNC01 needs no static IP and no data disk.
2. Disconnect from DC01. Delete SYNC01-nsg's **default-allow-rdp** rule as in Phase 4, step 4, then connect to SYNC01 with **Connect** > **Bastion**.
3. In an administrator PowerShell window on SYNC01, check that it finds the domain:

```powershell
nslookup hybridlab.internal
```

The answer should include 10.10.1.4. If it doesn’t, restart SYNC01 from the portal so it picks up the network’s DNS setting, then check again.

4. Join the domain ([Add-Computer](https://learn.microsoft.com/powershell/module/microsoft.powershell.management/add-computer)). It asks for the HYBRIDLAB\\labadmin password, then restarts SYNC01.

```powershell
Add-Computer -DomainName 'hybridlab.internal' -Credential 'HYBRIDLAB\labadmin' -Restart
```

5. Reconnect through Bastion as **labadmin@hybridlab.internal**. Bastion doesn’t accept the HYBRIDLAB\\labadmin format and signs you in to SYNC01’s local account instead. Run `whoami`: it must print **hybridlab\\labadmin**. If it prints sync01\\ and a name, run `logoff` and reconnect.

## Phase 9: Install the Cloud Sync agent on SYNC01

Do this on SYNC01, signed in as HYBRIDLAB\\labadmin. Run `whoami` first and make sure it prints hybridlab\\labadmin: under a local account the wizard fails with a gMSA permissions error. Steps follow Microsoft’s [single forest tutorial](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/tutorial-single-forest).

**Download**

1. From your own PC, create the sync admin account: in https://entra.microsoft.com go to **Entra ID** > **Users** > **New user** > **Create new user**, name it syncadmin@contoso.onmicrosoft.com, and on the **Assignments** tab use **+ Add role** to give it **Hybrid Identity Administrator** ([create users](https://learn.microsoft.com/entra/fundamentals/how-to-create-delete-users)). Then open Microsoft Edge on SYNC01, go to https://entra.microsoft.com, and sign in as syncadmin. When it asks you to set up security info, scan the QR code with Authenticator and choose 6-digit codes if offered: passkey sign-in needs Bluetooth, which the VM doesn’t have ([passkey FAQ](https://learn.microsoft.com/entra/identity/authentication/passkey-faq)).
2. Go to **Entra ID** > **Entra Connect** > **Cloud sync** ([configure cloud sync](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/how-to-configure)).
3. Select **Agents**, then **Download on-premises agent**, then **Accept terms & download**.

**Install**

4. Run **AADConnectProvisioningAgentSetup.exe** from Downloads. Check **I agree to the license terms and conditions** and select **Install**.
5. When the configuration wizard opens, select **Next**, then sign in as syncadmin. If Internet Explorer Enhanced Security blocks the sign-in, close the installer and turn it off in **Server Manager** > **Local Server** > **IE Enhanced Security Configuration** (Administrators: Off) ([IE ESC FAQ](https://learn.microsoft.com/troubleshoot/developer/browsers/security-privacy/enhanced-security-configuration-faq)). Then run setup again; if it only offers **Uninstall**, uninstall and run it once more.
6. **Configure Service Account**: select **Create gMSA**, enter the HYBRIDLAB\\labadmin credentials, and select **Next**. This creates HYBRIDLAB\\provAgentgMSA$.
7. **Connect Active Directory**: if hybridlab.internal isn’t under **Configured domains**, enter it and select **Add directory**. Sign in as HYBRIDLAB\\labadmin, select **OK**, then **Next**, then **Next** again.
8. **Configuration complete**: select **Confirm**. When it says the configuration was verified, select **Exit**.

**Check the agent**

- In the Entra admin center, **Cloud sync** > **Agents** lists the agent with status **active**.
- On SYNC01, **services.msc** shows **Microsoft Azure AD Connect Agent Updater** and **Microsoft Azure AD Connect Provisioning Agent** as **Running**.

Newer agent versions name these services Microsoft Entra Connect Agent Updater and Microsoft Entra Connect Provisioning Agent ([install the agent](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/how-to-install)).

If step 6 fails with a gMSA or KDS error, run `Get-KdsRootKey` on DC01 to confirm Phase 6 step 2 worked.

## Phase 10: Configure and enable sync

This creates the sync job and limits it to the LabUsers OU, so built-in accounts like labadmin stay out of Entra ID. Steps follow [configure cloud sync](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/how-to-configure).

1. In https://entra.microsoft.com, go to **Entra ID** > **Entra Connect** > **Cloud sync**.
2. Select **New configuration** > **AD to Microsoft Entra ID sync**.
3. Select hybridlab.internal, turn on password hash sync, and select **Create**.
4. On the **Get started** screen, select **Add scoping filters** (or **Scoping filters** under **Manage**).
5. Choose **Selected organizational units**, enter `OU=LabUsers,DC=hybridlab,DC=internal`, select **Add**, then **Save**.
6. Optional: in the default properties section, select the pencil next to **Basics** to set a notification email and accidental-delete protection.
7. Go to the review and enable step and select **Enable configuration**.

## Phase 11: Verify

1. In the Entra admin center, go to **Entra ID** > **Users**. alex.rivera, sam.chen and pat.morgan should appear. Microsoft says this can take a few hours ([single forest tutorial](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/tutorial-single-forest)).
2. To speed it up, open the configuration under **Cloud sync** and select **Restart provisioning**. To test one user right away, use the configuration’s **Test** section, which provisions a single user on demand ([configure cloud sync](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/how-to-configure)).
3. Go to https://myapps.microsoft.com and sign in as alex.rivera@contoso.onmicrosoft.com with the password you set in Phase 6. hybridlab.internal isn’t a verified domain in your tenant, so use the onmicrosoft.com address, as Microsoft’s tutorial does.

A successful sign-in with the on-prem password proves password hash sync works end to end.

## Stopping the lab and cleanup

Stopping DC01 from the portal carries a known AD risk. Microsoft advises against it: a portal stop deallocates the VM, which resets the DC’s VM-GenerationID and invocationID, discards its RID pool and marks SYSVOL non-authoritative ([DCs in Azure VMs](https://learn.microsoft.com/training/modules/deploy-manage-azure-iaas-active-directory-domain-controllers-azure/03-deploy-configure-active-directory-domain-services-domain-controllers)). In isolated labs with several DCs, that leaves SYSVOL not replicating after the restart ([archived Microsoft post](https://learn.microsoft.com/archive/blogs/markrenoden/authoritative-restore-of-sysvol-after-deallocation-of-azure-dcs)). Microsoft’s pages don’t say what happens with a single DC, which this lab has.

- After any portal stop and start of DC01, run `net share` on it. SYSVOL and NETLOGON should both be listed. If either is missing, fix SYSVOL before doing more lab work.
- Running VMs bill for compute. A deallocated VM stops compute charges but still bills for its disks. Bastion Developer has no hourly charge ([Bastion SKU comparison](https://learn.microsoft.com/azure/bastion/bastion-sku-comparison)).
- After any stop and start, DC01’s temporary disk comes back blank. That’s expected; leave it alone.
- To remove the lab, delete the hartz-sandbox resource group. That doesn’t touch Entra ID: the synced users and the Cloud sync configuration stay in your tenant until you delete them there. Turning directory sync off for the tenant can take up to 72 hours to finish ([troubleshoot synced objects](https://learn.microsoft.com/troubleshoot/azure/active-directory/cannot-manage-objects)), and after you turn it off you must wait 72 hours before turning it back on ([turn off directory synchronization](https://learn.microsoft.com/microsoft-365/enterprise/turn-off-directory-synchronization)).

## Sources

All checked on 2026-12-19 or 2026-12-20.

**Azure networking and VMs**

- [Manage a virtual network](https://learn.microsoft.com/azure/virtual-network/manage-virtual-network)
- [Default outbound access in Azure](https://learn.microsoft.com/azure/virtual-network/ip-services/default-outbound-access)
- [Quickstart: create a virtual network in the portal](https://learn.microsoft.com/azure/virtual-network/quick-create-portal)
- [Quickstart: create a Windows VM in the portal](https://learn.microsoft.com/azure/virtual-machines/windows/quick-create-portal)
- [Dldsv6 VM sizes](https://learn.microsoft.com/azure/virtual-machines/sizes/general-purpose/dldsv6-series)
- [Per-VM quota requests](https://learn.microsoft.com/azure/quotas/per-vm-quota-requests)
- [FAQ for temp NVMe disks](https://learn.microsoft.com/azure/virtual-machines/enable-nvme-temp-faqs)
- [Turn off directory synchronization for Microsoft 365](https://learn.microsoft.com/microsoft-365/enterprise/turn-off-directory-synchronization)
- [Troubleshoot: can’t manage objects synced to Entra ID](https://learn.microsoft.com/troubleshoot/azure/active-directory/cannot-manage-objects)
- [Troubleshoot Azure Bastion authentication problems](https://learn.microsoft.com/troubleshoot/azure/bastion/troubleshoot-authentication-problems)
- [Create, invite, and delete users](https://learn.microsoft.com/entra/fundamentals/how-to-create-delete-users)
- [Passkey FAQ](https://learn.microsoft.com/entra/identity/authentication/passkey-faq)
- [Internet Explorer Enhanced Security Configuration FAQ](https://learn.microsoft.com/troubleshoot/developer/browsers/security-privacy/enhanced-security-configuration-faq)
- [Provision on demand with cloud sync](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/how-to-on-demand-provision)
- [Prepare a non-routable domain for directory synchronization](https://learn.microsoft.com/microsoft-365/enterprise/prepare-a-non-routable-domain-for-directory-synchronization)
- [Create, change, or delete a network security group](https://learn.microsoft.com/azure/virtual-network/manage-network-security-group)
- [Network security groups overview (default rules)](https://learn.microsoft.com/azure/virtual-network/network-security-groups-overview)
- [Static private IP in the portal](https://learn.microsoft.com/azure/virtual-network/ip-services/virtual-networks-static-private-ip-arm-pportal)
- [Attach a data disk in the portal](https://learn.microsoft.com/azure/virtual-machines/windows/attach-managed-disk-portal)
- [Attach a data disk with PowerShell](https://learn.microsoft.com/azure/virtual-machines/windows/attach-disk-ps)
- [Exercise: configure VM disk cache in the portal](https://learn.microsoft.com/training/modules/caching-and-performance-azure-storage-and-disks/4-exercise-enable-and-configure-azure-vm-disk-cache-by-using-the-azure-portal)
- [Bastion SKU comparison](https://learn.microsoft.com/azure/bastion/bastion-sku-comparison)
- [Bastion Developer quickstart](https://learn.microsoft.com/azure/bastion/quickstart-developer)
- [Azure DNS Private Resolver architecture (Azure DNS IP)](https://learn.microsoft.com/azure/architecture/networking/architecture/azure-dns-private-resolver)

**Active Directory**

- [Deploy AD DS in an Azure virtual network](https://learn.microsoft.com/azure/architecture/reference-architectures/identity/adds-extend-domain)
- [Deploy and configure AD DS domain controllers in Azure VMs](https://learn.microsoft.com/training/modules/deploy-manage-azure-iaas-active-directory-domain-controllers-azure/03-deploy-configure-active-directory-domain-services-domain-controllers)
- [Implement DNS in hybrid environments](https://learn.microsoft.com/training/modules/implement-hybrid-network-infrastructure/7-implement-domain-name-system-hybrid-environments)
- [Install-ADDSForest](https://learn.microsoft.com/powershell/module/addsdeployment/install-addsforest)
- [Add-DnsServerForwarder](https://learn.microsoft.com/powershell/module/dnsserver/add-dnsserverforwarder)
- [Create the KDS root key](https://learn.microsoft.com/windows-server/security/group-managed-service-accounts/create-the-key-distribution-services-kds-root-key)
- [New-ADOrganizationalUnit](https://learn.microsoft.com/powershell/module/activedirectory/new-adorganizationalunit)
- [New-ADUser](https://learn.microsoft.com/powershell/module/activedirectory/new-aduser)
- [Add-Computer](https://learn.microsoft.com/powershell/module/microsoft.powershell.management/add-computer)
- [Authoritative restore of SYSVOL after deallocation of Azure DCs (archived)](https://learn.microsoft.com/archive/blogs/markrenoden/authoritative-restore-of-sysvol-after-deallocation-of-azure-dcs)

**Microsoft Entra Cloud Sync**

- [Prerequisites for Microsoft Entra Cloud Sync](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/how-to-prerequisites)
- [Tutorial: integrate a single forest with a single tenant](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/tutorial-single-forest)
- [Tutorial: integrate an existing forest and a new forest](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/tutorial-existing-forest)
- [Provision AD to Microsoft Entra ID (configure cloud sync)](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/how-to-configure)
- [Install the Microsoft Entra provisioning agent](https://learn.microsoft.com/entra/identity/hybrid/cloud-sync/how-to-install)
- [Unable to create gMSA because KDS may not be running](https://learn.microsoft.com/troubleshoot/azure/active-directory/azure-ad-hybrid-sync-unable-create-gmsa-kds-domain-controller)
