# Runbook Phase 5, step 2 (docs/runbooks/portal-build-guide.md)
# Run on: DC01, in Windows PowerShell as administrator, after 05-dc01-format-data-disk.ps1.
#
# Installs AD DS and creates the hybridlab.internal forest, with its database,
# logs and SYSVOL on F:.
# - It asks for a Directory Services Restore Mode (DSRM) password. Save it.
# - -Force only skips the confirmation prompt.
# - DC01 restarts by itself when it finishes, which takes several minutes.
#   Reconnect through Bastion as labadmin@hybridlab.internal.

Install-WindowsFeature AD-Domain-Services -IncludeManagementTools
Install-ADDSForest `
    -DomainName 'hybridlab.internal' `
    -DomainNetbiosName 'HYBRIDLAB' `
    -InstallDns `
    -DatabasePath 'F:\NTDS' `
    -LogPath 'F:\NTDS' `
    -SysvolPath 'F:\SYSVOL' `
    -Force
