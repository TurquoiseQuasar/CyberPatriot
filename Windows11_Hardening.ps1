#Requires -RunAsAdministrator

$lsa    = 'MACHINE\System\CurrentControlSet\Control\Lsa'
$sysPol = 'MACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System'
$admin_users = '*S-1-5-32-544' 
$users  = '*S-1-5-32-545'  
$guest_usrs = '*S-1-5-32-546' 



$tmpExport = "$env:TEMP\current-secpol.inf"
secedit /export /cfg $tmpExport /areas USER_RIGHTS /quiet | Out-Null
$deny_line = Get-Content $tmpExport | Where-Object { $_ -match '^SeDenyNetworkLogonRight\s*=' } | Select-Object -First 1
Remove-Item $tmpExport -ErrorAction SilentlyContinue
$denyList = @()
if ($deny_line) { 
  $denyList = ($deny_line -split '=', 2)[1].Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ } 
}
$denyList = @($denyList) + $guest_usrs | Select-Object -Unique

$inf = @(
    '[Unicode]'
    'Unicode=yes'

    '[System Access]'
    'MaximumPasswordAge = 60'
    'MinimumPasswordAge = 5'
    'MinimumPasswordLength = 14'
    'PasswordHistorySize = 24'
    'PasswordComplexity = 1'
    'ClearTextPassword = 0'
    'LockoutBadCount = 5'
    'ResetLockoutCount = 30'
    'LockoutDuration = 30'
    'EnableGuestAccount = 0'

    '[Event Audit]'                           
    'AuditAccountLogon = 3'
    'AuditAccountManage = 3'
    'AuditLogonEvents = 3'
    'AuditPolicyChange = 3'
    'AuditPrivilegeUse = 3'
    'AuditSystemEvents = 3'
    'AuditObjectAccess = 3'
    'AuditProcessTracking = 3'

    '[Registry Values]'
    "$lsa\LimitBlankPasswordUse=4,1" # These SHOULD work, 4 means a number and then it's 0/1 for true or false (enabled / disabled)
    "$sysPol\DontDisplayLastUserName=4,1" # so this is a number and then true so don't display last username
    "$sysPol\DisableCAD=4,0"
    "$sysPol\InactivityTimeoutSecs=4,900" # and then this is setting it to 900
    "$lsa\RestrictAnonymous=4,1"
    "$lsa\DisableDomainCreds=4,1"
    "$lsa\EveryoneIncludesAnonymous=4,0"
    "$lsa\NoLMHash=4,1"
    "$lsa\LmCompatibilityLevel=4,5"
    "$sysPol\ShutdownWithoutLogon=4,0"
    "$sysPol\EnableLUA=4,1"
    "$sysPol\ConsentPromptBehaviorAdmin=4,4" # then down here it's 4 bc there's more than binary options and basically it prompts an admin to make sure they want to do smth
    'MACHINE\System\CurrentControlSet\Control\Print\Providers\LanMan Print Services\Servers\AddPrinterDrivers=4,1'

    '[Privilege Rights]'                       
    "SeNetworkLogonRight = $admin_users,$users"
    'SeTcbPrivilege = '
    "SeDebugPrivilege = $admin_users"
    "SeTakeOwnershipPrivilege = $admin_users"
    "SeLoadDriverPrivilege = $admin_users"
    "SeBackupPrivilege = $admin_users"
    'SeCreateTokenPrivilege = '
    'SeCreatePermanentPrivilege = '
    "SeDenyNetworkLogonRight = $($denyList -join ',')"

    '[Version]'
    'signature="$CHICAGO$"'
    'Revision=1'
)
$infPath = "$env:TEMP\hardening.inf"
$dbPath  = "$env:TEMP\hardening.sdb"
Remove-Item $dbPath -ErrorAction SilentlyContinue
$inf | Set-Content -Path $infPath -Encoding Unicode
secedit /configure /db $dbPath /cfg $infPath /areas SECURITYPOLICY USER_RIGHTS /quiet
if ($LASTEXITCODE -ne 0) { Write-Warning "secedit finished with code $LASTEXITCODE. See $env:windir\security\logs\scesrv.log for log info" }
Remove-Item $infPath, $dbPath -ErrorAction SilentlyContinue
