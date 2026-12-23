# Aide commune (dot-source) a csgo-worktree.ps1 et csgo-worktree-cleanup.ps1 : slug, mutex, ecriture atomique, registre.
# Doit rester compatible avec Windows PowerShell 5.1 : csgo-worktree.ps1 y est parfois lance (`powershell -File`, #835).

# Cette methode permet de calculer le nom de dossier d'une branche lorsqu'on cherche son worktree ou ses fichiers d'etat.
function Get-Slug([string]$Branch) { $Branch -replace '[^A-Za-z0-9._-]', '-' }

# Cette methode permet d'appeler un programme (git, gh, taskkill) dont on redirige les erreurs lorsque son echec est prevu :
# sous Windows PowerShell 5.1, une ligne d'erreur redirigee arrete le script si ErrorActionPreference vaut Stop.
function Invoke-Native([scriptblock]$Call) {
  $ErrorActionPreference = 'Continue'
  & $Call
}

# Cette methode permet d'arreter un processus et ses enfants ; renvoie $false lorsque Windows le refuse (lance en administrateur).
function Stop-ProcessTree([int]$Id) {
  Invoke-Native { taskkill /PID $Id /T /F *> $null }
  return ($LASTEXITCODE -eq 0) -or -not (Get-Process -Id $Id -ErrorAction SilentlyContinue)
}

# Cette methode permet d'executer une action sous un mutex du poste lorsque plusieurs agents lancent les scripts en meme
# temps ; un detenteur tue ne bloque pas les suivants, et une attente trop longue leve une erreur.
function Invoke-Locked([string]$MutexName, [int]$TimeoutSec, [scriptblock]$Action) {
  $mutex = New-Object System.Threading.Mutex($false, "Local\$MutexName")
  $mutexOwned = $false
  try {
    try { $mutexOwned = $mutex.WaitOne($TimeoutSec * 1000) } catch [System.Threading.AbandonedMutexException] { $mutexOwned = $true }
    if (-not $mutexOwned) { throw "Verrou $MutexName toujours pris par un autre script apres $TimeoutSec s : relancer plus tard." }
    & $Action
  } finally {
    if ($mutexOwned) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
  }
}

# Cette methode permet de remplacer un fichier d'un bloc (UTF-8 sans BOM) lorsqu'un autre processus peut le lire au meme
# moment : il voit l'ancien contenu ou le nouveau, jamais un morceau. Renvoie $false si le fichier reste occupe.
function Write-FileAtomic([string]$File, [string]$Text) {
  $tmp = "$File.$PID.tmp"
  [IO.File]::WriteAllText($tmp, $Text, [Text.UTF8Encoding]::new($false))
  try {
    for ($i = 1; $i -le 10; $i++) {
      try {
        # [NullString] : un $null passe a un parametre string arrive en "" (chemin vide refuse), pas en null.
        if (Test-Path $File) { [IO.File]::Replace($tmp, $File, [NullString]::Value) } else { [IO.File]::Move($tmp, $File) }
        return $true
      } catch [System.IO.IOException], [System.UnauthorizedAccessException] {
        # Fichier ouvert au meme moment par un lecteur ou par l'antivirus : on reessaie.
        Start-Sleep -Milliseconds 100
      }
    }
    return $false
  } finally {
    Remove-Item -Force -ErrorAction SilentlyContinue $tmp
  }
}

# Cette methode permet de lire le registre des worktrees (.owners.json) lorsqu'on doit l'enrichir ou nettoyer, chaque entree
# ramenee a la forme { branch, sessions[], threads[] } (fichier absent ou vide, ancien format, PS 5.1). Contenu abime : erreur
# FormatException ; fichier seulement verrouille : l'erreur d'acces, a ne pas confondre (le contenu est sain).
function Read-Owners([string]$File) {
  $parsed = $null
  for ($i = 1; ; $i++) {
    $raw = $null
    try {
      if (-not (Test-Path $File)) { return }
      $raw = [IO.File]::ReadAllText($File)
      if (-not $raw.Trim()) { return }
      $parsed = $raw | ConvertFrom-Json
      break
    } catch {
      # Ecriture en cours par une ancienne version du script (non atomique) : second essai avant de conclure.
      if ($i -ge 10) {
        if ($null -eq $raw) { throw }
        throw [FormatException]::new("registre $File illisible : $($_.Exception.Message)")
      }
      Start-Sleep -Milliseconds 200
    }
  }
  # foreach deroule le tableau JSON : Windows PowerShell 5.1 le renvoie d'un bloc (un seul objet Object[]).
  foreach ($o in $parsed) {
    if (-not $o.branch) { continue }
    [pscustomobject]@{
      branch = [string]$o.branch
      sessions = @($o.sessions | Where-Object { $_ })
      threads = @($o.threads | Where-Object { $_ })
    }
  }
}
