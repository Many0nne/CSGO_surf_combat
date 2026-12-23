<#
  Tests de limites des scripts de worktree (csgo-worktree.ps1, csgo-worktree-cleanup.ps1), dans un bac a sable jetable
  (voir Sandbox.psm1). Chaque test decrit le comportement attendu : un echec signale un bug, pas un test a ajuster.
  Lancement (Windows, pwsh 7, Pester 3.4 livre avec Windows), depuis la racine du depot ou d'un worktree :
    Import-Module Pester -RequiredVersion 3.4.0; Invoke-Pester tests/scripts
  Les tests qui demarrent un faux Rojo ou declarent un pid passent -Slot >= 600 pour rester loin des ports reels.
#>
Import-Module (Join-Path $PSScriptRoot 'Sandbox.psm1') -Force

Describe 'csgo-worktree.ps1 : cycle nominal' {
  $sb = New-Sandbox
  Set-FakeT3 $sb -Sessions @{ 'S-nom' = 'T-nom' } -Threads @{ 'T-nom' = 'active' }
  $p = Get-SbPaths $sb 'feature/1-nominal'

  It 'cree le worktree, reserve le port du slot et inscrit le thread T3' {
    $r = Invoke-Wt $sb @('feature/1-nominal', '-NoUp', '-Slot', '600') 'S-nom'
    $r.Code | Should Be 0
    $p.Dir | Should Exist
    (Get-Content $p.Port) | Should Be '35472'
    $entry = Get-SbOwners $sb | Where-Object { $_.branch -eq 'feature/1-nominal' }
    @($entry.threads) -contains 'T-nom' | Should Be $true
  }

  It 'est idempotent : relance sur le meme worktree garde le slot' {
    $r = Invoke-Wt $sb @('feature/1-nominal', '-NoUp') 'S-nom'
    $r.Code | Should Be 0
    (Get-Content $p.Port) | Should Be '35472'
  }

  It 'demarre Rojo et repond 200, puis -Stop l''arrete' {
    $r = Invoke-Wt $sb @('feature/1-nominal') 'S-nom'
    $r.Output | Should Match 'OK \(200\)'
    $rojoPid = [int](Get-Content $p.Pid)
    (Invoke-Wt $sb @('feature/1-nominal', '-Stop')).Code | Should Be 0
    Start-Sleep -Milliseconds 500
    Test-Alive $rojoPid | Should Be $false
  }

  It 'refuse -Remove avec des modifications non commitees' {
    Set-Content (Join-Path $p.Dir 'brouillon.txt') 'x'
    (Invoke-Wt $sb @('feature/1-nominal', '-Remove')).Code | Should Not Be 0
    $p.Dir | Should Exist
    Remove-Item (Join-Path $p.Dir 'brouillon.txt')
  }

  It '-Remove supprime le worktree, le port et l''entree du registre' {
    (Invoke-Wt $sb @('feature/1-nominal', '-Remove')).Code | Should Be 0
    $p.Dir | Should Not Exist
    $p.Port | Should Not Exist
    @(Get-SbOwners $sb | Where-Object { $_.branch -eq 'feature/1-nominal' }).Count | Should Be 0
  }

  It 'autorise la session du worktree a ecrire dans .briefs et %TEMP%, sans salir git status' {
    $r = Invoke-Wt $sb @('feature/3-reglages', '-NoUp', '-Slot', '602')
    $r.Code | Should Be 0
    $d = (Get-SbPaths $sb 'feature/3-reglages').Dir
    $dirs = @((Get-Content -Raw (Join-Path $d '.claude\settings.local.json') | ConvertFrom-Json).permissions.additionalDirectories)
    $dirs -contains (Join-Path $sb.Repo 'worktrees\.briefs') | Should Be $true
    $dirs -contains [IO.Path]::GetTempPath().TrimEnd('\', '/') | Should Be $true
    Invoke-Git $d status --porcelain | Should BeNullOrEmpty
  }

  It 'garde les reglages deja presents dans settings.local.json et ne duplique rien a la relance' {
    $d = (Get-SbPaths $sb 'feature/3-reglages').Dir
    $f = Join-Path $d '.claude\settings.local.json'
    Set-Content $f '{ "env": { "X": "1" }, "permissions": { "additionalDirectories": ["C:\\autre"] } }'
    (Invoke-Wt $sb @('feature/3-reglages', '-NoUp')).Code | Should Be 0
    (Invoke-Wt $sb @('feature/3-reglages', '-NoUp')).Code | Should Be 0
    $s = Get-Content -Raw $f | ConvertFrom-Json
    $s.env.X | Should Be '1'
    @($s.permissions.additionalDirectories).Count | Should Be 3
    @($s.permissions.additionalDirectories)[0] | Should Be 'C:\autre'
  }

  It 'accepte une branche avec des accents' {
    $r = Invoke-Wt $sb @('feature/2-réglages', '-NoUp', '-Slot', '601')
    $r.Code | Should Be 0
    (Get-SbPaths $sb 'feature/2-réglages').Dir | Should Exist
  }

  Remove-Sandbox $sb
}

Describe 'csgo-worktree.ps1 : entrees qui se chevauchent ou echouent' {
  $sb = New-Sandbox
  Set-FakeT3 $sb -Sessions @{ 'S-c' = 'T-c' } -Threads @{ 'T-c' = 'active' }

  It 'deux branches au meme slug : -Remove de l''une ne supprime pas le worktree de l''autre' {
    (Invoke-Wt $sb @('feature/a-b', '-NoUp', '-Slot', '602')).Code | Should Be 0
    Invoke-Wt $sb @('feature-a/b', '-Remove') | Out-Null
    (Get-SbPaths $sb 'feature/a-b').Dir | Should Exist
  }

  It 'deux branches au meme slug : -Stop et -RegisterThread de l''une ne touchent pas au Rojo ni au registre de l''autre' {
    $rojo = Start-FakeRojo $sb 'feature/a-b'
    (Invoke-Wt $sb @('feature-a/b', '-Stop')).Code | Should Not Be 0
    (Invoke-Wt $sb @('feature-a/b', '-RegisterThread', 'T-c')).Code | Should Not Be 0
    Test-Alive $rojo | Should Be $true
    @(Get-SbOwners $sb | Where-Object { $_.branch -eq 'feature-a/b' }).Count | Should Be 0
  }

  It 'une creation qui echoue (base inexistante) ne laisse ni port reserve ni entree au registre' {
    $r = Invoke-Wt $sb @('feature/3-base', '-Base', 'nexistepas', '-NoUp', '-Slot', '603') 'S-c'
    $r.Code | Should Not Be 0
    (Get-SbPaths $sb 'feature/3-base').Port | Should Not Exist
    @(Get-SbOwners $sb | Where-Object { $_.branch -eq 'feature/3-base' }).Count | Should Be 0
  }

  It 'un registre .owners.json illisible ne bloque pas la creation d''un worktree' {
    $p = Get-SbPaths $sb 'feature/4-registre'
    New-Item -ItemType Directory -Force (Split-Path $p.Owners) | Out-Null
    Set-Content $p.Owners '[{"branch": "feature/x", tronque'
    $r = Invoke-Wt $sb @('feature/4-registre', '-NoUp', '-Slot', '604') 'S-c'
    $r.Code | Should Be 0
    $p.Dir | Should Exist
  }

  It 'registre illisible : l''ancien contenu est mis de cote, et la session inscrite dans un registre neuf' {
    $p = Get-SbPaths $sb 'feature/4-registre'
    $kept = @(Get-ChildItem "$($p.Owners).illisible-*" -Force)
    $kept.Count | Should Be 1
    Get-Content $kept[0].FullName -Raw | Should Match 'feature/x'
    $entry = Get-SbOwners $sb | Where-Object { $_.branch -eq 'feature/4-registre' }
    @($entry.sessions) -contains 'S-c' | Should Be $true
  }

  It '-Slot deja reserve par un autre worktree : refuse, sans rien creer' {
    (Invoke-Wt $sb @('feature/4-slot', '-NoUp', '-Slot', '604')).Code | Should Not Be 0
    $s = Get-SbPaths $sb 'feature/4-slot'
    $s.Port | Should Not Exist
    $s.Dir | Should Not Exist
  }

  It 'port attribue deux fois par une ancienne version : la relance en choisit un autre' {
    $a = Get-SbPaths $sb 'feature/a-b'
    $d = Get-SbPaths $sb 'feature/4-registre'
    Invoke-Wt $sb @('feature/a-b', '-Stop') | Out-Null
    Set-Content $a.Port (Get-Content $d.Port)
    (Invoke-Wt $sb @('feature/a-b', '-NoUp')).Code | Should Be 0
    Get-Content $a.Port | Should Not Be (Get-Content $d.Port)
  }

  It 'registre sain mais verrouille par un autre programme : jamais remis a zero' {
    $p = Get-SbPaths $sb 'feature/4-registre'
    $before = Get-Content $p.Owners -Raw
    $lock = [IO.File]::Open($p.Owners, 'Open', 'Read', 'None')
    try {
      $r = Invoke-Wt $sb @('feature/4-verrou', '-NoUp', '-Slot', '607') 'S-c'
      $t = Invoke-Wt $sb @('feature/4-verrou', '-RegisterThread', 'T-c')
    } finally { $lock.Dispose() }
    $r.Code | Should Be 0
    # -RegisterThread (/delegate) : ne dit pas « inscrit » quand rien n'a ete ecrit.
    $t.Code | Should Not Be 0
    $t.Output | Should Not Match 'inscrit pour le nettoyage'
    $r.Output | Should Match 'inaccessible'
    Get-Content $p.Owners -Raw | Should Be $before
    @(Get-ChildItem "$($p.Owners).illisible-*" -Force).Count | Should Be 1
  }

  Remove-Sandbox $sb
}

# Issue #111 : l'inscription plantait (« propriete sessions introuvable ») selon la forme du registre ou le shell.
Describe 'csgo-worktree.ps1 : inscription quelle que soit la forme du registre' {
  $sb = New-Sandbox
  Set-FakeT3 $sb -Sessions @{ 'S-r' = 'T-r' } -Threads @{ 'T-r' = 'active' }
  $owners = (Get-SbPaths $sb 'x').Owners
  New-Item -ItemType Directory -Force (Split-Path $owners) | Out-Null
  $hasPs5 = [bool](Get-Command powershell -ErrorAction SilentlyContinue)

  It 'registre vide : la session est inscrite, sans entree nulle' {
    Set-Content $owners ''
    (Invoke-Wt $sb @('feature/5-vide', '-NoUp', '-Slot', '620') 'S-r').Code | Should Be 0
    $all = @(Get-SbOwners $sb)
    $all.Count | Should Be 1
    @($all[0].sessions) -contains 'S-r' | Should Be $true
  }

  It 'entree sans propriete sessions (ancien format) : la session est ajoutee, les threads gardes' {
    Set-Content $owners '[{"branch":"feature/6-ancien","threads":["T-old"]}]'
    (Invoke-Wt $sb @('feature/6-ancien', '-NoUp', '-Slot', '621') 'S-r').Code | Should Be 0
    $entry = Get-SbOwners $sb | Where-Object { $_.branch -eq 'feature/6-ancien' }
    @($entry.sessions) -contains 'S-r' | Should Be $true
    @($entry.threads) -contains 'T-old' | Should Be $true
    @($entry.threads) -contains 'T-r' | Should Be $true
  }

  It 'Windows PowerShell 5.1, branche deja inscrite : la relance reussit' {
    if (-not $hasPs5) { return }
    Set-Content $owners '[{"branch":"feature/7-ps5","sessions":["S-a"],"threads":[]},{"branch":"feature/autre","sessions":[],"threads":[]}]'
    $r = Invoke-Wt $sb @('feature/7-ps5', '-NoUp', '-Slot', '622') 'S-r' 'powershell'
    $r.Output | Should Not Match 'sessions'
    $r.Code | Should Be 0
    $entry = Get-SbOwners $sb | Where-Object { $_.branch -eq 'feature/7-ps5' }
    @($entry.sessions) -contains 'S-a' | Should Be $true
    @($entry.sessions) -contains 'S-r' | Should Be $true
  }

  It 'Windows PowerShell 5.1, nouvelle branche : les entrees existantes restent intactes' {
    if (-not $hasPs5) { return }
    Set-Content $owners '[{"branch":"feature/autre","sessions":["S-a"],"threads":[]}]'
    (Invoke-Wt $sb @('feature/8-ps5', '-NoUp', '-Slot', '623') 'S-r' 'powershell').Code | Should Be 0
    $branches = @(Get-SbOwners $sb | ForEach-Object { $_.branch })
    ($branches -join ',') | Should Be 'feature/autre,feature/8-ps5'
  }

  Remove-Sandbox $sb
}

Describe 'csgo-worktree.ps1 : creations simultanees (plusieurs agents)' {
  $sb = New-Sandbox
  $branches = 1..4 | ForEach-Object { "feature/5$_-parallele" }
  $sessions = @{}; $threads = @{}
  foreach ($i in 1..4) { $sessions["S-p$i"] = "T-p$i"; $threads["T-p$i"] = 'active' }
  Set-FakeT3 $sb -Sessions $sessions -Threads $threads
  $results = Invoke-WtParallel $sb @(1..4 | ForEach-Object { @{ Args = @($branches[$_ - 1], '-NoUp'); Session = "S-p$_" } })

  It 'les quatre creations reussissent' {
    @($results | Where-Object { $_.Code -ne 0 }).Count | Should Be 0
  }

  It 'chaque worktree recoit un port different' {
    $ports = @($branches | ForEach-Object { $f = (Get-SbPaths $sb $_).Port; if (Test-Path $f) { Get-Content $f } })
    @($ports | Select-Object -Unique).Count | Should Be 4
  }

  It 'le registre garde les quatre branches' {
    $known = @(Get-SbOwners $sb | ForEach-Object { $_.branch })
    @($branches | Where-Object { $_ -notin $known }).Count | Should Be 0
  }

  It 'deux agents sur la meme branche : un seul Rojo, pid enregistre valable' {
    $same = @{ Args = @('feature/60-meme', '-Slot', '643'); Session = 'S-p1' }
    $r = @(Invoke-WtParallel $sb @($same, $same))
    @($r | Where-Object { $_.Code -ne 0 }).Count | Should Be 0
    $rojos = @(Get-CimInstance Win32_Process -Filter "Name = 'pwsh.exe'" | Where-Object { $_.CommandLine -like "*$($sb.Root)*feature-60-meme.log*" })
    $rojos.Count | Should Be 1
    Get-Content (Get-SbPaths $sb 'feature/60-meme').Pid | Should Be "$($rojos[0].ProcessId)"
  }

  Remove-Sandbox $sb
}

Describe 'csgo-worktree.ps1 : pid recycle par Windows (apres un redemarrage)' {
  $sb = New-Sandbox
  $p = Get-SbPaths $sb 'feature/6-pid'
  (Invoke-Wt $sb @('feature/6-pid', '-NoUp', '-Slot', '605')).Code | Out-Null

  It '-Stop ne tue pas un processus sans rapport qui a recupere le pid de l''ancien Rojo' {
    $dummy = Start-Dummy $sb
    Set-Content $p.Pid $dummy
    Invoke-Wt $sb @('feature/6-pid', '-Stop') | Out-Null
    Test-Alive $dummy | Should Be $true
  }

  It 'le demarrage relance Rojo meme si le pid enregistre appartient a un autre processus' {
    $dummy = Start-Dummy $sb
    Set-Content $p.Pid $dummy
    $r = Invoke-Wt $sb @('feature/6-pid')
    $r.Output | Should Match 'OK \(200\)'
  }

  Remove-Sandbox $sb
}

# Issue #835 : « Rojo ne repond pas » alors qu'il repondait. Lance par `powershell -File`, le script prenait toute reponse HTTP
# pour une absence de reponse (option d'Invoke-WebRequest absente de Windows PowerShell 5.1).
Describe 'csgo-worktree.ps1 : Windows PowerShell 5.1 (#835)' {
  $sb = New-Sandbox
  $hasPs5 = [bool](Get-Command powershell -ErrorAction SilentlyContinue)

  It 'demarre Rojo et voit sa reponse 200' {
    if (-not $hasPs5) { return }
    $r = Invoke-Wt $sb @('feature/10-ps5', '-Slot', '640') '' 'powershell'
    $r.Output | Should Match 'OK \(200\)'
    $r.Code | Should Be 0
    (Invoke-Wt $sb @('feature/10-ps5', '-Stop') '' 'powershell').Code | Should Be 0
  }

  It 'cree une branche depuis une base connue seulement d''origin' {
    if (-not $hasPs5) { return }
    Invoke-Git $sb.Repo push --quiet origin main:refs/heads/feature/base-distante | Out-Null
    $r = Invoke-Wt $sb @('feature/12-base', '-Base', 'feature/base-distante', '-NoUp', '-Slot', '642') '' 'powershell'
    $r.Code | Should Be 0
    (Get-SbPaths $sb 'feature/12-base').Dir | Should Exist
  }

  It 'helper T3 en panne : la session est inscrite sans thread, sans erreur' {
    if (-not $hasPs5) { return }
    Set-FakeT3 $sb -Fail
    # Une ligne sur la sortie d'erreur de Python suffisait a arreter le script.
    Set-Content (Join-Path $sb.Repo 'scripts\t3_threads.py') 'import sys; sys.exit("panne")'
    (Invoke-Wt $sb @('feature/12-base', '-NoUp') 'S-panne' 'powershell').Code | Should Be 0
    @((Get-SbOwners $sb | Where-Object { $_.branch -eq 'feature/12-base' }).sessions) -contains 'S-panne' | Should Be $true
  }

  Remove-Sandbox $sb
}

Describe 'csgo-worktree.ps1 : verrou Studio' {
  $sb = New-Sandbox
  Set-FakeT3 $sb -Sessions @{ 'S-a' = 'T-a'; 'S-b' = 'T-b' } -Threads @{ 'T-a' = 'active'; 'T-b' = 'active' }
  $a = Get-SbPaths $sb 'feature/7-studio-a'
  $b = Get-SbPaths $sb 'feature/7-studio-b'
  Invoke-Wt $sb @('feature/7-studio-a', '-NoUp', '-Slot', '606') 'S-a' | Out-Null
  Invoke-Wt $sb @('feature/7-studio-b', '-NoUp', '-Slot', '607') 'S-b' | Out-Null
  # Rojo simule par un processus vivant qui a sa ligne de commande.
  $rojoA = Start-FakeRojo $sb 'feature/7-studio-a'
  Start-FakeRojo $sb 'feature/7-studio-b' | Out-Null

  It 'reserve Studio pour la premiere branche' {
    (Invoke-Wt $sb @('feature/7-studio-a', '-AcquireStudio')).Code | Should Be 0
    (Get-Content $a.Lock -Raw | ConvertFrom-Json).branch | Should Be 'feature/7-studio-a'
  }

  It 'publie la cible et inscrit la place CSGO au registre du plugin (port principal, fichiers cible et etat)' {
    (Get-Content $a.Target -Raw | ConvertFrom-Json).port | Should Be '35478'
    $project = Get-Content $a.Project -Raw | ConvertFrom-Json
    @($project.placeIds) -contains '91817475928288' | Should Be $true
    $project.mainPort | Should Be 34872
    $project.target | Should Be $a.Target
    $project.status | Should Be (Join-Path $a.Run 'studio.status')
  }

  It 'refuse la seconde branche (code 2) tant que la premiere est active' {
    (Invoke-Wt $sb @('feature/7-studio-b', '-AcquireStudio')).Code | Should Be 2
  }

  It 'reprend le verrou quand le Rojo du detenteur est mort' {
    Stop-Process -Id $rojoA -Force; Start-Sleep -Milliseconds 300
    $r = Invoke-Wt $sb @('feature/7-studio-b', '-AcquireStudio')
    $r.Code | Should Be 0
    $r.Output | Should Match 'repris'
  }

  It 'reprend le verrou quand les threads du detenteur sont termines' {
    Set-FakeT3 $sb -Sessions @{ 'S-a' = 'T-a'; 'S-b' = 'T-b' } -Threads @{ 'T-a' = 'active'; 'T-b' = 'settled' }
    Start-FakeRojo $sb 'feature/7-studio-a' | Out-Null
    (Invoke-Wt $sb @('feature/7-studio-a', '-AcquireStudio')).Code | Should Be 0
  }

  It 'reprend le verrou quand le pid du Rojo detenteur a ete recycle par un autre processus' {
    Set-FakeT3 $sb -Sessions @{ 'S-a' = 'T-a'; 'S-b' = 'T-b' } -Threads @{ 'T-a' = 'active'; 'T-b' = 'active' }
    Set-Content $a.Pid (Start-Dummy $sb)
    $r = Invoke-Wt $sb @('feature/7-studio-b', '-AcquireStudio')
    $r.Code | Should Be 0
    $r.Output | Should Match 'Rojo arrete'
  }

  It 'un verrou illisible est considere comme libre' {
    Set-Content $a.Lock '{tronque'
    (Invoke-Wt $sb @('feature/7-studio-b', '-AcquireStudio')).Code | Should Be 0
  }

  It '-ReleaseStudio d''une autre branche ne libere pas le verrou' {
    Invoke-Wt $sb @('feature/7-studio-a', '-ReleaseStudio') | Out-Null
    (Get-Content $a.Lock -Raw | ConvertFrom-Json).branch | Should Be 'feature/7-studio-b'
  }

  It 'la liberation renvoie la cible sur le checkout principal, ou la vide s''il ne repond pas' {
    $rev = (Get-Content $a.Target -Raw | ConvertFrom-Json).rev
    (Invoke-Wt $sb @('feature/7-studio-b', '-ReleaseStudio')).Code | Should Be 0
    $t = Get-Content $a.Target -Raw | ConvertFrom-Json
    $t.rev | Should Not Be $rev
    # Pas de `rojo serve` sur 34872 dans le bac a sable ; sur le poste, il peut tourner (checkout principal).
    $mainUp = try { (Invoke-WebRequest 'http://localhost:34872/api/rojo' -TimeoutSec 3).StatusCode -eq 200 } catch { $false }
    $t.port | Should Be $(if ($mainUp) { '34872' } else { '' })
  }

  Remove-Sandbox $sb
}

# Issue #589 : un seul serveur de commande pour toutes les fenetres Studio du poste, une cible par place.
Describe 'control-server.luau : une cible par place' {
  $sb = New-Sandbox
  $repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
  $reg = Join-Path $sb.Root 'autoconnect'
  New-Item -ItemType Directory -Force (Join-Path $reg 'projects') | Out-Null
  $csgo = @{ target = Join-Path $reg 'csgo.target'; status = Join-Path $reg 'csgo.status' }
  $fad = @{ target = Join-Path $reg 'fad.target'; status = Join-Path $reg 'fad.status' }
  Set-Content $csgo.target '{"port":"34880","rev":"1"}'
  Set-Content $fad.target '{"port":"34901","rev":"7"}'
  @{ name = 'csgo'; placeIds = @('91817475928288'); mainPort = 34872; target = $csgo.target; status = $csgo.status } |
    ConvertTo-Json -Compress | Set-Content (Join-Path $reg 'projects\csgo.json')
  # Place en nombre JSON (et non en texte) : acceptee aussi.
  Set-Content (Join-Path $reg 'projects\fad.json') ('{"name":"fad","placeIds":[88580736516669],"mainPort":34900,"target":' +
    (ConvertTo-Json $fad.target) + ',"status":' + (ConvertTo-Json $fad.status) + '}')
  Set-Content (Join-Path $reg 'projects\casse.json') '{ tronque'
  # Inscription et cible ecrites avec un BOM (Set-Content -Encoding UTF8 de Windows PowerShell 5.1).
  $bomTarget = Join-Path $reg 'bom.target'
  $utf8Bom = [Text.UTF8Encoding]::new($true)
  [IO.File]::WriteAllText($bomTarget, '{"port":"34950","rev":"3"}', $utf8Bom)
  [IO.File]::WriteAllText((Join-Path $reg 'projects\bom.json'),
    ('{"name":"bom","placeIds":["555"],"mainPort":34949,"target":' + (ConvertTo-Json $bomTarget) + '}'), $utf8Bom)
  $port = 35870
  $out = Join-Path $sb.Root 'control.log'
  # lune lance depuis le depot : le shim Rokit y trouve sa version (rokit.toml).
  $server = Start-Process -FilePath (Get-Command lune).Source -WorkingDirectory $repoRoot -PassThru -WindowStyle Hidden `
    -RedirectStandardOutput $out -RedirectStandardError "$out.err" `
    -ArgumentList 'run', (Join-Path $repoRoot 'tools\rojo-plugin\control-server.luau'), $reg, "$port"
  $sb.Dummies.Add($server.Id)
  # Cette methode permet d'interroger le serveur de test lorsqu'un test verifie une route ; renvoie le code HTTP et le corps.
  function Get-Control([string]$Path, [string]$Method = 'GET', [string]$Body, [string]$ContentType = 'application/json') {
    $r = Invoke-WebRequest "http://localhost:$port$Path" -Method $Method -Body $Body -ContentType $ContentType -SkipHttpErrorCheck -TimeoutSec 3
    [pscustomobject]@{ Code = [int]$r.StatusCode; Body = [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) }
  }
  for ($i = 0; $i -lt 20; $i++) {
    try { if ((Get-Control '/health').Body -eq 'rojo-control 3') { break } } catch { }
    Start-Sleep -Milliseconds 500
  }

  It 'annonce la version 3 du protocole' { (Get-Control '/health').Body | Should Be 'rojo-control 3' }

  It 'csgo-worktree.ps1 lit cette version sous Windows PowerShell 5.1 comme sous pwsh (#835)' {
    # Fonction extraite du script : lancer -AcquireStudio en entier interrogerait le vrai serveur du poste (port 34870).
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'scripts\csgo-worktree.ps1'), [ref]$null, [ref]$null)
    $fn = $ast.Find({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Name -eq 'Get-RojoControlVersion' }, $true)
    $file = Join-Path $sb.Root 'version.ps1'
    Set-Content $file "`$controlPort = $port`n$($fn.Extent.Text)`nGet-RojoControlVersion"
    foreach ($shell in 'pwsh', 'powershell') {
      if (-not (Get-Command $shell -ErrorAction SilentlyContinue)) { continue }
      & $shell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $file | Should Be '3'
    }
  }

  It 'sert a chaque place la cible de son projet' {
    ((Get-Control '/v3/target?placeId=91817475928288').Body | ConvertFrom-Json).port | Should Be '34880'
    ((Get-Control '/v3/target?placeId=88580736516669').Body | ConvertFrom-Json).port | Should Be '34901'
  }

  It 'inscription et cible avec BOM : lues, et la cible servie sans BOM' {
    $r = Get-Control '/v3/target?placeId=555'
    $r.Code | Should Be 200
    $r.Body.StartsWith('{') | Should Be $true
  }

  It 'place inconnue : 404, le plugin de cette fenetre ne fait rien' {
    (Get-Control '/v3/target?placeId=123').Code | Should Be 404
  }

  It 'ancien plugin (chemins sans /v3/) : 400, aucune cible servie' {
    (Get-Control '/target').Code | Should Be 400
    (Get-Control '/target?placeId=91817475928288').Code | Should Be 400
  }

  It 'sans placeId : 400' {
    (Get-Control '/v3/target').Code | Should Be 400
  }

  It 'projet inscrit sans fichier cible : 404' {
    Remove-Item $fad.target
    (Get-Control '/v3/target?placeId=88580736516669').Code | Should Be 404
  }

  It 'ecrit l''etat du plugin dans le fichier du projet de sa place, et pas dans celui d''un autre' {
    (Get-Control '/v3/status?placeId=91817475928288' 'POST' '{"rev":"1","port":"34880","state":"connected"}').Code | Should Be 204
    (Get-Content $csgo.status -Raw | ConvertFrom-Json).state | Should Be 'connected'
    $fad.status | Should Not Exist
  }

  It 'refuse un etat qui n''est pas du JSON (requete d''une page web) et garde l''etat precedent' {
    (Get-Control '/v3/status?placeId=91817475928288' 'POST' '{"state":"x"}' 'text/plain').Code | Should Be 400
    (Get-Control '/v3/status?placeId=91817475928288' 'POST' 'pas du json').Code | Should Be 400
    (Get-Content $csgo.status -Raw | ConvertFrom-Json).state | Should Be 'connected'
  }

  It 'liste les projets inscrits, sans l''inscription illisible' {
    $names = @((Get-Control '/projects').Body | ConvertFrom-Json | ForEach-Object { $_.name }) | Sort-Object
    ($names -join ',') | Should Be 'bom,csgo,fad'
  }

  # Arbre complet : le shim Rokit lance le vrai lune en processus enfant.
  taskkill /PID $server.Id /T /F *> $null
  Remove-Sandbox $sb
}

