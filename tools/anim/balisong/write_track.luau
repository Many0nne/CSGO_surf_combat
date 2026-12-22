--!nolint
-- Écrit une piste du balisong (#725) sur son rig à bras fins, à partir des poses calculées par balisong.py : CFrames de
-- l'espace caméra par pièce (avant-bras, bras, Handle) et pivots des manches. Aucun redessin ensuite : le .rbxm est final.
-- Usage (racine du worktree) :
--   lune run tools/anim/balisong/write_track.luau <viewmodel.rbxm> <gabarit.rbxm> <poses.json> <dossier de sortie>
-- Gabarit : piste du même rig qui a les Poses SafeHandle, Blade, BiteHandle et Latch (sa première image donne le bras
-- gauche, caché). poses.json : { <piste> = { name, keys = { { t, parts = { <pièce> = 12 nombres }, q = 3 angles } }, markers = { { t, name } }, loop } }.
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local CFrame = roblox.CFrame
local vmPath, templatePath, posesPath, outDir = table.unpack(process.args)
assert(outDir, "usage : write_track.luau <viewmodel.rbxm> <gabarit.rbxm> <poses.json> <dossier de sortie>")

local model = roblox.deserializeModel(fs.readFile(vmPath))[1]
local motors = {}
for _, d in model:GetDescendants() do
	if d:IsA("Motor6D") and d.Part0 and d.Part1 then
		motors[d.Part1.Name] = { p0 = d.Part0.Name, C0 = d.C0, C1 = d.C1 }
	end
end

local template = roblox.deserializeModel(fs.readFile(templatePath))[1]
local first = nil
for _, kf in template:GetChildren() do
	if kf:IsA("Keyframe") and (first == nil or kf.Time < first.Time) then
		first = kf
	end
end
assert(first and first:FindFirstChild("Latch", true), "gabarit sans Pose Latch")

local CHAIN = { "RightUpperArm", "RightLowerArm", "RightHand", "Handle" }
-- La caméra du jeu est sur la PrimaryPart : FakeCamera est posée par sa Transform de la première image du gabarit
local fake = motors.FakeCamera
local fakePose = first:FindFirstChild("FakeCamera", true)
local fakeCF = fake.C0 * fakePose.CFrame * fake.C1:Inverse()

for id, track in serde.decode("json", fs.readFile(posesPath)) do
	local ks = template:Clone()
	ks.Name = track.name
	ks.Loop = track.loop
	ks.Priority = if track.loop then roblox.Enum.AnimationPriority.Idle else roblox.Enum.AnimationPriority.Action
	for _, c in ks:GetChildren() do
		c.Parent = nil
	end
	local worst, marked = 0, 0
	for _, k in track.keys do
		local kf = first:Clone()
		kf.Time = k.t
		local cf = { FakeCamera = fakeCF }
		for _, name in CHAIN do
			-- Part1 = Part0 · C0 · T · C1⁻¹  =>  T = C0⁻¹ · Part0⁻¹ · Part1 · C1
			local m = motors[name]
			local want = CFrame.new(table.unpack(k.parts[name]))
			local t = m.C0:Inverse() * cf[m.p0]:Inverse() * want * m.C1
			kf:FindFirstChild(name, true).CFrame = t
			cf[name] = cf[m.p0] * m.C0 * t * m.C1:Inverse()
			worst = math.max(worst, (cf[name].Position - want.Position).Magnitude)
		end
		kf:FindFirstChild("SafeHandle", true).CFrame = CFrame.identity
		kf:FindFirstChild("Blade", true).CFrame = CFrame.Angles(k.q[1], 0, 0)
		kf:FindFirstChild("BiteHandle", true).CFrame = CFrame.Angles(k.q[2], 0, 0)
		kf:FindFirstChild("Latch", true).CFrame = CFrame.Angles(k.q[3], 0, 0)
		for _, mark in track.markers do
			if math.abs(mark.t - k.t) < 1e-6 then
				local m = roblox.Instance.new("KeyframeMarker")
				m.Name = mark.name
				m.Parent = kf
				marked += 1
			end
		end
		kf.Parent = ks
	end
	assert(marked == #track.markers, id .. " : marqueur sans clé")
	local out = outDir .. "/" .. id .. ".rbxm"
	fs.writeFile(out, roblox.serializeModel({ ks }))
	print(string.format("%s : %d clés, %.3f s, écart %.1e stud -> %s", id, #track.keys, track.keys[#track.keys].t, worst, out))
end
