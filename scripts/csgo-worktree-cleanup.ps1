<#
.SYNOPSIS
  Libere les ressources des worktrees CSGO dont les threads T3 ne sont plus actifs (settled, archives ou supprimes),
  en deux paliers :
  - PR de la branche pas encore mergee (ou pas de PR) : arret du serveur Rojo seulement
    (reversible, relancer csgo-worktree.ps1 <branche> pour reprendre) ;
  - PR de la branche mergee, ou fermee sans merge, et aucune PR encore ouverte : suppression du worktree
    (csgo-worktree.ps1 -Remove) ; la branche locale est aussi supprimee si la PR est mergee, gardee si elle est fermee
    sans merge. Fermer ou archiver un thread ne supprime jamais rien a lui seul.
  Un thread settled qui recoit un nouveau message redevient actif : rien n'est touche. Une session inscrite
  pas encore rattachee a un thread (premier tour en cours) et active depuis moins de 30 min bloque aussi l'entree.
  Une session qui tient le verrou Studio de la branche, inscrite ou non, garde son Rojo tant que son thread est actif ou
  qu'elle a ecrit son transcript depuis moins de 30 min ; elle ne retient pas un worktree dont la PR est close (#718).
  Le lien worktree -> threads vient du registre worktrees\.owners.json, rempli par csgo-worktree.ps1.
  Garde-fous de suppression : rien n'est supprime s'il reste des modifications non commitees, ou des commits
  absents d'origin (sauf ceux contenus dans une PR mergee, cas du squash-merge avec branche distante supprimee).
  A chaque passage, le checkout principal est avance en fast-forward sur origin/main s'il est sur main sans modification ;
  sinon la raison est journalisee (branche, fichiers modifies, erreur de git).
  Lance toutes les 10 minutes par la tache planifiee "CSGO worktree cleanup" (install-cleanup-task.ps1) ;
  journal dans worktrees\.cleanup.log.
  Compte GitHub : GH_CONFIG_DIR est lu dans .claude\settings.local.json du checkout principal s'il y est declare.

.EXAMPLE
  .\scripts\csgo-worktree-cleanup.ps1 -DryRun
#>
param([switch]$DryRun)

$ErrorActionPreference = 'Stop'
# Racine du checkout principal, meme si le script est lance depuis la copie d'un worktree.
$root = (Resolve-Path (Split-Path -Parent (git -C $PSScriptRoot rev-parse --path-format=absolute --git-common-dir))).Path
$ownersFile = Join-Path $root 'worktrees\.owners.json'
$logFile = Join-Path $root 'worktrees\.cleanup.log'
$runDir = Join-Path $root 'worktrees\.run'
. (Join-Path $PSScriptRoot 't3-threads.ps1')
. (Join-Path $PSScriptRoot 'csgo-worktree-common.ps1')
$worktreeScript = Join-Path $PSScriptRoot 'csgo-worktree.ps1'
$repo = 'Many0nne/CSGO_surf_combat'
$mainBranch = 'main'

# Compte gh du projet : la tache planifiee tourne hors de Claude, elle reprend donc le GH_CONFIG_DIR declare pour Claude
# dans .claude\settings.local.json (non versionne) ; sans ce fichier, gh utilise son compte actif par defaut.
$localSettings = Join-Path $root '.claude\settings.local.json'
if (-not $env:GH_CONFIG_DIR -and (Test-Path $localSettings)) {
  try {
    $ghConfigDir = (Get-Content $localSettings -Raw | ConvertFrom-Json).env.GH_CONFIG_DIR
    if ($ghConfigDir) { $env:GH_CONFIG_DIR = $ghConfigDir }
  } catch { Write-Host "settings.local.json illisible, compte gh par defaut : $_" }
}

# Cette methode permet de tracer une decision du nettoyage (console et journal) lorsqu'un worktree est arrete, garde ou supprime ;
# avec -Once, un message deja present dans la fin du journal n'est pas repete (execution toutes les 10 minutes).
function Write-Log([string]$Message, [switch]$Once) {
  $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm') $Message"
  Write-Host $line
  if ($DryRun) { return }
  if ($Once -and (Test-Path $logFile) -and (@(Get-Content $logFile -Tail 200) -replace '^\S+ \S+ ', '') -contains $Message) { return }
  Add-Content $logFile $line
}

