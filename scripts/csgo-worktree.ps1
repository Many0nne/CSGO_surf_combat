<#
.SYNOPSIS
  Cree, reutilise et demarre (ou arrete, ou supprime) un worktree CSGO avec son propre serveur Rojo.

.DESCRIPTION
  Une branche = un worktree worktrees\csgo-<slug> = un slot N (le checkout principal etant le slot 0, port 34872) :
  `rojo serve` du worktree ecoute sur le port 34872+N. Rien de versionne n'est modifie : port, pid et journal du serveur
  sont dans worktrees\.run\<slug>.port|.pid|.log, hors du worktree (git status y reste propre, meme sur une vieille branche).

  Idempotent : a relancer sans risque au debut de chaque tache. Un worktree deja present sur la bonne branche est
  reutilise (modifications et slot conserves). Par defaut le script demarre `rojo serve` en arriere-plan et attend que
  http://localhost:<port>/api/rojo reponde. -NoUp : sans demarrer.

  Le worktree recoit un .claude\settings.local.json (exclu de git) qui autorise sa session Claude a ecrire dans
  worktrees\.briefs (compte rendu du brief /delegate) et dans %TEMP%, malgre blockWritesOutsideWorkingDirectories.

  Studio ne suit qu'un serveur Rojo par fenetre. Avec le plugin Rojo modifie (tools\rojo-plugin), -AcquireStudio l'y
  connecte seul et la liberation le renvoie sur 34872 ; sinon connexion a la main (mode Edit, plugin Rojo, port, Connect).

  Registre de nettoyage (worktrees\.owners.json, lu par csgo-worktree-cleanup.ps1) : la session Claude qui lance le
  script est inscrite comme utilisatrice du worktree. Quand ses threads T3 ne sont plus actifs, Rojo est arrete ;
  quand la PR de la branche est mergee (ou fermee), le worktree est supprime (si tout est commite et pousse).

.EXAMPLE
  .\scripts\csgo-worktree.ps1 feature/x                 # cree/reutilise et demarre rojo serve (branche creee depuis main si absente)
  .\scripts\csgo-worktree.ps1 fix/y -Base feature/x     # nouvelle branche creee depuis une autre base
  .\scripts\csgo-worktree.ps1 feature/x -NoUp           # sans demarrer Rojo
  .\scripts\csgo-worktree.ps1 feature/x -Stop           # arrete Rojo
  .\scripts\csgo-worktree.ps1 feature/x -Remove         # arrete Rojo, supprime le worktree (branche conservee)

  Pour /delegate :
  .\scripts\csgo-worktree.ps1 feature/x -NoUp -NoRegister     # creer sans inscrire la session courante
  .\scripts\csgo-worktree.ps1 feature/x -RegisterThread <id>  # inscrire seulement un thread T3 (rien d'autre)

  Studio partage (une seule fenetre Studio pour tous les worktrees, verrou worktrees\.run\studio.lock) :
  .\scripts\csgo-worktree.ps1 feature/x -AcquireStudio                # reserve Studio, ou sort en code 2 avec le detenteur
  .\scripts\csgo-worktree.ps1 feature/x -AcquireStudio -WaitStudio 20 # attend jusqu'a 20 min qu'il se libere
  .\scripts\csgo-worktree.ps1 feature/x -ReleaseStudio                # libere (aussi fait par -Stop et -Remove)
  .\scripts\csgo-worktree.ps1 feature/x -StudioStatus                 # detenteur actuel et port auquel Studio est connecte
  Le verrou retient les sessions Claude qui l'ont pris pour sa branche (et leurs threads T3) : tant que l'une d'elles
  travaille (thread actif, ou transcript ecrit depuis moins de 30 min), le nettoyage n'arrete pas son Rojo et une autre
  branche ne le reprend pas, meme si elle n'est pas inscrite (#718). Il est repris d'office si son worktree est supprime
  ou son Rojo arrete, ou si ni ces sessions ni les threads inscrits de la branche ne sont plus actifs. Une session seule
  a le tenir peut le deplacer sur une autre branche.
#>
param(
  [Parameter(Position = 0, Mandatory = $true)][string]$Branch,
  [string]$Base = 'main',
  [int]$Slot = 0,
  [switch]$NoUp,
  [switch]$Stop,
  [switch]$Remove,
  [switch]$NoRegister,
  [string]$RegisterThread,
  [switch]$AcquireStudio,
  [int]$WaitStudio = 0,
  [switch]$ReleaseStudio,
  [switch]$StudioStatus
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 't3-threads.ps1')
. (Join-Path $PSScriptRoot 'csgo-worktree-common.ps1')

# Racine du checkout principal, meme si le script est lance depuis la copie d'un worktree.
$commonDir = git -C $PSScriptRoot rev-parse --path-format=absolute --git-common-dir
$root = (Resolve-Path (Split-Path -Parent $commonDir)).Path
$worktrees = Join-Path $root 'worktrees'
$runDir = Join-Path $worktrees '.run'
$slug = Get-Slug $Branch
$dir = Join-Path $worktrees "csgo-$slug"
$portFile = Join-Path $runDir "$slug.port"
$pidFile = Join-Path $runDir "$slug.pid"
$logFile = Join-Path $runDir "$slug.log"
$ownersFile = Join-Path $worktrees '.owners.json'
$basePort = 34872