Describe 'csgo-worktree-cleanup.ps1 : decisions' {
  $sb = New-Sandbox
  $threads = @{ 'T-act' = 'active'; 'T-fin' = 'settled'; 'T-mrg' = 'settled'; 'T-unp' = 'archived'; 'T-clo' = 'settled'; 'T-off' = 'active' }
  $sessions = @{}; foreach ($t in $threads.Keys) { $sessions["S$($t.Substring(1))"] = $t }
  Set-FakeT3 $sb -Sessions $sessions -Threads $threads
  $slot = 610
  $pidOf = @{}
  foreach ($k in 'act', 'fin', 'mrg', 'unp', 'clo', 'off') {
    Invoke-Wt $sb @("feature/8-$k", '-NoUp', '-Slot', "$slot") "S-$k" | Out-Null
    $slot++
    $pidOf[$k] = Start-FakeRojo $sb "feature/8-$k"
  }
  $shaMrg = Add-SbCommit $sb 'feature/8-mrg' -Push
  $shaUnp = Add-SbCommit $sb 'feature/8-unp' -Push
  Add-SbCommit $sb 'feature/8-unp' 'oubli.txt' | Out-Null
  $shaClo = Add-SbCommit $sb 'feature/8-clo' -Push
  Set-FakeGh $sb -Prs @{
    'feature/8-mrg' = @(@{ number = 1; state = 'MERGED'; headRefOid = $shaMrg })
    'feature/8-unp' = @(@{ number = 2; state = 'MERGED'; headRefOid = $shaUnp })
    'feature/8-clo' = @(@{ number = 3; state = 'CLOSED'; headRefOid = $shaClo })
  }
  # Panne du helper T3 : 'off' a un thread actif, mais le helper ne repond plus au moment du nettoyage.
  $cleanup = $null

  It 'le nettoyage se termine sans erreur' {
    $script:cleanup = Invoke-Cleanup $sb
    $script:cleanup.Code | Should Be 0
  }

  It 'thread actif : Rojo garde' { Test-Alive $pidOf['act'] | Should Be $true }
  It 'thread termine, pas de PR : Rojo arrete, worktree garde' {
    Test-Alive $pidOf['fin'] | Should Be $false
    (Get-SbPaths $sb 'feature/8-fin').Dir | Should Exist
  }
  It 'PR mergee, tout pousse : worktree et branche locale supprimes' {
    (Get-SbPaths $sb 'feature/8-mrg').Dir | Should Not Exist
    (git -C $sb.Repo branch --list 'feature/8-mrg') | Should BeNullOrEmpty
  }
  It 'PR mergee mais commit non pousse : worktree garde' {
    (Get-SbPaths $sb 'feature/8-unp').Dir | Should Exist
  }
  It 'PR fermee sans merge : worktree supprime, branche locale gardee' {
    (Get-SbPaths $sb 'feature/8-clo').Dir | Should Not Exist
    (git -C $sb.Repo branch --list 'feature/8-clo') | Should Not BeNullOrEmpty
  }

  It 'helper T3 en panne : aucun Rojo d''un thread actif n''est arrete' {
    Set-FakeT3 $sb -Fail
    Invoke-Cleanup $sb | Out-Null
    Test-Alive $pidOf['off'] | Should Be $true
    Test-Alive $pidOf['act'] | Should Be $true
  }

  It 'raccourci Python du Store (WindowsApps) ignore : le helper prend le vrai Python (#697, #705)' {
    $stubDir = Join-Path $sb.Root 'Microsoft\WindowsApps'
    New-Item -ItemType Directory -Force $stubDir | Out-Null
    Set-Content (Join-Path $stubDir 'python.cmd') '@exit /b 9009'
    $saved = $env:PATH
    try {
      $env:PATH = "$stubDir;$saved"
      . (Join-Path $sb.Repo 'scripts\t3-threads.ps1')
      $found = Get-RealPython
    } finally { $env:PATH = $saved }
    $found | Should Not Match 'WindowsApps'
  }

  It 'gh en panne : rien n''est supprime' {
    Set-FakeT3 $sb -Sessions $sessions -Threads $threads
    Set-FakeGh $sb -Fail
    Invoke-Cleanup $sb | Out-Null
    (Get-SbPaths $sb 'feature/8-unp').Dir | Should Exist
  }

  It 'registre verrouille par un autre programme : signale comme tel, rien n''est touche' {
    $p = Get-SbPaths $sb 'feature/8-act'
    $lock = [IO.File]::Open($p.Owners, 'Open', 'Read', 'None')
    try { (Invoke-Cleanup $sb).Code | Should Be 0 } finally { $lock.Dispose() }
    Get-Content $p.Log -Raw | Should Match 'REGISTRE VERROUILLE'
    Test-Alive $pidOf['act'] | Should Be $true
  }

  It 'registre illisible : le nettoyage le signale dans son journal' {
    $p = Get-SbPaths $sb 'feature/8-act'
    Set-Content $p.Owners '[{"branch": tronque'
    Invoke-Cleanup $sb | Out-Null
    (Test-Path $p.Log) -and ((Get-Content $p.Log -Raw) -match 'owners') | Should Be $true
  }

  Remove-Sandbox $sb
}