# Cette methode permet de savoir si une session Claude a ecrit son transcript recemment (moins de 30 min),
# lorsqu'elle n'est pas encore rattachee a un thread T3, ou qu'elle tient le verrou Studio : elle est alors consideree comme active.
function Test-RecentSession([string]$SessionId) {
  $claudeDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
  $limit = (Get-Date).AddMinutes(-30)
  # Chemin complet avec joker de dossier : `projects\*` + -Filter ne descend pas dans les dossiers de projet (#718).
  [bool](Get-ChildItem (Join-Path $claudeDir "projects\*\$SessionId.jsonl") -File -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -gt $limit })
}

# Cette methode permet de lire l'etat des threads T3 donnes lorsqu'il faut juger s'ils travaillent ; $null si le statut est
# illisible (Python absent, base verrouillee), sans l'erreur que leverait ConvertFrom-Json sur une sortie vide.
function Get-ThreadStates {
  $raw = Invoke-T3Threads status @args
  if ($raw) { $raw | ConvertFrom-Json }
}

# Cette methode permet de lire le verrou Studio sous le mutex de csgo-worktree.ps1 (jamais a moitie ecrit) lorsqu'il faut
# epargner une branche dont le detenteur travaille ; 'occupe' si le mutex ne se libere pas, $null si libre ou illisible.
function Get-StudioLock {
  $file = Join-Path $runDir 'studio.lock'
  $m = New-Object System.Threading.Mutex($false, 'Local\csgo-studio-lock')
  $owned = $false
  try {
    try { $owned = $m.WaitOne(10000) } catch [System.Threading.AbandonedMutexException] { $owned = $true }
    if (-not $owned) { return 'occupe' }
    if (-not (Test-Path $file)) { return $null }
    try { return Get-Content $file -Raw | ConvertFrom-Json } catch { return $null }
  } finally {
    if ($owned) { $m.ReleaseMutex() }
    $m.Dispose()
  }
}

# Cette methode permet de savoir si une session qui tient le verrou Studio de la branche travaille encore (thread actif, ou
# transcript recent si T3 la montre au repos entre deux runs), lorsque le nettoyage s'apprete a arreter son Rojo (#718).
function Test-StudioHolderBusy([string]$Branch) {
  $lock = Get-StudioLock
  # Verrou en cours de modification : on ne sait pas qui le tient, Rojo est garde jusqu'au passage suivant.
  if ($lock -eq 'occupe') { return $true }
  if (-not ($lock -and $lock.branch -eq $Branch)) { return $false }
  $sessions = @($lock.sessions | Where-Object { $_ })
  if (@($sessions | Where-Object { Test-RecentSession $_ })) { return $true }
  $held = @(@($lock.threads) + @(foreach ($s in $sessions) { Invoke-T3Threads thread-of $s }) | Where-Object { $_ } | Select-Object -Unique)
  if (-not $held) { return $false }
  # Statut illisible : detenteur considere actif, comme les threads inscrits (#697).
  $states = Get-ThreadStates @held
  return [bool](-not $states -or @($held | Where-Object { $states.$_ -eq 'active' }))
}

# Cette methode permet de lister les PR d'une branche (etat, commit de tete) lorsqu'il faut savoir si son travail est merge.
function Get-BranchPrs([string]$Branch) {
  $json = Invoke-Native { gh pr list --repo $repo --head $Branch --state all --json number,state,headRefOid 2>$null }
  if ($LASTEXITCODE -ne 0 -or -not $json) { return @() }
  @($json | ConvertFrom-Json)
}

