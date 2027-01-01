# Read-only: lists the lab's EC2 servers and which Identity Center users can do what to them.
# Uses your default (admin) AWS CLI profile. "Allowed" comes from the AWS IAM policy simulator.
param(
    [string]$Region = 'us-east-1',
    [string]$Profile_ = 'default'
)

$ErrorActionPreference = 'Stop'
$env:AWS_PAGER = ''

function Invoke-AwsJson {
    $out = & aws @args --region $Region --profile $Profile_ --output json
    if ($LASTEXITCODE -ne 0) { throw "AWS CLI failed: aws $($args -join ' ')" }
    ($out -join "`n") | ConvertFrom-Json
}

$account = (Invoke-AwsJson sts get-caller-identity).Account
$sso = (Invoke-AwsJson sso-admin list-instances).Instances[0]

# --- Resources ---
$servers = foreach ($r in (Invoke-AwsJson ec2 describe-instances --filters 'Name=instance-state-name,Values=pending,running,stopping,stopped').Reservations) {
    foreach ($i in $r.Instances) {
        $tags = @{}
        foreach ($t in $i.Tags) { $tags[$t.Key] = $t.Value }
        [pscustomobject]@{
            Server      = $tags['Name']
            InstanceId  = $i.InstanceId
            State       = $i.State.Name
            Project     = $tags['Project']
            Environment = $tags['Environment']
        }
    }
}
"`nAWS SERVERS (account $account, $Region)"
$servers | Sort-Object Server | Format-Table -AutoSize | Out-String -Width 200

# --- Who holds which permission set ---
$userNames = @{}
foreach ($u in (Invoke-AwsJson identitystore list-users --identity-store-id $sso.IdentityStoreId).Users) { $userNames[$u.UserId] = $u.UserName }
$groupNames = @{}
foreach ($g in (Invoke-AwsJson identitystore list-groups --identity-store-id $sso.IdentityStoreId).Groups) { $groupNames[$g.GroupId] = $g.DisplayName }
$roles = (Invoke-AwsJson iam list-roles --path-prefix /aws-reserved/sso.amazonaws.com/).Roles

$holders = @()
$access = @()
foreach ($psArn in (Invoke-AwsJson sso-admin list-permission-sets --instance-arn $sso.InstanceArn).PermissionSets) {
    $psName = (Invoke-AwsJson sso-admin describe-permission-set --instance-arn $sso.InstanceArn --permission-set-arn $psArn).PermissionSet.Name
    $members = @()
    foreach ($a in (Invoke-AwsJson sso-admin list-account-assignments --instance-arn $sso.InstanceArn --account-id $account --permission-set-arn $psArn).AccountAssignments) {
        if ($a.PrincipalType -eq 'USER') {
            $members += [pscustomobject]@{ User = $userNames[$a.PrincipalId]; PermissionSet = $psName; GrantedThrough = 'Direct assignment' }
        }
        else {
            foreach ($m in (Invoke-AwsJson identitystore list-group-memberships --identity-store-id $sso.IdentityStoreId --group-id $a.PrincipalId).GroupMemberships) {
                $members += [pscustomobject]@{ User = $userNames[$m.MemberId.UserId]; PermissionSet = $psName; GrantedThrough = "Group $($groupNames[$a.PrincipalId])" }
            }
        }
    }
    $holders += $members

    $role = $roles | Where-Object { $_.RoleName -like "AWSReservedSSO_${psName}_*" } | Select-Object -First 1
    if (-not $role) { continue }
    foreach ($s in $servers) {
        $context = @()
        if ($s.Project) { $context += "ContextKeyName=aws:ResourceTag/Project,ContextKeyValues=$($s.Project),ContextKeyType=string" }
        if ($s.Environment) { $context += "ContextKeyName=aws:ResourceTag/Environment,ContextKeyValues=$($s.Environment),ContextKeyType=string" }
        $simArgs = @('iam', 'simulate-principal-policy', '--policy-source-arn', $role.Arn,
            '--action-names', 'ec2:StartInstances', 'ec2:StopInstances', 'ec2:RebootInstances', 'ssm:StartSession', 'ec2:TerminateInstances',
            '--resource-arns', "arn:aws:ec2:${Region}:${account}:instance/$($s.InstanceId)")
        if ($context) { $simArgs += '--context-entries'; $simArgs += $context }
        $ok = @((Invoke-AwsJson @simArgs).EvaluationResults | Where-Object { $_.EvalDecision -eq 'allowed' } | ForEach-Object { $_.EvalActionName })
        if (-not $ok) { continue }
        $labels = @()
        if ($ok -contains 'ssm:StartSession') { $labels += 'Log in' }
        if ($ok -contains 'ec2:StartInstances') { $labels += 'Start' }
        if ($ok -contains 'ec2:StopInstances') { $labels += 'Stop' }
        if ($ok -contains 'ec2:RebootInstances') { $labels += 'Reboot' }
        if ($ok -contains 'ec2:TerminateInstances') { $labels += 'Terminate' }
        foreach ($m in $members) {
            $access += [pscustomobject]@{ Server = $s.Server; User = $m.User; Can = $labels -join ', '; PermissionSet = $psName }
        }
    }
}

"USERS WITH AWS ACCESS"
$holders | Sort-Object User, PermissionSet | Format-Table -AutoSize | Out-String -Width 200

"WHO CAN OPERATE EACH SERVER"
$access | Sort-Object Server, User | Format-Table -AutoSize | Out-String -Width 200

$noOne = $servers | Where-Object { $access.Server -notcontains $_.Server } | ForEach-Object { $_.Server }
if ($noOne) { "No Identity Center user can operate: $($noOne -join ', ')" }
"Not listed: this account's root user and IAM users, whose access is managed outside Identity Center."