# Issue #718 : le nettoyage arretait Rojo, et son -Stop liberait le verrou Studio, pendant qu'une session travaillait sur
# la branche. Cas du 20/12 : verrou pris par un relecteur non inscrit au registre (-AcquireStudio n'inscrit pas), seul le
# delegue au repos (settled) y figurait.
Describe 'csgo-worktree-cleanup.ps1 : verrou Studio tenu pendant le nettoyage (#718)' {
  $sb = New-Sandbox
  $sessions = @{ 'S-del' = 'T-del'; 'S-rev' = 'T-rev'; 'S-old' = 'T-old'; 'S-oth' = 'T-oth'; 'S-fin' = 'T-fin' }
  Set-FakeT3 $sb -Sessions $sessions -Threads @{
    'T-del' = 'settled'; 'T-rev' = 'active'; 'T-old' = 'settled'; 'T-oth' = 'active'; 'T-fin' = 'settled'
  }
  $relu = Get-SbPaths $sb 'feature/9-relu'
  $rel = Get-SbPaths $sb 'feature/9-relance'
  Invoke-Wt $sb @('feature/9-relu', '-NoUp', '-Slot', '630') 'S-del' | Out-Null
  Invoke-Wt $sb @('feature/9-relance', '-NoUp', '-Slot', '631') 'S-old' | Out-Null
  Invoke-Wt $sb @('feature/9-autre', '-NoUp', '-Slot', '632') 'S-oth' | Out-Null
  $rojoRelu = Start-FakeRojo $sb 'feature/9-relu'
  Start-FakeRojo $sb 'feature/9-autre' | Out-Null

  # 'active' cote faux T3 = tout thread non settled, au travail ou au repos (idle, completed), comme dans t3_threads.py.
  It 'verrou pris par une session non inscrite dont le thread travaille : Rojo et verrou survivent au nettoyage' {
    (Invoke-Wt $sb @('feature/9-relu', '-AcquireStudio') 'S-rev').Code | Should Be 0
    Invoke-Cleanup $sb | Out-Null
    Test-Alive $rojoRelu | Should Be $true
    (Get-Content $relu.Lock -Raw | ConvertFrom-Json).branch | Should Be 'feature/9-relu'
  }

  It 'ce verrou n''est pas repris par une autre branche, meme si les threads inscrits sont termines' {
    (Invoke-Wt $sb @('feature/9-autre', '-AcquireStudio') 'S-oth').Code | Should Be 2
  }

  It 'Rojo du detenteur mort : une autre branche reprend le verrou, meme si son thread travaille' {
    Stop-Process -Id $rojoRelu -Force; Start-Sleep -Milliseconds 300
    $r = Invoke-Wt $sb @('feature/9-autre', '-AcquireStudio') 'S-oth'
    $r.Code | Should Be 0
    $r.Output | Should Match 'Rojo arrete'
  }

  It 'la session qui tient le verrou le deplace sur une autre de ses branches' {
    $script:rojoRel = Start-FakeRojo $sb 'feature/9-relance'
    $r = Invoke-Wt $sb @('feature/9-relance', '-AcquireStudio') 'S-oth'
    $r.Code | Should Be 0
    (Get-Content $rel.Lock -Raw | ConvertFrom-Json).branch | Should Be 'feature/9-relance'
    (Invoke-Wt $sb @('feature/9-relance', '-ReleaseStudio')).Code | Should Be 0
  }

  It 'thread inscrit, au repos plusieurs jours, relance pendant une reservation : Rojo et verrou gardes' {
    # Relance : la session reecrit son transcript et reprend le verrou de sa branche, mais T3 montre encore son thread
    # settled entre deux runs.
    Set-SbTranscript $sb 'S-old' 0
    (Invoke-Wt $sb @('feature/9-relance', '-AcquireStudio') 'S-old').Code | Should Be 0
    Invoke-Cleanup $sb | Out-Null
    Test-Alive $script:rojoRel | Should Be $true
    (Get-Content $rel.Lock -Raw | ConvertFrom-Json).branch | Should Be 'feature/9-relance'
    (Invoke-Wt $sb @('feature/9-autre', '-AcquireStudio') 'S-oth').Code | Should Be 2
  }

  It 'une seconde session reprend le verrou de la meme branche puis s''arrete : la premiere reste detentrice' {
    (Invoke-Wt $sb @('feature/9-relance', '-AcquireStudio') 'S-fin').Code | Should Be 0
    @((Get-Content $rel.Lock -Raw | ConvertFrom-Json).sessions) -contains 'S-old' | Should Be $true
    Invoke-Cleanup $sb | Out-Null
    Test-Alive $script:rojoRel | Should Be $true
    (Invoke-Wt $sb @('feature/9-autre', '-AcquireStudio') 'S-oth').Code | Should Be 2
  }

  It 'detenteur vraiment parti (thread settled, transcript ancien) : Rojo arrete et verrou libere' {
    Set-SbTranscript $sb 'S-old' 120
    Invoke-Cleanup $sb | Out-Null
    Test-Alive $script:rojoRel | Should Be $false
    Test-Path $rel.Lock | Should Be $false
  }

  It 'session inscrite pas encore rattachee a son thread, transcript recent : Rojo garde' {
    Invoke-Wt $sb @('feature/9-neuve', '-NoUp', '-Slot', '633') 'S-neuve' | Out-Null
    Invoke-Wt $sb @('feature/9-neuve', '-RegisterThread', 'T-del') | Out-Null
    $rojoNeuve = Start-FakeRojo $sb 'feature/9-neuve'
    Set-SbTranscript $sb 'S-neuve' 0
    Invoke-Cleanup $sb | Out-Null
    Test-Alive $rojoNeuve | Should Be $true
  }

  It 'worktree d''une session hors T3, verrou laisse par un thread termine, PR mergee : rien n''est supprime' {
    $term = Get-SbPaths $sb 'feature/9-terminal'
    Invoke-Wt $sb @('feature/9-terminal', '-NoUp', '-Slot', '634') 'S-term' | Out-Null
    Set-SbTranscript $sb 'S-term' 120
    $rojoTerm = Start-FakeRojo $sb 'feature/9-terminal'
    (Invoke-Wt $sb @('feature/9-terminal', '-AcquireStudio') 'S-fin').Code | Should Be 0
    $sha = Add-SbCommit $sb 'feature/9-terminal' -Push
    Set-FakeGh $sb -Prs @{ 'feature/9-terminal' = @(@{ number = 9; state = 'MERGED'; headRefOid = $sha }) }
    Invoke-Cleanup $sb | Out-Null
    $term.Dir | Should Exist
    Test-Alive $rojoTerm | Should Be $true
    (Invoke-Wt $sb @('feature/9-terminal', '-ReleaseStudio')).Code | Should Be 0
  }

  It 'PR mergee, threads inscrits termines : le detenteur du verrou au travail ne retient pas le worktree' {
    $liv = Get-SbPaths $sb 'feature/9-livree'
    Invoke-Wt $sb @('feature/9-livree', '-NoUp', '-Slot', '635') 'S-del' | Out-Null
    Start-FakeRojo $sb 'feature/9-livree' | Out-Null
    (Invoke-Wt $sb @('feature/9-livree', '-AcquireStudio') 'S-rev').Code | Should Be 0
    $sha = Add-SbCommit $sb 'feature/9-livree' -Push
    Set-FakeGh $sb -Prs @{ 'feature/9-livree' = @(@{ number = 10; state = 'MERGED'; headRefOid = $sha }) }
    Invoke-Cleanup $sb | Out-Null
    $liv.Dir | Should Not Exist
    Test-Path $liv.Lock | Should Be $false
  }

  It 'statut T3 illisible pendant une reservation : verrou refuse (code 2) et nettoyage mene a terme sans rien arreter' {
    (Invoke-Wt $sb @('feature/9-autre', '-AcquireStudio') 'S-oth').Code | Should Be 0
    Set-FakeT3 $sb -Fail
    try {
      (Invoke-Wt $sb @('feature/9-terminal', '-AcquireStudio') 'S-term').Code | Should Be 2
      $c = Invoke-Cleanup $sb
      $c.Code | Should Be 0
      $c.Output | Should Match 'STATUT T3 ILLISIBLE'
    } finally { Set-FakeT3 $sb -Sessions $sessions -Threads @{ 'T-oth' = 'active' } }
  }

  Remove-Sandbox $sb
}