# Cette methode permet de dire pourquoi un worktree ne peut pas etre supprime sans perte lorsqu'il a du travail non pousse ;
# renvoie $null s'il est sur. Les commits deja contenus dans une PR mergee (squash-merge, branche distante supprimee) sont surs.
function Get-UnsafeReason([string]$Dir, [string]$Branch, $Prs) {
  if (@(git -C $Dir status --porcelain).Count -gt 0) { return 'modifications non commitees' }
  $local = @(git -C $Dir rev-list HEAD --not --remotes)
  # Branche rebasee et force-pushee : les anciennes versions des commits ont un equivalent (meme patch) sur origin.
  if ($local -and (git -C $Dir rev-parse --verify -q "refs/remotes/origin/$Branch")) {
    $alreadyPushed = @(git -C $Dir cherry "origin/$Branch" HEAD | Where-Object { $_ -like '- *' } | ForEach-Object { $_.Substring(2) })
    $local = @($local | Where-Object { $_ -notin $alreadyPushed })
  }
  foreach ($pr in @($Prs | Where-Object { $_.state -eq 'MERGED' })) {
    if (-not $local) { break }
    Invoke-Native { git -C $Dir cat-file -e "$($pr.headRefOid)^{commit}" 2>$null }
    if ($LASTEXITCODE -ne 0) { continue }
    $inPr = @(git -C $Dir rev-list $pr.headRefOid)
    $local = @($local | Where-Object { $_ -notin $inPr })
  }
  if ($local.Count -eq 0) { return $null }
  return "$($local.Count) commit(s) absents d'origin"
}

# Cette methode permet de mettre la sortie d'un programme sur une ligne lorsqu'on la journalise.
function Format-NativeOutput($Lines) { (@($Lines | ForEach-Object { "$_".Trim() }) -ne '') -join ' ' }

# Cette methode permet d'avancer le checkout principal sur origin/main lorsqu'il est en retard, pour que la tache planifiee
# tourne avec les scripts merges ; journalise pourquoi c'est impossible (une semaine de retard sans trace, #811).
function Update-MainCheckout {
  $behind = Invoke-Native { git -C $root rev-list --count "$mainBranch..origin/$mainBranch" 2>&1 }
  if ($LASTEXITCODE -ne 0) { Write-Log "MAJ $mainBranch IMPOSSIBLE : $(Format-NativeOutput $behind)" -Once; return }
  # Seulement le nombre : git peut y meler un avertissement.
  if (-not (@($behind) -match '^[1-9]\d*$')) { return }
  # Commit de depart dans le message : -Once ne le repete pas pendant un blocage, mais journalise le blocage suivant.
  $at = git -C $root rev-parse --short $mainBranch
  $current = git -C $root branch --show-current
  if ($current -ne $mainBranch) {
    Write-Log "MAJ $mainBranch SAUTEE ($at) : checkout principal sur '$(if ($current) { $current } else { 'HEAD detachee' })'" -Once
    return
  }
  $dirty = @(git -C $root status --porcelain --untracked-files=no | ForEach-Object { $_.Substring(3) })
  if ($dirty) {
    $files = ($dirty | Select-Object -First 5) -join ', '
    if ($dirty.Count -gt 5) { $files += " et $($dirty.Count - 5) autre(s)" }
    Write-Log "MAJ $mainBranch SAUTEE ($at) : modifications non commitees dans le checkout principal ($files)" -Once
    return
  }
  $out = Invoke-Native { git -C $root merge --ff-only --quiet "origin/$mainBranch" 2>&1 }
  if ($LASTEXITCODE -ne 0) {
    Write-Log "MAJ $mainBranch IMPOSSIBLE ($at) en fast-forward : $(Format-NativeOutput $out)" -Once
  }
}