# Cette methode permet d'autoriser la session Claude du worktree a ecrire son compte rendu (worktrees\.briefs) et ses
# fichiers temporaires (%TEMP%) : ajoute ces dossiers a .claude\settings.local.json (ignore par git), sans toucher au reste.
function Set-AgentSettings {
  $exclude = Join-Path $commonDir 'info\exclude'
  $pattern = '.claude/settings.local.json'
  if (-not ((Test-Path $exclude) -and ((Get-Content $exclude) -contains $pattern))) {
    New-Item -ItemType Directory -Force (Split-Path -Parent $exclude) | Out-Null
    Add-Content -Path $exclude -Value $pattern
  }
  $dirs = @((Join-Path $worktrees '.briefs'), [IO.Path]::GetTempPath().TrimEnd('\', '/'))
  $file = Join-Path $dir '.claude\settings.local.json'
  $settings = [pscustomobject]@{}
  if (Test-Path $file) {
    try { $settings = Get-Content -Raw $file | ConvertFrom-Json } catch { Write-Warning "$file illisible : non modifie."; return }
    if ($null -eq $settings) { $settings = [pscustomobject]@{} }
  }
  if (-not $settings.PSObject.Properties['permissions']) { $settings | Add-Member permissions ([pscustomobject]@{}) }
  $current = @($settings.permissions.additionalDirectories | Where-Object { $_ })
  $missing = @($dirs | Where-Object { $current -notcontains $_ })
  if (-not $missing) { return }
  $settings.permissions | Add-Member -Force additionalDirectories @($current + $missing)
  New-Item -ItemType Directory -Force (Split-Path -Parent $file) | Out-Null
  # UTF-8 sans BOM (le Set-Content -Encoding UTF8 de PowerShell 5.1 en ajoute un).
  [IO.File]::WriteAllText($file, ($settings | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
}

# Cette methode permet de modifier le registre des worktrees sans perdre l'ajout d'un autre agent lorsque plusieurs scripts
# l'ecrivent en meme temps (relu puis remplace sous mutex) ; $false, avec un avertissement, si rien n'a pu etre ecrit.
function Update-Owners([scriptblock]$Edit) {
  New-Item -ItemType Directory -Force $worktrees | Out-Null
  Invoke-Locked 'csgo-worktree-registry' 60 {
    $owners = @()
    try { $owners = @(Read-Owners $ownersFile) } catch [FormatException] {
      # Contenu abime : mis de cote et recommence, sans bloquer la tache (#590).
      $kept = "$ownersFile.illisible-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
      Copy-Item $ownersFile $kept
      Write-Warning "$ownersFile illisible : copie dans $kept, registre recommence."
    } catch {
      # Fichier verrouille, contenu sain : rien n'est reecrit, les entrees des autres worktrees seraient perdues.
      Write-Warning "$ownersFile inaccessible, '$Branch' non mis a jour dans le registre : $($_.Exception.Message)"
      return $false
    }
    $owners = @(& $Edit $owners)
    $written = Write-FileAtomic $ownersFile (ConvertTo-Json @($owners) -Depth 4)
    if (-not $written) { Write-Warning "$ownersFile occupe : '$Branch' non mis a jour dans le registre." }
    return $written
  }
}

# Cette methode permet d'inscrire la session Claude courante (ou le thread T3 donne) comme utilisatrice de la branche
# lorsque le script cree ou reutilise un worktree depuis Claude Code, ou quand /delegate a cree son thread ; $false si elle echoue.
function Register-Owner([string]$Thread) {
  $session = if ($Thread) { $null } else { $env:CLAUDE_CODE_SESSION_ID }
  if (-not ($session -or $Thread)) { return $true }
  # Le thread T3 (stable meme apres /clear) ; vide si la session ne tourne pas dans T3.
  $t = if ($session) { Invoke-T3Threads thread-of $session } else { $Thread }
  Update-Owners {
    param($owners)
    # @() : PowerShell deroule le tableau renvoye, une seule entree reviendrait comme objet nu (sans +=).
    $owners = @($owners)
    $entry = $owners | Where-Object { $_.branch -eq $Branch } | Select-Object -First 1
    if (-not $entry) {
      $entry = [pscustomobject]@{ branch = $Branch; sessions = @(); threads = @() }
      $owners += $entry
    }
    if ($session -and $session -notin $entry.sessions) { $entry.sessions = @($entry.sessions) + $session }
    if ($t -and $t -notin $entry.threads) { $entry.threads = @($entry.threads) + $t }
    $owners
  }
}

# Cette methode permet de retirer la branche du registre lorsque son worktree vient d'etre supprime.
function Unregister-Owner {
  if (-not (Test-Path $ownersFile)) { return }
  [void](Update-Owners { param($owners) $owners | Where-Object { $_.branch -ne $Branch } })
}

# Cette methode permet de savoir si une ref git existe dans le depot principal.
function Test-Ref([string]$Ref) {
  git -C $root show-ref --verify --quiet $Ref
  return ($LASTEXITCODE -eq 0)
}

# Cette methode permet de savoir si le dossier est un worktree enregistre du depot (et pas un reliquat).
function Test-WorktreeRegistered {
  $target = (Resolve-Path $dir).Path -replace '\\', '/'
  [bool](git -C $root worktree list --porcelain | Where-Object { $_ -eq "worktree $target" })
}

# Cette methode permet de connaitre la branche qui occupe le dossier du worktree lorsque deux noms de branche donnent le
# meme slug (feature/a-b et feature-a/b) ; $null si le dossier est libre ou bien celui de la branche demandee.
function Get-SlugRival {
  if (-not ((Test-Path $dir) -and (Test-WorktreeRegistered))) { return $null }
  $current = git -C $dir branch --show-current
  if ($current -and $current -ne $Branch -and (Get-Slug $current) -eq $slug) { return $current }
  return $null
}

# Cette methode permet de savoir si un port local est deja ecoute par un processus.
function Test-PortBusy([int]$Port) {
  [bool](Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)
}

# Cette methode permet de lire le pid du Rojo lance pour un worktree lorsqu'il tourne encore, sinon 0. Windows recycle les pid :
# seul un pwsh dont la commande ecrit dans le journal du worktree compte (#590).
function Get-RojoPid([string]$ForSlug = $slug, [switch]$Sure) {
  $file = Join-Path $runDir "$ForSlug.pid"
  if (-not (Test-Path $file)) { return 0 }
  $id = [int]("$(Get-Content $file -Raw)".Trim() -as [int])
  if ($id -le 0 -or (Get-Process -Id $id -ErrorAction SilentlyContinue).ProcessName -ne 'pwsh') { return 0 }
  $command = "$((Get-CimInstance Win32_Process -Filter "ProcessId = $id" -ErrorAction SilentlyContinue).CommandLine)"
  # Commande illisible (pwsh lance en administrateur) : suppose Rojo, sauf avec -Sure (avant de le tuer).
  if (-not $command) { return $(if ($Sure) { 0 } else { $id }) }
  $log = "\.run\$ForSlug.log'"
  if ($command -like '*rojo*serve*' -and $command.IndexOf($log, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $id }
  return 0
}

# Cette methode permet de savoir si le serveur Rojo lance pour un worktree (celui de la branche par defaut) tourne encore.
function Test-RojoRunning([string]$ForSlug = $slug) { (Get-RojoPid $ForSlug) -gt 0 }

# Cette methode permet de renvoyer le code HTTP d'une URL, ou $null si rien ne repond. Options communes a pwsh 7 et a Windows
# PowerShell 5.1 : -SkipHttpErrorCheck n'existe pas en 5.1, ou toute reponse passait pour une absence de reponse (#835).
function Get-UrlCode([string]$Url) {
  try { return [int](Invoke-WebRequest -Uri $Url -TimeoutSec 3 -UseBasicParsing).StatusCode } catch {
    # Code d'erreur HTTP (404, 500...) : leve en exception dans les deux versions, avec la reponse.
    if ($_.Exception.Response) { return [int]$_.Exception.Response.StatusCode }
    return $null
  }
}

# Cette methode permet d'attendre que Rojo reponde 200 sur /api/rojo lorsqu'il demarre ; s'arrete apres 30 s,
# ou des que son processus est mort. Renvoie le dernier code.
function Wait-Rojo([string]$Url) {
  $code = $null
  for ($i = 0; $i -lt 30; $i++) {
    $code = Get-UrlCode $Url
    if ($code -eq 200) { break }
    if (-not (Test-RojoRunning)) { break }
    Start-Sleep -Seconds 1
  }
  return $code
}

# Cette methode permet d'arreter le Rojo du worktree : arbre du pid enregistre, puis tout processus rojo qui ecoute
# encore sur le port du slot. Renvoie $true si quelque chose a ete arrete.
function Stop-Rojo([int]$Port) {
  $stopped = $false
  $rojoPid = Get-RojoPid -Sure
  if ($rojoPid) { $stopped = Stop-ProcessTree $rojoPid }
  elseif (Test-RojoRunning) { Write-Warning "Processus $(Get-RojoPid) non identifiable (lance en administrateur ?) : non arrete." }
  if ($Port -gt 0) {
    $listeners = @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty OwningProcess -Unique)
    foreach ($p in $listeners) {
      if ((Get-Process -Id $p -ErrorAction SilentlyContinue).ProcessName -eq 'rojo' -and (Stop-ProcessTree $p)) { $stopped = $true }
    }
  }
  if ($stopped -or -not (Test-RojoRunning)) { Remove-Item -Force -ErrorAction SilentlyContinue $pidFile }
  return $stopped
}

$studioLock = Join-Path $runDir 'studio.lock'

# Cette methode permet de lire le verrou Studio (branche, port, depuis) lorsqu'on veut savoir qui utilise Studio ; $null si libre.
function Get-StudioLock {
  if (-not (Test-Path $studioLock)) { return $null }
  try { return Get-Content $studioLock -Raw | ConvertFrom-Json } catch { return $null }
}

# Cette methode permet de savoir si une session Claude a ecrit son transcript depuis moins de 30 min, lorsqu'il faut dire
# si la session qui a pris le verrou Studio travaille encore (meme logique que csgo-worktree-cleanup.ps1).
function Test-RecentSession([string]$SessionId) {
  $claudeDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
  $limit = (Get-Date).AddMinutes(-30)
  [bool](Get-ChildItem (Join-Path $claudeDir "projects\*\$SessionId.jsonl") -File -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -gt $limit })
}

# Cette methode permet de savoir si une des sessions qui ont pris le verrou Studio pour sa branche travaille encore (thread
# T3 actif, ou transcript recent si T3 la montre au repos entre deux runs), lorsqu'une autre branche demande Studio (#718).
function Test-StudioHolderActive($Lock) {
  $sessions = @($Lock.sessions | Where-Object { $_ })
  if (@($sessions | Where-Object { Test-RecentSession $_ })) { return $true }
  $threads = @(@($Lock.threads) + @(foreach ($s in $sessions) { Invoke-T3Threads thread-of $s }) | Where-Object { $_ } | Select-Object -Unique)
  if (-not $threads) { return $false }
  # Statut illisible (Python absent, base verrouillee) : detenteur considere actif, comme au nettoyage (#697).
  $raw = Invoke-T3Threads status @threads
  $states = if ($raw) { $raw | ConvertFrom-Json }
  return [bool](-not $states -or @($threads | Where-Object { $states.$_ -eq 'active' }))
}

# Cette methode permet de dire pourquoi le detenteur du verrou Studio ne l'utilise plus (worktree supprime, Rojo arrete,
# threads T3 tous termines) lorsqu'une autre branche le demande ; renvoie $null si le detenteur est encore actif.
function Get-StudioLockStaleReason($Lock) {
  $holderSlug = Get-Slug $Lock.branch
  if (-not (Test-Path (Join-Path $worktrees "csgo-$holderSlug"))) { return 'worktree supprime' }
  # La session qui demande Studio est seule a tenir le verrou (pour une autre branche) : elle le deplace.
  $holders = @($Lock.sessions | Where-Object { $_ })
  if ($env:CLAUDE_CODE_SESSION_ID -and $holders -and -not @($holders | Where-Object { $_ -ne $env:CLAUDE_CODE_SESSION_ID })) {
    return 'meme session'
  }
  if (-not (Test-RojoRunning $holderSlug)) { return 'Rojo arrete' }
  # Session qui a pris le verrou encore au travail, inscrite ou non au registre : verrou garde (#718).
  if (Test-StudioHolderActive $Lock) { return $null }
  # Registre illisible : aucun thread connu, le verrou est garde.
  $entry = try { Read-Owners $ownersFile | Where-Object { $_.branch -eq $Lock.branch } | Select-Object -First 1 } catch { $null }
  $threads = @($entry.threads | Where-Object { $_ })
  if ($threads) {
    $raw = Invoke-T3Threads status @threads
    $states = if ($raw) { $raw | ConvertFrom-Json }
    if ($states -and -not @($threads | Where-Object { $states.$_ -eq 'active' })) { return 'threads T3 termines' }
  }
  return $null
}

# Cette methode permet de lister les ports Rojo (checkout principal et worktrees) auxquels Studio est connecte en ce moment,
# lorsqu'il faut dire a l'agent ou a l'utilisateur s'il doit faire Disconnect avant de se connecter ailleurs.
function Get-StudioConnectedPorts {
  $ports = @($basePort) + @(Get-ChildItem -Path $runDir -Filter '*.port' -File -ErrorAction SilentlyContinue |
      ForEach-Object { [int](Get-Content $_.FullName) })
  @(Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue |
      Where-Object { $_.LocalPort -in $ports } | Select-Object -ExpandProperty LocalPort -Unique | Sort-Object)
}

# Cette methode permet de decrire en une ligne le detenteur du verrou Studio lorsqu'on l'affiche.
function Format-StudioLock($Lock) { "'$($Lock.branch)' (port $($Lock.port), depuis $($Lock.since))" }

# Cette methode permet d'executer une action sur le verrou Studio sous un mutex systeme, lorsque deux agents le demandent en meme temps.
# 180 s : plus que le demarrage du serveur de commande, le plus long de ce qui se fait sous ce mutex.
function Invoke-StudioLocked([scriptblock]$Action) { Invoke-Locked 'csgo-studio-lock' 180 $Action }

$studioTarget = Join-Path $runDir 'studio.target'
$studioStateFile = Join-Path $runDir 'studio.status'
# Serveur de commande partage entre les projets du poste (tools/rojo-plugin/README.md) : registre des projets, journal
# et pid dans un dossier commun. ROJO_AUTOCONNECT_DIR : autre dossier (bac a sable des tests).
$controlPort = 34870
# Version du protocole du serveur (VERSION de control-server.luau) : un serveur plus recent, lance par un autre projet,
# est garde ; un plus ancien est remplace.
$controlVersion = 3
$controlDir = if ($env:ROJO_AUTOCONNECT_DIR) { $env:ROJO_AUTOCONNECT_DIR } else { Join-Path $env:LOCALAPPDATA 'RojoAutoconnect' }
$controlPidFile = Join-Path $controlDir 'control.pid'
# Place(s) Roblox de CSGO : le plugin d'une autre place (autre projet) ne suit pas les cibles de ce script.
$placeIds = @('91817475928288')

# Cette methode permet d'inscrire CSGO dans le registre du serveur de commande (sa place, son port principal, ses
# fichiers cible et etat) lorsqu'il publie une cible ; reecrit a chaque fois, l'inscription suit le checkout courant.
function Register-AutoconnectProject {
  $projects = Join-Path $controlDir 'projects'
  New-Item -ItemType Directory -Force $projects | Out-Null
  $entry = [pscustomobject]@{ name = 'csgo'; placeIds = $placeIds; mainPort = $basePort; target = $studioTarget; status = $studioStateFile }
  # Remplacement atomique : le serveur ne lit jamais une inscription absente ou a moitie ecrite. S'il echoue, l'inscription
  # precedente reste valable (memes chemins) : la reservation continue.
  $file = Join-Path $projects 'csgo.json'
  if (-not (Write-FileAtomic $file ($entry | ConvertTo-Json -Compress))) {
    Write-Warning "Inscription $file non mise a jour (fichier occupe) : l'ancienne est gardee."
  }
}

# Cette methode permet d'executer une action sur le serveur de commande sous un mutex commun a tous les projets du poste,
# lorsque deux scripts (CSGO, Fling a Dummy) voudraient le demarrer en meme temps ; abandonne apres 60 s d'attente.
function Invoke-ControlLocked([scriptblock]$Action) {
  $m = New-Object System.Threading.Mutex($false, 'Local\rojo-autoconnect-control')
  try {
    $owned = try { $m.WaitOne(60000) } catch [System.Threading.AbandonedMutexException] { $true }
    if (-not $owned) { Write-Warning 'Serveur de commande du plugin occupe depuis 60 s : non verifie.'; return }
    try { & $Action } finally { $m.ReleaseMutex() }
  } finally { $m.Dispose() }
}

# Cette methode permet de lire la version du serveur de commande qui ecoute sur 34870 lorsqu'il faut decider de le garder ;
# -1 s'il ne repond pas (absent ou lent), 0 s'il annonce un ancien protocole (csgo-control 2), sinon sa version.
function Get-RojoControlVersion([int]$TimeoutSec = 3) {
  # 127.0.0.1 et pas localhost : le serveur n'ecoute qu'en IPv4, et l'essai prealable de ::1 prend plus d'une seconde.
  # -UseBasicParsing : sans lui, Windows PowerShell 5.1 demande une confirmation, donc echoue en mode non interactif (#835).
  try { $health = (Invoke-WebRequest "http://127.0.0.1:$controlPort/health" -TimeoutSec $TimeoutSec -UseBasicParsing).Content } catch { return -1 }
  if ("$health" -match '^rojo-control (\d+)$') { return [int]$Matches[1] }
  return 0
}

# Cette methode permet de lire la version d'un fichier control-server.luau (ligne VERSION) lorsqu'on decide de remplacer
# la copie commune ; 0 si le fichier manque ou n'annonce pas de version.
function Get-ControlFileVersion([string]$Path) {
  if (-not (Test-Path $Path)) { return 0 }
  $m = Select-String -Path $Path -Pattern '^local VERSION = "rojo-control (\d+)"' | Select-Object -First 1
  if ($m) { return [int]$m.Matches[0].Groups[1].Value }
  return 0
}

# Cette methode permet d'arreter un processus du serveur de commande lorsque son pid est enregistre dans un fichier ;
# un pid recycle par Windows apres un redemarrage (autre programme) n'est pas touche.
function Stop-RojoControlPid([string]$PidFile) {
  if (-not (Test-Path $PidFile)) { return }
  $old = [int](Get-Content $PidFile)
  $cmd = (Get-CimInstance Win32_Process -Filter "ProcessId = $old" -ErrorAction SilentlyContinue).CommandLine
  if ($cmd -like '*control-server.luau*') { [void](Stop-ProcessTree $old) }
}

# Cette methode permet de demarrer le serveur de commande du plugin Rojo modifie (tools/rojo-plugin) lorsqu'il ne
# tourne pas encore, ou dans une version plus ancienne ; sans le plugin modifie dans Studio, il ne sert a rien mais ne gene pas.
function Start-RojoControl {
  Invoke-ControlLocked {
    $running = Get-RojoControlVersion
    $listening = [bool](Get-NetTCPConnection -LocalPort $controlPort -State Listen -ErrorAction SilentlyContinue)
    # Pas de reponse alors qu'un processus ecoute : serveur peut-etre juste lent, on lui laisse une seconde chance.
    if ($running -lt 0 -and $listening) { $running = Get-RojoControlVersion 10 }
    if ($running -ge $controlVersion) { return }
    $lune = (Get-Command lune -ErrorAction SilentlyContinue).Source
    $server = Join-Path $PSScriptRoot '..\tools\rojo-plugin\control-server.luau'
    # Verifie avant d'arreter quoi que ce soit : un script sans serveur a lancer laisse tourner celui en place.
    if (-not ($lune -and (Test-Path $server))) { return }
    # Ancienne version (ou serveur bloque) encore lancee, par ce projet ou un autre : arretee avant d'en lancer une.
    @(Get-NetTCPConnection -LocalPort $controlPort -State Listen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique) |
      Where-Object { (Get-Process -Id $_ -ErrorAction SilentlyContinue).ProcessName -eq 'lune' } | ForEach-Object { [void](Stop-ProcessTree $_) }
    Stop-RojoControlPid $controlPidFile
    # Fichiers du serveur d'avant #589 (dans worktrees\.run) : arretes et retires une fois.
    $legacyPid = Join-Path $runDir 'rojo-control.pid'
    Stop-RojoControlPid $legacyPid
    Remove-Item -Force -ErrorAction SilentlyContinue $legacyPid, (Join-Path $runDir 'rojo-control.log')
    # Copie commune (celle que lancent les autres projets) : remplacee seulement par une version plus recente, puis
    # lancee ; tous les projets du poste lancent ainsi la plus recente.
    New-Item -ItemType Directory -Force $controlDir | Out-Null
    $shared = Join-Path $controlDir 'control-server.luau'
    if ((Get-ControlFileVersion $server) -gt (Get-ControlFileVersion $shared)) { Copy-Item -Force $server $shared }
    # Chemins entre apostrophes dans -Command : une apostrophe du chemin (nom d'utilisateur) y est doublee.
    $q = { param($s) "'" + ($s -replace "'", "''") + "'" }
    $log = Join-Path $controlDir 'control.log'
    $command = "& $(& $q $lune) run $(& $q $shared) $(& $q $controlDir) *>$(& $q $log)"
    # Dossier de travail = racine du checkout principal (le shim Rokit de lune y trouve rokit.toml) : pas un worktree,
    # que le serveur bloquerait a sa suppression.
    $proc = Start-Process -FilePath (Get-Command pwsh).Source -WorkingDirectory $root -WindowStyle Hidden -PassThru `
      -ArgumentList '-NoProfile', '-NonInteractive', '-Command', $command
    Set-Content -Path $controlPidFile -Value $proc.Id
    # Mutex garde jusqu'a ce que le serveur reponde (shim Rokit lent au premier lancement : 20 s au moins) : le script
    # suivant ne le prend pas pour un serveur absent.
    for ($i = 0; $i -lt 40; $i++) {
      if ((Get-RojoControlVersion 1) -ge $controlVersion) { return }
      Start-Sleep -Milliseconds 500
    }
    Write-Warning "Le serveur de commande du plugin ne repond pas sur $controlPort : voir $log."
  }
}

# Cette methode permet de publier le port Rojo que Studio doit suivre lorsque le verrou change de main ;
# chaine vide = deconnecter. Le plugin modifie ne reagit qu'au changement de `rev`, renvoyee par la methode.
function Set-StudioTarget([string]$Port) {
  New-Item -ItemType Directory -Force $runDir | Out-Null
  $rev = [string](Get-Date).Ticks
  [pscustomobject]@{ port = $Port; rev = $rev } | ConvertTo-Json -Compress | Set-Content $studioTarget
  Register-AutoconnectProject
  Start-RojoControl
  return $rev
}

# Cette methode permet d'attendre que le plugin modifie signale sa connexion pour cette cible (meme `rev`, meme port)
# lorsque -AcquireStudio vient de la publier ; renvoie $false apres le delai (plugin officiel, Studio ferme ou en Play).
function Wait-StudioConnected([string]$Rev, [int]$Port, [int]$Seconds = 15) {
  for ($i = 0; $i -lt $Seconds; $i++) {
    $s = try { Get-Content $studioStateFile -Raw -ErrorAction Stop | ConvertFrom-Json } catch { $null }
    if ($s -and $s.rev -eq $Rev -and $s.state -eq 'connected' -and $s.port -eq "$Port") { return $true }
    Start-Sleep -Seconds 1
  }
  return $false
}

# Cette methode permet de liberer le verrou Studio lorsqu'il est tenu par la branche courante (fin de verification, -Stop, -Remove) ;
# Studio est alors renvoye vers le checkout principal s'il sert, sinon deconnecte.
function Release-StudioLock {
  Invoke-StudioLocked {
    $lock = Get-StudioLock
    if ($lock -and $lock.branch -eq $Branch) {
      Remove-Item -Force $studioLock
      $mainUp = (Get-UrlCode "http://localhost:$basePort/api/rojo") -eq 200
      [void](Set-StudioTarget $(if ($mainUp) { "$basePort" } else { '' }))
      return $true
    }
    return $false
  }
}

$exists = Test-Path $dir
$currentPort = if (Test-Path $portFile) { [int](Get-Content $portFile) } else { 0 }

if ($StudioStatus) {
  $lock = Get-StudioLock
  Write-Host $(if ($lock) { "Studio reserve par $(Format-StudioLock $lock)." } else { 'Studio libre.' })
  $conn = Get-StudioConnectedPorts
  Write-Host $(if ($conn) { "Studio connecte au(x) port(s) Rojo : $($conn -join ', ')." } else { "Studio n'est connecte a aucun serveur Rojo." })
  return
}

if ($ReleaseStudio) {
  Write-Host $(if (Release-StudioLock) { "Studio libere par '$Branch'." } else { "Studio n'etait pas reserve par '$Branch'." })
  return
}

# Toutes les actions qui suivent visent le dossier, le port et le Rojo du slug : refusees s'ils sont a une autre branche.
$rival = Get-SlugRival
if ($rival) { throw "$dir appartient a la branche '$rival', dont le nom donne le meme dossier que '$Branch' : rien n'est modifie." }

if ($AcquireStudio) {
  # Sans Rojo, le verrou serait aussitot considere comme abandonne (et Studio n'aurait rien a suivre).
  if (-not (Test-RojoRunning)) { throw "Rojo ne tourne pas pour '$Branch' : lancer d'abord .\scripts\csgo-worktree.ps1 $Branch." }
  $deadline = (Get-Date).AddMinutes($WaitStudio)
  # Detenteur retenu dans le verrou, inscrit ou non au registre (relecteur, thread lance dans un worktree existant) :
  # le nettoyage et les autres branches le laissent tranquille tant qu'il travaille (#718).
  $holderSession = $env:CLAUDE_CODE_SESSION_ID
  $holderThread = if ($holderSession) { Invoke-T3Threads thread-of $holderSession }
  while ($true) {
    $result = Invoke-StudioLocked {
      $lock = Get-StudioLock
      $taken = $null
      if ($lock -and $lock.branch -ne $Branch) {
        $stale = Get-StudioLockStaleReason $lock
        if (-not $stale) { return @{ ok = $false; lock = $lock } }
        $taken = "verrou de $(Format-StudioLock $lock) repris ($stale)"
      }
      New-Item -ItemType Directory -Force $runDir | Out-Null
      $same = $lock -and $lock.branch -eq $Branch
      $since = if ($same) { $lock.since } else { Get-Date -Format 'yyyy-MM-dd HH:mm' }
      # Meme branche : les sessions qui tenaient deja le verrou restent detentrices (delegue et relecteur ensemble).
      $sessions = @(@(if ($same) { $lock.sessions }) + @($holderSession) | Where-Object { $_ } | Select-Object -Unique)
      $threads = @(@(if ($same) { $lock.threads }) + @($holderThread) | Where-Object { $_ } | Select-Object -Unique)
      [pscustomobject]@{ branch = $Branch; port = $currentPort; since = $since; sessions = $sessions; threads = $threads } |
        ConvertTo-Json | Set-Content $studioLock
      $rev = Set-StudioTarget "$currentPort"
      return @{ ok = $true; taken = $taken; rev = $rev }
    }
    if ($result.ok) { break }
    if ((Get-Date) -ge $deadline) {
      Write-Host "Studio occupe par $(Format-StudioLock $result.lock)."
      Write-Host "Continuer le travail sans Studio, puis relancer avec -AcquireStudio (ou -WaitStudio <minutes> pour attendre)."
      exit 2
    }
    Start-Sleep -Seconds 15
  }
  if ($result.taken) { Write-Host "Note : $($result.taken)." }
  Write-Host "Studio reserve pour '$Branch' (port $currentPort). Liberer des la verification finie : -ReleaseStudio."
  if (Wait-StudioConnected $result.rev $currentPort) { Write-Host "Studio connecte au port $currentPort (plugin Rojo CSGO autoconnect)." }
  else {
    $conn = Get-StudioConnectedPorts
    Write-Host "Studio ne s'est pas connecte seul (plugin officiel, Studio ferme ou en Play ? voir tools/rojo-plugin/README.md)."
    $from = if ($conn) { "Disconnect dans le plugin Rojo (connecte au port $($conn -join ', ')), puis " } else { '' }
    Write-Host "Connexion (mode Edit, pas en Play) : $($from)plugin Rojo > port $currentPort > Connect."
  }
  return
}

if ($RegisterThread) {
  if (-not (Register-Owner $RegisterThread)) { throw "Thread $RegisterThread non inscrit pour '$Branch' : relancer." }
  Write-Host "Thread $RegisterThread inscrit pour le nettoyage de '$Branch'."
  return
}

if ($Stop -or $Remove) {
  # Meme mutex que le demarrage : un Rojo en train d'etre lance par un autre agent est attendu, puis arrete.
  $s = Invoke-Locked "csgo-rojo-$slug" 60 { Stop-Rojo $currentPort }
  if (Test-RojoRunning) { throw "Rojo de '$Branch' toujours en marche : Windows refuse de l'arreter (lance en administrateur ?)." }
  Write-Host $(if ($s) { "Rojo arrete (port $currentPort)." } else { "Aucun Rojo en cours pour '$Branch'." })
  if (Release-StudioLock) { Write-Host "Studio libere par '$Branch'." }
  if ($Stop) { return }
}

# Cette methode permet de supprimer le worktree et ses traces (port, journal, registre) lorsqu'il n'a plus de modification locale.
function Remove-Worktree {
  # Relu ici : un autre agent a pu creer ou supprimer le worktree pendant l'attente du mutex.
  $exists = Test-Path $dir
  if ($exists) {
    if (Test-WorktreeRegistered) {
      if (git -C $dir status --porcelain) { throw "Modifications non commitees dans $dir : commiter ou annuler avant -Remove." }
      git -C $root worktree remove --force $dir
      if ($LASTEXITCODE -ne 0) { throw "Suppression echouee : fermer les terminaux ouverts dans $dir (y compris le repertoire courant d'une session Claude), puis relancer -Remove." }
    } elseif (-not (Get-ChildItem -Path $dir -Recurse -File -Force)) {
      # Reliquat d'un -Remove interrompu : git a deja desinscrit le worktree, il ne reste que des dossiers vides.
      Remove-Item -Recurse -Force $dir -Confirm:$false
    } else {
      throw "$dir n'est pas un worktree git mais contient des fichiers : a verifier et supprimer a la main."
    }
  }
  Remove-Item -Force -ErrorAction SilentlyContinue $portFile, $logFile
  Unregister-Owner
  Write-Host $(if ($exists) { "Worktree supprime (branche '$Branch' conservee)." } else { "Rien a supprimer : pas de worktree $dir." })
}

if ($Remove) {
  Invoke-Locked 'csgo-worktree-create' 600 { Remove-Worktree }
  return
}

# Cette methode permet de reserver le port du worktree lorsqu'il est cree ou reutilise : le port donne (-Slot), sinon celui deja
# attribue, sinon le premier libre (ni reserve par un autre worktree, ni ecoute). `fresh` : reserve par cet appel.
function Reserve-Port {
  $known = if (Test-Path $portFile) { [int](Get-Content $portFile) } else { 0 }
  $used = @(Get-ChildItem -Path $runDir -Filter '*.port' -File -ErrorAction SilentlyContinue |
      Where-Object { $_.FullName -ne $portFile } | ForEach-Object { [int](Get-Content $_.FullName) })
  # Port partage avec un autre worktree : l'arret de l'un couperait le Rojo de l'autre.
  if ($Slot -gt 0 -and $used -contains ($basePort + $Slot)) { throw "Slot $Slot (port $($basePort + $Slot)) deja reserve par un autre worktree : choisir un autre -Slot." }
  $n = $Slot
  # Port attribue deux fois avant #590 : garde seulement par celui dont le Rojo tourne.
  if ($n -le 0 -and $known -gt 0 -and ($used -notcontains $known -or (Test-RojoRunning))) { $n = $known - $basePort }
  if ($n -le 0) {
    $n = 1
    while (($used -contains ($basePort + $n)) -or (Test-PortBusy ($basePort + $n))) { $n++ }
  }
  if ($known -ne $basePort + $n) {
    New-Item -ItemType Directory -Force $runDir | Out-Null
    if (-not (Write-FileAtomic $portFile "$($basePort + $n)")) { throw "$portFile occupe : port non reserve, relancer." }
  }
  return @{ port = $basePort + $n; fresh = $known -le 0 }
}

# Cette methode permet de creer le worktree de la branche lorsqu'il n'existe pas : branche existante (locale ou origin)
# reprise, sinon creee depuis la base. Sortie de git vers la console, pour ne pas se meler aux valeurs renvoyees.
function New-Worktree {
  $hasOrigin = (git -C $root remote) -contains 'origin'
  if ($hasOrigin) { git -C $root fetch origin --quiet | Out-Host }
  if (Test-Ref "refs/heads/$Branch") {
    git -C $root worktree add $dir $Branch | Out-Host
  } elseif ($hasOrigin -and (Test-Ref "refs/remotes/origin/$Branch")) {
    git -C $root worktree add --track -b $Branch $dir "origin/$Branch" | Out-Host
  } else {
    # Base locale en avance sur origin (commits pas encore pousses) : on part de la locale pour ne pas les perdre de vue.
    $start = $Base
    if ($hasOrigin -and (Test-Ref "refs/remotes/origin/$Base")) {
      Invoke-Native { git -C $root merge-base --is-ancestor "origin/$Base" $Base 2>$null }
      $localAhead = ($LASTEXITCODE -eq 0) -and ((git -C $root rev-parse $Base) -ne (git -C $root rev-parse "origin/$Base"))
      if ($localAhead) { Write-Warning "'$Base' local est en avance sur origin/$Base : branche creee depuis le local (penser a pousser $Base)." }
      else { $start = "origin/$Base" }
    }
    git -C $root worktree add -b $Branch $dir $start | Out-Host
  }
  if ($LASTEXITCODE -ne 0) { throw "git worktree add a echoue" }
}

# Cette methode permet de preparer le worktree (dossier verifie ou cree, port, reglages) lorsqu'une tache demarre ; renvoie son
# port. Une creation qui echoue rend le port qu'elle venait de reserver.
function Initialize-Worktree {
  # Dossier existant : reutilise s'il est sur la bonne branche, sinon on bloque avant toute action.
  $present = Test-Path $dir
  if ($present) {
    if (-not (Test-WorktreeRegistered)) { throw "$dir existe mais n'est pas un worktree du depot (reliquat ? -Remove puis relancer)." }
    $current = git -C $dir branch --show-current
    if ($current -ne $Branch) { throw "$dir est sur '$current' au lieu de '$Branch'." }
  }
  $reserved = Reserve-Port
  if (-not $present) {
    try { New-Worktree } catch {
      if ($reserved.fresh) { Remove-Item -Force -ErrorAction SilentlyContinue $portFile }
      throw
    }
  }
  Set-AgentSettings
  return $reserved.port
}

# Un agent a la fois (meme port attribue deux fois, .git\config verrouille par git, #590), meme si le dossier existe deja :
# un autre agent est peut-etre encore en train de le remplir. Worktree existant : inscrit avant l'attente, pour que le nettoyage
# ne le supprime pas pendant ce temps. Nouveau : inscrit une fois pret, un echec ne laisse pas d'entree orpheline.
$reused = $exists -and (Test-WorktreeRegistered) -and (git -C $dir branch --show-current) -eq $Branch
if ($reused -and -not $NoRegister) { [void](Register-Owner) }
$port = Invoke-Locked 'csgo-worktree-create' 600 { Initialize-Worktree }
$Slot = $port - $basePort
if (-not $reused -and -not $NoRegister) { [void](Register-Owner) }

# Cette methode permet de demarrer le Rojo du worktree en arriere-plan lorsqu'il ne tourne pas, et d'enregistrer son pid.
function Start-Rojo {
  if (-not (Test-RojoRunning)) {
    if (Test-PortBusy $port) { throw "Port $port deja pris par un autre processus : liberer le port ou relancer avec -Slot <autre>." }
    $rojo = (Get-Command rojo -ErrorAction SilentlyContinue).Source
    if (-not $rojo) { throw "rojo introuvable : lancer ``rokit install`` dans $root." }
    $proc = Start-Process -FilePath (Get-Command pwsh).Source -WorkingDirectory $dir -WindowStyle Hidden -PassThru `
      -ArgumentList '-NoProfile', '-NonInteractive', '-Command', "& '$rojo' serve default.project.json --port $port *> '$logFile'"
    Set-Content -Path $pidFile -Value $proc.Id
  }
}

$rojoCode = $null
if (-not $NoUp) {
  # Delegue et relecteur sur la meme branche : un seul lance Rojo, l'autre le trouve en route.
  Invoke-Locked "csgo-rojo-$slug" 60 { Start-Rojo }
  $rojoCode = Wait-Rojo "http://localhost:$port/api/rojo"
}

Write-Host ""
Write-Host "Worktree '$Branch' : $dir (slot $Slot)"
# Cette methode permet de formater l'etat du serveur pour le resume ([OK (200)] attendu par les briefs /delegate).
function Format-State($Code) { if ($NoUp) { '' } elseif ($Code -eq 200) { '  [OK (200)]' } else { "  [NE REPOND PAS$(if ($Code) { " ($Code)" })]" } }
Write-Host "  rojo : http://localhost:$port$(Format-State $rojoCode)"
if ($NoUp) { Write-Host "Rojo non demarre (-NoUp) : relancer sans -NoUp pour le demarrer."; return }
Write-Host "  journal : $logFile"
Write-Host "  Studio : -AcquireStudio l'y connecte (plugin Rojo CSGO autoconnect), sinon plugin Rojo > port $port > Connect (mode Edit)."
if ($rojoCode -ne 200) { throw "Rojo ne repond pas sur le port $port : voir $logFile." }
