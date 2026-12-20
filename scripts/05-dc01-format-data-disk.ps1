# Runbook Phase 5, step 1 (docs/runbooks/portal-build-guide.md)
# Run on: DC01, in Windows PowerShell as administrator.
#
# Formats the new data disk as F: for the AD database, logs and SYSVOL.
# Skips the VM size's temporary disk (Microsoft NVMe Direct Disk), which
# Azure wipes whenever the VM stops. Never store anything on that disk.

Get-Disk |
    Where-Object { $_.PartitionStyle -eq 'RAW' -and $_.FriendlyName -notlike '*NVMe Direct Disk*' } |
    Initialize-Disk -PartitionStyle GPT -PassThru |
    New-Partition -UseMaximumSize -DriveLetter F |
    Format-Volume -FileSystem NTFS -NewFileSystemLabel 'ADDS' -Confirm:$false -Force

# Expect an NTFS volume labeled ADDS.
Get-Volume -DriveLetter F