if (-not (Test-Path $ownersFile)) { return }
# Tache planifiee et lancement manuel peuvent se chevaucher : une seule execution a la fois.
$mutex = New-Object System.Threading.Mutex($false, 'Local\csgo-worktree-cleanup')
if (-not $mutex.WaitOne(0)) { return }
try {
  $fetch = Invoke-Native { git -C $root fetch origin --quiet 2>&1 }
  # Date dans le message : une ligne par jour de panne (-Once), pas une seule pour toutes les pannes.
  if ($LASTEXITCODE -ne 0) { Write-Log "FETCH IMPOSSIBLE le $(Get-Date -Format 'dd/MM') : $(Format-NativeOutput $fetch)" -Once }
  # Scripts du checkout principal (dont celui-ci) a jour apres un merge : pris en compte des le -Remove ci-dessous, et pour
  # ce script au passage suivant.
  if (-not $DryRun) { Update-MainCheckout }
  $day = Get-Date -Format 'dd/MM'
  try { $owners = @(Read-Owners $ownersFile) } catch [FormatException] {
    Write-Log "REGISTRE ILLISIBLE le $day (.owners.json), rien n'est touche : $($_.Exception.Message)" -Once
    return
  } catch {
    Write-Log "REGISTRE VERROUILLE le $day par un autre programme (.owners.json), nettoyage remis au passage suivant" -Once
    return
  }
  foreach ($entry in $owners) {
    $branch = $entry.branch
    $slug = Get-Slug $branch
    $dir = Join-Path $root "worktrees\csgo-$slug"

    # Threads connus, completes par les sessions resolues depuis (session lancee avant la creation de son thread).
    $threads = @($entry.threads | Where-Object { $_ })
    $recentUnresolved = $false
    foreach ($s in $entry.sessions) {
      $t = Invoke-T3Threads thread-of $s
      if ($t) { if ($t -notin $threads) { $threads += $t } }
      elseif (Test-RecentSession $s) { $recentUnresolved = $true }
    }
    # Thread T3 tout juste lance : le lien session -> thread n'est ecrit qu'apres son premier tour.
    if ($recentUnresolved) { continue }
    if (-not $threads) { continue }  # session hors T3 (terminal) : jamais supprime automatiquement
    # Statut illisible (Python absent, base verrouillee) : threads consideres actifs, rien n'est arrete (#697).
    $states = Get-ThreadStates @threads
    if (-not $states) { Write-Log "STATUT T3 ILLISIBLE pour $branch : rien n'est touche" -Once; continue }
    if (@($threads | Where-Object { $states.$_ -notin 'settled', 'archived', 'deleted', 'missing' })) { continue }

    # Travail clos : PR mergee (ou fermee sans merge) et aucune PR encore ouverte sur la branche -> suppression.
    $prs = Get-BranchPrs $branch
    $open = @($prs | Where-Object { $_.state -eq 'OPEN' })
    $delivered = @($prs | Where-Object { $_.state -eq 'MERGED' }) -and -not $open
    $abandoned = -not $delivered -and @($prs | Where-Object { $_.state -eq 'CLOSED' }) -and -not $open

    # Palier 1 : threads termines mais travail non clos (PR ouverte ou absente) -> arret de Rojo seulement.
    if (-not ($delivered -or $abandoned)) {
      if (-not (Test-Path (Join-Path $runDir "$slug.pid"))) { continue }
      # Session qui tient le verrou Studio de la branche, inscrite ou non (relecteur, thread lance dans un worktree
      # existant) : Rojo garde tant qu'elle travaille. Elle ne retient pas un worktree dont la PR est close (#718).
      if (Test-StudioHolderBusy $branch) { continue }
      if ($DryRun) { Write-Host "A ARRETER $branch"; continue }
      # Un refus (dossier d'une autre branche de meme slug) ne doit pas interrompre le nettoyage des suivantes.
      try {
        & $worktreeScript $branch -Stop *>&1 | Out-Null
        Write-Log "ARRETE $branch (threads termines, PR non mergee)"
      } catch { Write-Log "ECHEC $branch : $($_.Exception.Message)" -Once }
      continue
    }

    # Dossier sans .git : reliquat vide d'un -Remove interrompu, git status y lirait le checkout principal.
    if (Test-Path (Join-Path $dir '.git')) {
      $reason = Get-UnsafeReason $dir $branch $prs
      if ($reason) { Write-Log "GARDE $branch (threads termines) : $reason" -Once; continue }
    }
    $why = if ($delivered) { 'PR mergee, threads termines' } else { 'PR fermee sans merge, threads termines' }
    if ($DryRun) { Write-Host "A SUPPRIMER $branch ($why) : csgo-worktree.ps1 $branch -Remove"; continue }
    try {
      & $worktreeScript $branch -Remove *>&1 | Out-Null
      # PR mergee : la branche locale n'a plus d'usage (son travail est sur origin, verifie ci-dessus). Fermee sans merge : gardee.
      if ($delivered) {
        Invoke-Native { git -C $root branch -D $branch *>&1 } | Out-Null
        if ($LASTEXITCODE -eq 0) { $why += ', branche locale supprimee' }
      }
      Write-Log "SUPPRIME $branch ($why)"
    } catch {
      Write-Log "ECHEC $branch : $($_.Exception.Message)" -Once
    }
  }
} finally { $mutex.ReleaseMutex() }
