# Aide commune (dot-source) aux scripts worktree : appelle scripts/t3_threads.py avec un vrai Python.
# Sur ce poste, `python` du PATH est souvent le raccourci du Microsoft Store (WindowsApps) qui n'execute rien (#705, #697).

# Cette methode permet de trouver un interpreteur Python reel (hors raccourci Store) lorsqu'il faut lire la base T3 ;
# renvoie $null s'il n'y en a aucun.
function Get-RealPython {
  foreach ($name in 'python', 'python3') {
    foreach ($cmd in @(Get-Command $name -All -CommandType Application -ErrorAction SilentlyContinue)) {
      if ($cmd.Source -notmatch '\\WindowsApps\\') { return $cmd.Source }
    }
  }
  $py = Get-Command py -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -notmatch '\\WindowsApps\\' } | Select-Object -First 1
  if ($py) { return $py.Source }
  return $null
}

# Cette methode permet d'executer t3_threads.py lorsqu'on veut le statut ou le thread d'une session ; renvoie la sortie texte,
# ou $null si Python est introuvable ou si l'appel echoue (l'appelant doit alors considerer les threads comme actifs).
function Invoke-T3Threads {
  $python = Get-RealPython
  if (-not $python) { return $null }
  # Windows PowerShell 5.1 : une erreur de Python redirigee arreterait le script au lieu de renvoyer $null.
  $ErrorActionPreference = 'Continue'
  $out = & $python -I (Join-Path $PSScriptRoot 't3_threads.py') @args 2>$null
  if ($LASTEXITCODE -ne 0) { return $null }
  return $out
}
