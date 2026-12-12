-- généré par roblox4_assembler.py : assemblage du Model MIASMA (contrôle, rien n'est sauvegardé)
local BASE = CFrame.new(Vector3.new(-1993.6, 133.9, -32.0))
local imports = game:GetService('ServerStorage'):FindFirstChild('_MiasmaImports')
local f = workspace:FindFirstChild('_MiasmaControle') or Instance.new('Folder')
f.Name = '_MiasmaControle'; f.Parent = workspace
local old = f:FindFirstChild('MIASMA'); if old then old:Destroy() end
local model = Instance.new('Model'); model.Name = 'MIASMA'
local rapport = {}
local function poser(nom, centre, pivot, taille, cartes, props)
  local imp = imports:FindFirstChild(nom .. '_Import')
  if not imp then rapport[nom] = 'import absent'; return nil end
  local mp = imp:FindFirstChildWhichIsA('MeshPart', true)
  for _, c in mp:GetChildren() do c:Destroy() end
  mp.Name = nom; mp.Anchored = true; mp.CanCollide = false
  mp.CFrame = BASE * CFrame.new(centre)
  mp.PivotOffset = CFrame.new(pivot)
  if cartes then
    local sa = Instance.new('SurfaceAppearance')
    if cartes.Couleur then sa.ColorMapContent = Content.fromUri(cartes.Couleur) end
    if cartes.Normales then sa.NormalMapContent = Content.fromUri(cartes.Normales) end
    if cartes.Rugosite then sa.RoughnessMapContent = Content.fromUri(cartes.Rugosite) end
    if props.alpha then sa.AlphaMode = Enum.AlphaMode.Transparency end
    sa.Parent = mp
  end
  if props.double then local ok, e = pcall(function() mp.DoubleSided = true end); rapport[nom .. '_DoubleSided'] = ok and 'oui' or tostring(e) end
  if props.lisse then mp.Material = Enum.Material.SmoothPlastic end
  mp.Parent = model
  rapport[nom] = {studio = tostring(mp.Size), attendu = tostring(taille)}
  return mp
end
poser('LameFace', Vector3.new(-0.146, -2.6086, 0.0535), Vector3.new(0.0, 0.0, -0.0), Vector3.new(2.5322, 6.2944, 0.0931), {Couleur = 'rbxassetid://94072454520211', Normales = 'rbxassetid://97971029954133', Rugosite = 'rbxassetid://93321421558336'}, {})
poser('LameDos', Vector3.new(-0.146, -2.6094, -0.0535), Vector3.new(0.0, 0.0, -0.0), Vector3.new(2.5322, 6.2929, 0.093), {Couleur = 'rbxassetid://112317663370168', Normales = 'rbxassetid://83097195301828', Rugosite = 'rbxassetid://124687292090683'}, {})
poser('LameBords', Vector3.new(-0.093, -2.6087, 0.0), Vector3.new(0.0, 0.0, -0.0), Vector3.new(2.644, 6.2945, 0.2), {Couleur = 'rbxassetid://85897609610898', Normales = 'rbxassetid://139687951321170', Rugosite = 'rbxassetid://136061416411187'}, {})
poser('Chair', Vector3.new(0.0, -2.143, 0.1123), Vector3.new(0.0, 0.0, -0.0), Vector3.new(2.212, 4.492, 0.2204), {Couleur = 'rbxassetid://136962207750479', Normales = 'rbxassetid://86662700294271', Rugosite = 'rbxassetid://118638323924743'}, {})
poser('VeinesManche', Vector3.new(0.0173, 0.0058, -0.0012), Vector3.new(0.0, 0.0, -0.0), Vector3.new(0.7361, 0.6505, 0.4093), {Couleur = 'rbxassetid://71726924113464', Normales = 'rbxassetid://74991838154682', Rugosite = 'rbxassetid://75392858193154'}, {})
poser('Bande', Vector3.new(-0.0016, 0.7155, 0.0065), Vector3.new(0.0, 0.0, -0.0), Vector3.new(0.3606, 1.4657, 0.3703), {Couleur = 'rbxassetid://126432036649642', Normales = 'rbxassetid://81279168110664', Rugosite = 'rbxassetid://127791402290497'}, {double = true})
poser('Pommeau', Vector3.new(0.0037, 1.7054, -0.0219), Vector3.new(0.0, 0.0, -0.0), Vector3.new(0.499, 0.5541, 0.4883), {Couleur = 'rbxassetid://99228979817070', Normales = 'rbxassetid://89725351877433', Rugosite = 'rbxassetid://100695437382711'}, {})
poser('OeilGlobe', Vector3.new(-0.066, -1.365, 0.205), Vector3.new(0.0, 0.0, -0.0), Vector3.new(0.74, 0.74, 0.37), {Couleur = 'rbxassetid://115841026517574'}, {lisse = true})
poser('OeilIris', Vector3.new(-0.2227, -1.3526, 0.2584), Vector3.new(0.1567, -0.0124, -0.2384), Vector3.new(0.3987, 0.4769, 0.2658), {Couleur = 'rbxassetid://85654854146758'}, {lisse = true, alpha = true})
poser('OeilCornee', Vector3.new(-0.2252, -1.3524, 0.2669), Vector3.new(0.1592, -0.0126, -0.2469), Vector3.new(0.3931, 0.4703, 0.2717), nil, {lisse = true})
local bande = model:FindFirstChild('Bande')
if bande then local a = Instance.new('Attachment'); a.Name = 'PriseBasse'; a.Parent = bande; a.WorldPosition = (BASE * CFrame.new(Vector3.new(0.0, 0.6529, -0.0))).Position end
model:SetAttribute('PriseBasse', Vector3.new(0.0, 0.6529, -0.0))
if bande then local a = Instance.new('Attachment'); a.Name = 'PriseHaute'; a.Parent = bande; a.WorldPosition = (BASE * CFrame.new(Vector3.new(0.0, 1.1784, -0.0))).Position end
model:SetAttribute('PriseHaute', Vector3.new(0.0, 1.1784, -0.0))
if bande then local a = Instance.new('Attachment'); a.Name = 'Pointe'; a.Parent = bande; a.WorldPosition = (BASE * CFrame.new(Vector3.new(0.2106, -5.7588, -0.0))).Position end
model:SetAttribute('Pointe', Vector3.new(0.2106, -5.7588, -0.0))
if bande then local a = Instance.new('Attachment'); a.Name = 'OeilCentre'; a.Parent = bande; a.WorldPosition = (BASE * CFrame.new(Vector3.new(-0.066, -1.365, 0.1))).Position end
model:SetAttribute('OeilCentre', Vector3.new(-0.066, -1.365, 0.1))
if bande then local a = Instance.new('Attachment'); a.Name = 'PivotOeil'; a.Parent = bande; a.WorldPosition = (BASE * CFrame.new(Vector3.new(-0.066, -1.365, 0.02))).Position end
model:SetAttribute('PivotOeil', Vector3.new(-0.066, -1.365, 0.02))
model:SetAttribute('LongueurStuds', 7.738)
model:SetAttribute('DebattementPupilleDeg', 17.0)
if model:FindFirstChild('Bande') then model.PrimaryPart = model.Bande end
model.Parent = f
imports:Destroy()
return rapport