# Issue #811 : la tache planifiee a tourne une semaine avec d'anciens scripts, main n'etant plus avancee sans que rien ne le
# dise (CLAUDE.md modifie dans le checkout principal).
Describe 'csgo-worktree-cleanup.ps1 : avance de main (#811)' {
  $sb = New-Sandbox
  $p = Get-SbPaths $sb 'feature/11-merge'
  Invoke-Wt $sb @('feature/11-merge', '-NoUp', '-Slot', '641') 'S-m' | Out-Null
  # Cette methode permet de simuler un merge sur origin/main lorsque le checkout principal doit avoir du retard ; renvoie le sha.
  function Add-SbMerge([string]$File) {
    $sha = Add-SbCommit $sb 'feature/11-merge' $File
    Invoke-Git $p.Dir push --quiet origin HEAD:main | Out-Null
    $sha
  }
  # Cette methode permet de lire le commit de main dans le checkout principal du bac a sable.
  function Get-SbMain { "$(Invoke-Git $sb.Repo rev-parse main)".Trim() }

  It 'checkout propre : main avancee sur origin/main, rien au journal' {
    $sha = Add-SbMerge 'a.txt'
    (Invoke-Cleanup $sb).Code | Should Be 0
    Get-SbMain | Should Be $sha
    $p.Log | Should Not Exist
  }

  It 'fichier suivi modifie : main reste en place, le journal dit pourquoi une seule fois' {
    $before = Get-SbMain
    Add-SbMerge 'b.txt' | Out-Null
    Add-Content (Join-Path $sb.Repo 'default.project.json') ' '
    Invoke-Cleanup $sb | Out-Null
    Invoke-Cleanup $sb | Out-Null
    Get-SbMain | Should Be $before
    @(Get-Content $p.Log | Where-Object { $_ -match 'MAJ main SAUTEE.*default\.project\.json' }).Count | Should Be 1
    @(Get-Content $p.Log).Count | Should Be 1
    Invoke-Git $sb.Repo checkout -- default.project.json | Out-Null
  }

  It 'fichier non suivi que le merge ecraserait : l''erreur de git est journalisee' {
    Set-Content (Join-Path $sb.Repo 'b.txt') 'local'
    Invoke-Cleanup $sb | Out-Null
    Get-Content $p.Log -Raw | Should Match 'MAJ main IMPOSSIBLE.*b\.txt'
    Remove-Item (Join-Path $sb.Repo 'b.txt')
  }

  It 'checkout principal sur une autre branche : journalise, puis main rattrapee au retour' {
    Invoke-Git $sb.Repo checkout --quiet -b essai | Out-Null
    Invoke-Cleanup $sb | Out-Null
    Get-Content $p.Log -Raw | Should Match "MAJ main SAUTEE.*sur 'essai'"
    Invoke-Git $sb.Repo checkout --quiet main | Out-Null
    Invoke-Cleanup $sb | Out-Null
    Get-SbMain | Should Be "$(Invoke-Git $sb.Repo rev-parse origin/main)".Trim()
  }

  Remove-Sandbox $sb
}

