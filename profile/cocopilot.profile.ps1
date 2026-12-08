# cocopilot profile functions — dot-sourced from your PowerShell profile by
# the marker block install.ps1 writes there. Everything resolves off this
# file's own location, so `cocopilot-update` (git pull) refreshes these
# functions with no profile edits. Safe to re-source at any time.

$script:CocopilotRoot = Split-Path -Parent $PSScriptRoot

function copilot-opus {
    # Plain copilot CLI pinned to claude-opus-5.5 with cocopilot's default flags.
    copilot --model claude-opus-5.5 --effort medium --context long_context --autopilot --allow-all @args
}

function copilot-terra {
    # Plain copilot CLI pinned to gpt-5.6-terra with cocopilot's default flags.
    copilot --model gpt-5.6-terra --effort medium --context long_context --autopilot --allow-all @args
}

function copilot-sol {
    # Plain copilot CLI pinned to gpt-6.2-sol with cocopilot's default flags.
    copilot --model gpt-6.2-sol --effort medium --context long_context --autopilot --allow-all @args
}

function Get-CocopilotProfileMailboxDir {
    # The target's mailbox directory, resolved by cocopilot's own resolver in
    # a child scope, so its helper functions never land in the caller's
    # session.
    param([Parameter(Mandatory)][string]$RepoPath)
    $resolvedRepoPath = (Resolve-Path -LiteralPath $RepoPath).Path
    return & {
        param($commonScript, $target)
        . $commonScript
        Get-CocopilotMailboxDir -RepoPath $target
    } (Join-Path $script:CocopilotRoot "scripts\_common.ps1") $resolvedRepoPath
}

function Initialize-CocopilotMailboxIfMissing {
    param(
        [Parameter(Mandatory)][string]$RepoPath,
        [switch]$AllowNonGit
    )
    $mailboxDir = Get-CocopilotProfileMailboxDir -RepoPath $RepoPath
    # Only the core files: a missing delivery cursor must stay missing, so
    # that agent's first watch replays the log instead of skipping it.
    $required = @("implementer.json", "agent-a.md", "agent-b.md", "session.log.md") |
        ForEach-Object { Join-Path $mailboxDir $_ }
    if (@($required | Where-Object { -not (Test-Path -LiteralPath $_) }).Count -gt 0) {
        & (Join-Path $script:CocopilotRoot "scripts\init-mailbox.ps1") -RepoPath $RepoPath -AllowNonGit:$AllowNonGit
    }
}

function cocopilot-start {
    # Inits the mailbox if missing, then opens both agent windows paired on
    # $RepoPath. -ContextRoot grants a read-only search scope across a
    # workspace of sibling repos (see COLLABORATION.md "Workspace context").
    # -AllowNonGit pairs directly on a workspace root that isn't itself a git
    # repo (see init-mailbox.ps1 -AllowNonGit). -Name/-SessionName names both
    # agent windows/tabs "<name> - agent a/b". Assign models/settings with
    # the typed AgentA*/AgentB* parameters; omitted models open the picker.
    # -Transport direct wakes the agents with native peer messages instead
    # of background watches (see start-agents.ps1 -Transport).
    # Advanced, like every named cocopilot command: a mistyped switch is an
    # error instead of being silently ignored.
    [CmdletBinding()]
    param(
        [string]$RepoPath = (Get-Location).Path,
        [string]$ContextRoot,
        [Alias("Name")][string]$SessionName,
        [string]$NameA,
        [string]$NameB,
        [string]$AgentACommand,
        [string[]]$AgentAArgs,
        [string]$AgentAModel,
        [ValidateSet("none", "minimal", "low", "medium", "high", "xhigh", "max")][string]$AgentAEffort,
        [ValidateSet("default", "long_context")][string]$AgentAContext,
        [string]$AgentBCommand,
        [string[]]$AgentBArgs,
        [string]$AgentBModel,
        [ValidateSet("none", "minimal", "low", "medium", "high", "xhigh", "max")][string]$AgentBEffort,
        [ValidateSet("default", "long_context")][string]$AgentBContext,
        [switch]$AllowNonGit,
        [switch]$UseWindowsTerminal,
        [ValidateSet("mailbox", "direct")][string]$Transport
    )
    Initialize-CocopilotMailboxIfMissing -RepoPath $RepoPath -AllowNonGit:$AllowNonGit
    $extra = @{}
    foreach ($parameterName in @(
        "ContextRoot", "SessionName", "NameA", "NameB",
        "AgentACommand", "AgentAArgs", "AgentAModel", "AgentAEffort", "AgentAContext",
        "AgentBCommand", "AgentBArgs", "AgentBModel", "AgentBEffort", "AgentBContext", "Transport"
    )) {
        if ($PSBoundParameters.ContainsKey($parameterName)) {
            $extra[$parameterName] = $PSBoundParameters[$parameterName]
        }
    }
    # ContainsKey (not truthiness): start-agents.ps1's own -UseWindowsTerminal
    # now defaults to $true, so an explicit :$false must still be forwarded -
    # `if ($UseWindowsTerminal)` would silently swallow it.
    if ($PSBoundParameters.ContainsKey('UseWindowsTerminal')) { $extra.UseWindowsTerminal = [bool]$UseWindowsTerminal }
    & (Join-Path $script:CocopilotRoot "scripts\start-agents.ps1") -RepoPath $RepoPath @extra
}

