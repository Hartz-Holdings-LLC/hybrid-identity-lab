# Runbook end of Phase 5, then Phase 6 (docs/runbooks/portal-build-guide.md)
# Run on: DC01, in Windows PowerShell as administrator,
#         signed in as labadmin@hybridlab.internal.
#
# Run one part at a time, in order, and check its output before the next.

# Check: labadmin must be listed. If it isn't, stop here.
# Phase 9 needs a domain admin account.
Get-ADGroupMember 'Domain Admins' | Select-Object Name

# 1. Forward outside DNS lookups to Azure DNS. DC01 answers for the domain
#    and passes every other name to Azure's resolver at 168.63.129.16.
Add-DnsServerForwarder -IPAddress 168.63.129.16 -PassThru

# 2. Create the KDS root key. The Cloud Sync agent runs as a gMSA, and the
#    DC can't create gMSA passwords without this key. The backdated time is
#    Microsoft's method for a test domain with one DC.
Add-KdsRootKey -EffectiveTime ((Get-Date).AddHours(-10))
Get-KdsRootKey

# 3. Create the lab OU and three test users. Only this OU syncs.
#    The password must meet the domain's default complexity rules,
#    or New-ADUser fails.
New-ADOrganizationalUnit -Name 'LabUsers' -Path 'DC=hybridlab,DC=internal'
$pw = Read-Host -AsSecureString 'Password for the test users'
foreach ($u in 'alex.rivera','sam.chen','pat.morgan') {
    New-ADUser -Name $u -SamAccountName $u `
        -UserPrincipalName "$u@hybridlab.internal" `
        -Path 'OU=LabUsers,DC=hybridlab,DC=internal' `
        -AccountPassword $pw -Enabled $true
}

# Expect the three users.
Get-ADUser -Filter * -SearchBase 'OU=LabUsers,DC=hybridlab,DC=internal' | Select-Object Name