# Issue #811 : le vrai t3_threads.py (les autres tests utilisent un faux), sur une base T3 v2 fabriquee.
Describe 't3_threads.py : thread settled puis relance (#811)' {
  $userHome = Join-Path ([IO.Path]::GetTempPath()) "csgo-t3-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
  New-Item -ItemType Directory -Force (Join-Path $userHome '.t3\userdata') | Out-Null
  $scripts = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'scripts'
  . (Join-Path $scripts 't3-threads.ps1')
  $build = Join-Path $userHome 'base.py'
  Set-Content $build @'
import json, sqlite3, sys
c = sqlite3.connect(sys.argv[1])
c.execute("create table orchestration_v2_projection_threads (thread_id, payload_json)")
c.execute("create table orchestration_v2_projection_runs (thread_id, status, requested_at)")
c.execute("create table orchestration_v2_projection_subagents (thread_id, status)")
NOON = "2026-12-20T12:00:00.000Z"
# Cette methode permet d'ajouter un thread settled a midi, avec son dernier run, lorsqu'un test veut connaitre son etat.
def thread(tid, run_at, status="completed", unsettled=None):
    payload = {"settledOverride": "settled", "settledAt": NOON, "unsettledAt": unsettled}
    c.execute("insert into orchestration_v2_projection_threads values (?, ?)", (tid, json.dumps(payload)))
    if run_at:
        c.execute("insert into orchestration_v2_projection_runs values (?, ?, ?)", (tid, status, run_at))
thread("fini", "2026-12-20T11:00:00.000Z")
thread("sans-run", None)
thread("relance", "2026-12-20T12:30:00.000Z")
thread("en-cours", "2026-12-20T11:00:00.000Z", "running")
thread("rouvert", "2026-12-20T11:00:00.000Z", unsettled="2026-12-20T12:30:00.000Z")
c.commit()
'@
  & (Get-RealPython) -I $build (Join-Path $userHome '.t3\userdata\statev2.sqlite')
  # Path.home() suit USERPROFILE : le helper lit la base fabriquee, jamais celle du poste.
  $saved = $env:USERPROFILE
  try {
    $env:USERPROFILE = $userHome
    $states = Invoke-T3Threads status fini sans-run relance en-cours rouvert | ConvertFrom-Json
  } finally { $env:USERPROFILE = $saved }

  It 'relance entre deux runs (run demande apres settledAt, termine) : actif' { $states.relance | Should Be 'active' }
  It 'pas de run depuis : toujours settled' {
    $states.fini | Should Be 'settled'
    $states.'sans-run' | Should Be 'settled'
  }
  It 'run en cours ou rouvert a la main : actif' {
    $states.'en-cours' | Should Be 'active'
    $states.rouvert | Should Be 'active'
  }

  Remove-Item -Recurse -Force $userHome -ErrorAction SilentlyContinue
}