function cocopilot-models {
    # Shows models available to the current Copilot account plus each model's
    # supported effort/context settings. -Raw returns reusable descriptor
    # objects; -NoFallback requires exact account-aware discovery.
    [CmdletBinding()]
    param(
        [switch]$Raw,
        [switch]$NoFallback
    )
    & (Join-Path $script:CocopilotRoot "scripts\list-models.ps1") -Raw:$Raw -NoFallback:$NoFallback
}

function cocopilot-prompt {
    # Copies the paste-ready (re)start prompt for one role to the clipboard —
    # session-context banner + role instructions, fully resolved to
    # $RepoPath. Paste into a fresh copilot-opus/copilot-sol window if
    # one crashes or you add a role manually; "verifier" renders the
    # read-only fresh-eyes role for a brand-new session. In a pair launched
    # with -Transport direct a fresh window cannot be woken by its peer:
    # restart a crashed window with `copilot --resume <its registered id>`
    # instead (render-prompt.ps1 warns with that id). The mailbox lives outside
    # the target: start such a window with --add-dir <pair dir> (the banner's
    # Mailbox line) and --add-dir <cocopilot install>. -AllowNonGit pairs
    # directly on a workspace root that isn't itself a git repo (see
    # init-mailbox.ps1 -AllowNonGit). -Transport only asserts the pair's
    # transport; the default "auto" follows its mailbox's sessions.json (see
    # render-prompt.ps1 -Transport).
    param(
        [Parameter(Mandatory)][ValidateSet("a", "b", "verifier")][string]$Agent,
        [string]$RepoPath = (Get-Location).Path,
        [string]$ContextRoot,
        [switch]$AllowNonGit,
        [ValidateSet("auto", "mailbox", "direct")][string]$Transport = "auto"
    )
    if ($Agent -eq "verifier") {
        # The verifier is read-only end to end: never initialize for it. It
        # needs the ownership record and the pinned VERIFY_REQUEST.
        $mailboxDir = Get-CocopilotProfileMailboxDir -RepoPath $RepoPath
        $missing = @(@("implementer.json", "verify-request.md") |
                Where-Object { -not (Test-Path -LiteralPath (Join-Path $mailboxDir $_)) })
        if ($missing.Count -gt 0) {
            throw "No pinned VERIFY_REQUEST at '$RepoPath' (missing: $($missing -join ', ')) - the active implementer posts one with write-lane.ps1 -VerifyRequest. Nothing was copied."
        }
    } else {
        Initialize-CocopilotMailboxIfMissing -RepoPath $RepoPath -AllowNonGit:$AllowNonGit
    }
    $extra = @{}
    if ($ContextRoot) { $extra.ContextRoot = $ContextRoot }
    $prompt = & (Join-Path $script:CocopilotRoot "scripts\render-prompt.ps1") -Agent $Agent -RepoPath $RepoPath -Transport $Transport @extra
    $prompt | Set-Clipboard
    Write-Host "cocopilot $(if ($Agent -eq 'verifier') { 'verifier' } else { "agent-$Agent" }) prompt for '$RepoPath' copied to clipboard - paste it into that window." -ForegroundColor Green
}

function cocopilot-cleanup {
    # Removes $RepoPath's cocopilot mailbox (its pair directory outside the
    # target, and a legacy in-repo .mailbox/ with its ignore rule). -WhatIf
    # previews and -Confirm asks before each removal. With -Recurse, treats
    # $RepoPath as a search root and cleans up every repository with a
    # legacy .mailbox/ found at or below it (e.g. run in C:\Repos to clean
    # every paired repo underneath, and every pair directory whose target
    # lies there). -List shows every pair directory
    # read-only; -PairId cleans one by its id, for a moved or deleted target.
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$RepoPath = (Get-Location).Path,
        [switch]$Recurse,
        [switch]$List,
        [string]$PairId
    )
    # cleanup-mailbox.ps1 asks ShouldProcess itself. Only an explicitly given
    # -WhatIf or -Confirm (also :$false) is passed on, so an omitted one
    # never overrides the caller's $WhatIfPreference or $ConfirmPreference.
    $forwarded = @{}
    if ($PSBoundParameters.ContainsKey("WhatIf")) { $forwarded.WhatIf = $PSBoundParameters["WhatIf"] }
    if ($PSBoundParameters.ContainsKey("Confirm")) { $forwarded.Confirm = $PSBoundParameters["Confirm"] }
    if ($PSBoundParameters.ContainsKey("PairId")) { $forwarded.PairId = $PairId }
    & (Join-Path $script:CocopilotRoot "scripts\cleanup-mailbox.ps1") -RepoPath $RepoPath -Recurse:$Recurse -List:$List @forwarded
}

$script:CocopilotLauncherCommands = [ordered]@{
    start   = "Pair two agents on a repository"
    prompt  = "Copy an agent's (re)start prompt to the clipboard"
    models  = "Show the available models and their settings"
    cleanup = "Remove mailboxes when you're done"
    update  = "Update cocopilot (git pull + re-register)"
}

function Get-CocopilotLauncherParameterLines {
    # One line per parameter of a cocopilot command, read from the function
    # itself so the menu never drifts from the real parameters.
    param([Parameter(Mandatory)][System.Management.Automation.CommandInfo]$Command)
    $common = [System.Management.Automation.PSCmdlet]::CommonParameters
    foreach ($parameter in $Command.Parameters.Values) {
        if ($parameter.Name -in $common) { continue }
        $line = "  -$($parameter.Name)"
        if ($parameter.ParameterType -ne [switch]) {
            $validateSet = $parameter.Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] } | Select-Object -First 1
            $line += if ($validateSet) { " <$($validateSet.ValidValues -join '|')>" } else { " <$($parameter.ParameterType.Name)>" }
        }
        $notes = @()
        if ($parameter.Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] -and $_.Mandatory }) { $notes += "required" }
        if ($parameter.Aliases.Count -gt 0) { $notes += "alias: " + (($parameter.Aliases | ForEach-Object { "-$_" }) -join ", ") }
        $userDefault = $PSDefaultParameterValues["$($Command.Name):$($parameter.Name)"]
        if ($null -ne $userDefault) { $notes += "your default: $userDefault" }
        if ($notes.Count -gt 0) { $line += "   ($($notes -join '; '))" }
        $line
    }
}

function Invoke-CocopilotLauncherMenu {
    # The interactive menu behind a bare `cocopilot`: pick a command, see its
    # parameters, type the ones you want, and it runs the resulting command
    # line exactly as if you had typed it (and puts it in your history).
    $names = @($script:CocopilotLauncherCommands.Keys)
    Write-Host ""
    Write-Host "cocopilot - what do you want to run?" -ForegroundColor Cyan
    for ($i = 0; $i -lt $names.Count; $i++) {
        Write-Host ("  {0}) {1,-8} {2}" -f ($i + 1), $names[$i], $script:CocopilotLauncherCommands[$names[$i]])
    }
    Write-Host "  q) quit"

    $name = $null
    while (-not $name) {
        $choice = (Read-Host "Choice").Trim()
        if ($choice -eq "" -or $choice -eq "q") { return }
        $number = 0
        if ([int]::TryParse($choice, [ref]$number) -and $number -ge 1 -and $number -le $names.Count) { $name = $names[$number - 1] }
        elseif ($choice -in $names) { $name = $choice }
        else { Write-Host "Type 1-$($names.Count), a command name, or q." -ForegroundColor Yellow }
    }

    $command = Get-Command "cocopilot-$name" -CommandType Function
    $parameterLines = @(Get-CocopilotLauncherParameterLines -Command $command)
    if ($parameterLines.Count -gt 0) {
        Write-Host ""
        Write-Host "Parameters of $($command.Name):" -ForegroundColor Cyan
        $parameterLines | ForEach-Object { Write-Host $_ }
        Write-Host ""
        $typed = (Read-Host "Parameters (Enter for none)").Trim()
    } else {
        $typed = ""
    }

    $commandLine = "$($command.Name) $typed".TrimEnd()
    $parseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseInput($commandLine, [ref]$null, [ref]$parseErrors) | Out-Null
    if (@($parseErrors).Count -gt 0) {
        Write-Host "Could not read those parameters: $($parseErrors[0].Message) Nothing was run." -ForegroundColor Red
        return
    }
    Write-Host "> $commandLine" -ForegroundColor DarkGray
    Add-CocopilotLauncherHistory -CommandLine $commandLine
    . ([scriptblock]::Create($commandLine))
}

function Add-CocopilotLauncherHistory {
    # Puts the command the menu built into the PSReadLine history, so the up
    # arrow repeats it without the menu.
    param([Parameter(Mandatory)][string]$CommandLine)
    if ("Microsoft.PowerShell.PSConsoleReadLine" -as [type]) {
        [Microsoft.PowerShell.PSConsoleReadLine]::AddToHistory($CommandLine)
    }
}

function cocopilot {
    # `cocopilot` alone opens the launcher menu. `cocopilot <command> [params]`
    # runs cocopilot-<command> (start, prompt, models, cleanup, update);
    # parameters without a command go to cocopilot-start, so
    # `cocopilot -AllowNonGit` equals `cocopilot-start -AllowNonGit`.
    if ($args.Count -eq 0) {
        Invoke-CocopilotLauncherMenu
        return
    }
    $name = "start"
    $rest = @($args)
    if ($rest[0] -is [string] -and $rest[0] -in $script:CocopilotLauncherCommands.Keys) {
        $name = $rest[0]
        $rest = @($rest | Select-Object -Skip 1)
    } elseif ($rest[0] -is [string] -and $rest[0] -notlike "-*") {
        throw "Unknown cocopilot command '$($rest[0])'. Use one of: $(@($script:CocopilotLauncherCommands.Keys) -join ', '), or run 'cocopilot' for the menu."
    }
    $command = Get-Command "cocopilot-$name" -CommandType Function

    # $args holds the raw tokens: rebuild named parameters from them. A switch
    # never takes the next token, and "-Switch:`$false" arrives as two items.
    $named = @{}
    $positional = [System.Collections.Generic.List[object]]::new()
    for ($i = 0; $i -lt $rest.Count; $i++) {
        $token = $rest[$i]
        if ($token -is [string] -and $token -match '^-([A-Za-z]\w*)(:?)$') {
            $parameterName = $Matches[1]
            $hasColon = $Matches[2] -eq ":"
            $parameter = $command.Parameters.Values |
                Where-Object { $_.Name -eq $parameterName -or $_.Aliases -contains $parameterName } | Select-Object -First 1
            $isSwitch = $parameter -and $parameter.ParameterType -eq [switch]
            if ($hasColon -and $i + 1 -lt $rest.Count) { $named[$parameterName] = $rest[++$i] }
            elseif ($isSwitch -or $i + 1 -ge $rest.Count) { $named[$parameterName] = $true }
            else { $named[$parameterName] = $rest[++$i] }
        } else {
            $positional.Add($token)
        }
    }
    $positionalArgs = @($positional)
    & $command @positionalArgs @named
}

function cocopilot-update {
    # git pull + re-register: reruns install.ps1 on this install. (A new
    # shell — or dot-sourcing the snippet at the global scope — picks up
    # any changed functions; a dot-source inside this function would not.)
    [CmdletBinding()]
    param()
    & (Join-Path $script:CocopilotRoot "install.ps1") -InstallDir $script:CocopilotRoot
}
