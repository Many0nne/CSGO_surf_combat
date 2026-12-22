-- Règles pures du clip de la partie (#499) : tampons, séries, recalage de la caméra, durée de la phase de résultat.
return function(T, Loader)
	local loader = Loader.new()
	local R = loader:require("src/shared/HighlightClipRules")
	local GameConfig = loader:require("src/shared/GameConfig")
	local HighlightRules = loader:require("src/server/HighlightRules")

	-- Cette méthode permet de remplir une piste serveur d'un personnage qui avance sur X à `speed` studs/s, un relevé
	-- tous les 0,05 s de t0 à t1, lorsqu'un test a besoin d'un historique.
	local function movingTrack(t0: number, t1: number, speed: number)
		local track = R.newTrack()
		local t = t0
		while t <= t1 + 1e-9 do
			R.recordTrack(track, t, Vector3.new(speed * (t - t0), 0, 0), 0)
			t += 0.05
		end
		return track
	end

	-- Cette méthode permet de remplir le tampon caméra d'un tireur qui suit la même trajectoire et regarde devant lui
	-- (lacet 0 = -Z, tangage `pitch`) lorsqu'un test simule le client.
	local function cameraOf(t0: number, t1: number, speed: number, pitch: number, offset: number?)
		local ring = R.newCameraRing()
		local t = t0
		while t <= t1 + 1e-9 do
			R.pushCamera(ring, t, speed * (t - t0) + (offset or 0), 0, 0, 2.1, 0, pitch, 0, speed)
			t += 1 / R.CAMERA_HZ
		end
		return ring
	end

	T.describe("HighlightClipRules constantes", function()
		T.it("même durée maximale que la notation", function()
			T.expectEqual(R.MAX_DURATION, HighlightRules.MAX_DURATION)
		end)

		T.it("les tampons couvrent la plus longue chaîne et la marge de la demande", function()
			local longest = HighlightRules.PRE_ROLL
				+ (HighlightRules.MAX_KILLS - 1) * HighlightRules.MULTI_WINDOW
				+ HighlightRules.POST_ROLL
			T.expect(R.CAMERA_SECONDS >= longest + 2)
			T.expect(R.TRACK_SECONDS >= longest + 2)
		end)

		T.it("phase de résultat rallongée de la durée du clip et de sa marge", function()
			T.expectEqual(R.resultDuration(nil), GameConfig.RESULT_DURATION)
			T.expectEqual(R.resultDuration(0), GameConfig.RESULT_DURATION)
			T.expectEqual(R.resultDuration(4), GameConfig.RESULT_DURATION + 4 + R.CLIP_MARGIN)
		end)
	end)

	T.describe("HighlightClipRules séries", function()
		T.it("aller-retour avec lignes absentes", function()
			local rows = { { 1.234, -5.5, 3 }, false, { 1.3, -5.25, 3.14159 } }
			local text = R.encodeSeries(rows, { 100, 100, 1000 })
			local decoded = R.decodeSeries(text, { 100, 100, 1000 }, 10)
			T.expect(decoded ~= nil)
			T.expectEqual(#decoded, 3)
			T.expectEqual(decoded[2], false)
			T.expectNear(decoded[1][1], 1.23, 1e-9)
			T.expectNear(decoded[3][2], -5.25, 1e-9)
			T.expectNear(decoded[3][3], 3.142, 1e-9)
		end)

		T.it("série vide", function()
			local decoded = R.decodeSeries(R.encodeSeries({}, { 1 }), { 1 }, 10)
			T.expectEqual(#decoded, 0)
		end)

		T.it("refuse trop de lignes, une ligne incomplète ou illisible, un autre type", function()
			T.expectEqual(R.decodeSeries("1;2;3", { 1 }, 2), nil)
			T.expectEqual(R.decodeSeries("1,2;3", { 1, 1 }, 5), nil)
			T.expectEqual(R.decodeSeries("1,x", { 1, 1 }, 5), nil)
			T.expectEqual(R.decodeSeries("1.5,2", { 1, 1 }, 5), nil)
			T.expectEqual(R.decodeSeries("1,2,3", { 1, 1 }, 5), nil)
			T.expectEqual(R.decodeSeries(42, { 1 }, 5), nil)
		end)

		T.it("la plus longue demande de caméra tient sous la taille maximale renvoyée", function()
			local ring = R.newCameraRing()
			for i = 1, R.CAMERA_CAPACITY do
				local t = i / R.CAMERA_HZ
				R.pushCamera(
					ring,
					t,
					1000 + 80 * t,
					50 + math.sin(t) * 20,
					-900 + 60 * t,
					2.1,
					3000 + 400 * t,
					-30,
					31,
					99
				)
			end
			local rows = R.cameraRows(ring, 20, 20 + R.POV_REQUEST_SECONDS)
			T.expect(#rows >= R.POV_REQUEST_SECONDS * R.CAMERA_HZ)
			local text = R.encodeSeries(rows, R.CAMERA_SCALES)
			T.expect(#text < R.POV_MAX_BYTES, "taille " .. #text)
		end)
	end)

	T.describe("HighlightClipRules tampon caméra", function()
		T.it("garde les CAMERA_CAPACITY derniers échantillons, dans l'ordre", function()
			local ring = R.newCameraRing(4)
			for i = 1, 6 do
				R.pushCamera(ring, i, i, 0, 0, 0, 0, 0, 0, 0)
			end
			local rows = R.cameraRows(ring, 0, 100)
			T.expectEqual(#rows, 4)
			T.expectEqual(rows[1][2], 3)
			T.expectEqual(rows[4][2], 6)
		end)

		T.it("fenêtre encadrée d'un échantillon de part et d'autre, temps relatifs", function()
			local ring = R.newCameraRing(10)
			for i = 1, 10 do
				R.pushCamera(ring, i, i, 0, 0, 0, 0, 0, 0, 0)
			end
			local rows = R.cameraRows(ring, 3.5, 5.5)
			T.expectEqual(#rows, 4, "3, 4, 5, 6")
			T.expectNear(rows[1][1], -0.5)
			T.expectNear(rows[4][1], 2.5)
		end)

		T.it("échantillon dû à la cadence, et après un recul d'horloge qui vide le tampon", function()
			local ring = R.newCameraRing()
			T.expect(R.cameraDue(ring, 10))
			R.pushCamera(ring, 10, 0, 0, 0, 0, 0, 0, 0, 0)
			T.expect(not R.cameraDue(ring, 10 + R.CAMERA_SPACING / 2))
			T.expect(R.cameraDue(ring, 10 + R.CAMERA_SPACING * 1.01))
			T.expect(R.cameraDue(ring, 5))
			R.pushCamera(ring, 5, 0, 0, 0, 0, 0, 0, 0, 0)
			T.expectEqual(ring.count, 1)
		end)
	end)

	T.describe("HighlightClipRules piste serveur", function()
		T.it("interpole entre deux relevés", function()
			local track = movingTrack(0, 1, 100)
			local pos = R.trackAt(track, 0.525)
			T.expectNear(pos.X, 52.5, 1e-6)
		end)

		T.it("absent dans un trou (mort) et loin des bords", function()
			local track = R.newTrack()
			R.recordTrack(track, 0, Vector3.zero, 0)
			R.recordTrack(track, 0.05, Vector3.zero, 0)
			R.recordTrack(track, 3, Vector3.new(50, 0, 0), 0)
			T.expectEqual(R.trackAt(track, 1.5), nil, "trou de réapparition")
			T.expect(R.trackAt(track, 0.1) ~= nil, "tenue jusqu'à la mort même si elle a réapparu depuis")
			T.expectEqual(R.trackAt(track, 2.9), nil, "pas de réapparition en avance")
			T.expectEqual(R.trackAt(track, 4), nil, "après la piste")
			T.expectEqual(R.trackAt(track, -1), nil, "avant la piste")
			T.expect(R.trackAt(track, 3.1) ~= nil, "juste après le dernier relevé")
		end)

		T.it("ignore les relevés trop rapprochés et les valeurs non finies", function()
			local track = R.newTrack()
			T.expect(R.recordTrack(track, 1, Vector3.zero, 0))
			T.expect(not R.recordTrack(track, 1.01, Vector3.zero, 0))
			T.expect(not R.recordTrack(track, 2, Vector3.new(0 / 0, 0, 0), 0))
			T.expect(not R.recordTrack(track, 2, Vector3.zero, math.huge))
		end)

		T.it("couvre TRACK_SECONDS à la cadence des joueurs, le plus ancien écrasé", function()
			-- Relevés à 0,05 s : la piste garde TRACK_CAPACITY relevés, plus de TRACK_SECONDS à cette cadence
			local kept = R.TRACK_CAPACITY * 0.05
			local track = movingTrack(0, kept + 20, 10)
			T.expectEqual(R.trackAt(track, 5), nil, "trop ancien")
			T.expect(R.trackAt(track, kept + 20 - R.TRACK_SECONDS + 0.5) ~= nil)
		end)

		T.it("lignes à pas fixe, absentes hors piste", function()
			local track = movingTrack(1, 2, 10)
			local rows, any = R.trackRows(track, 0, R.rowCount(0, 2, 20), 20)
			T.expect(any)
			T.expectEqual(#rows, 41)
			T.expectEqual(rows[1], false)
			T.expectNear(rows[41][1], 10, 1e-6)
		end)
	end)

	T.describe("HighlightClipRules tirs", function()
		T.it("liste les tirs de la fenêtre dans l'ordre, les plus anciens écrasés", function()
			local ring = R.newShotRing()
			for i = 1, R.SHOT_CAPACITY + 5 do
				R.pushShot(ring, i, Vector3.new(0, 0, -1))
			end
			local shots = R.shotsIn(ring, 0, 1000)
			T.expectEqual(#shots, R.SHOT_CAPACITY)
			T.expectEqual(shots[1].t, 6)
			T.expectEqual(#R.shotsIn(ring, 10, 12), 3)
		end)
	end)

	T.describe("HighlightClipRules changements d'arme", function()
		T.it("arme en main au début, puis chaque changement de la fenêtre", function()
			local ring = R.newEquipRing()
			R.pushEquip(ring, 1, "AWP", "skinA")
			R.pushEquip(ring, 5, nil)
			R.pushEquip(ring, 5.05, "Knife")
			R.pushEquip(ring, 7, nil)
			R.pushEquip(ring, 8, "AWP", "skinA")
			R.pushEquip(ring, 20, "Glock")
			local list = R.equipsIn(ring, 3, 10)
			T.expectEqual(#list, 4)
			T.expectEqual(list[1].t, 3)
			T.expectEqual(list[1].tool, "AWP")
			T.expectEqual(list[1].skinId, "skinA")
			-- Rangement suivi d'une sortie immédiate : passage direct au couteau
			T.expectEqual(list[2].tool, "Knife")
			T.expectEqual(list[3].tool, nil)
			T.expectEqual(list[4].t, 8)
		end)

		T.it("sans arme connue au début, la liste commence au premier changement", function()
			local ring = R.newEquipRing()
			R.pushEquip(ring, 4, "AWP")
			local list = R.equipsIn(ring, 3, 10)
			T.expectEqual(#list, 1)
			T.expectEqual(list[1].t, 4)
		end)

		T.it("une entrée qui ne change rien est écartée", function()
			local ring = R.newEquipRing()
			R.pushEquip(ring, 1, "AWP")
			R.pushEquip(ring, 4, "AWP")
			T.expectEqual(#R.equipsIn(ring, 3, 10), 1)
		end)

		T.it("lecture : arme du clip au début si la liste n'y commence pas, entrées abîmées ignorées", function()
			local clip = {
				duration = 6,
				tool = "AWP",
				skinId = "s",
				equips = { { t = 2, tool = "Knife" }, { t = "x" }, { t = 99, tool = "Glock" }, { t = 1, tool = 3 } },
			}
			local list = R.equipTimeline(clip :: any)
			T.expectEqual(#list, 2)
			T.expectEqual(list[1].t, 0)
			T.expectEqual(list[1].tool, "AWP")
			T.expectEqual(list[1].skinId, "s")
			T.expectEqual(list[2].tool, "Knife")
			local old = R.equipTimeline({ duration = 6, tool = "AWP" } :: any)
			T.expectEqual(#old, 1)
			local held = R.equipTimeline({ duration = 6, tool = "AWP", equips = { { t = 0, tool = "Knife" } } } :: any)
			T.expectEqual(#held, 1)
			T.expectEqual(held[1].tool, "Knife")
		end)
	end)

	T.describe("HighlightClipRules angles", function()
		T.it("lookOf et anglesOf sont réciproques (convention FPSCamera)", function()
			local look = R.lookOf(0, 0)
			T.expectNear(look.Z, -1, 1e-9)
			local yaw, pitch = R.anglesOf(R.lookOf(37, -12))
			T.expectNear(yaw, 37, 1e-6)
			T.expectNear(pitch, -12, 1e-6)
		end)

		T.it("cap de la racine converti en lacet de caméra", function()
			-- FPSCamera tourne la racine de CFrame.Angles(0, rad(-lacet), 0) : cap = -rad(lacet)
			T.expectNear(R.cameraYawOf(math.rad(-90)), 90, 1e-9)
		end)
	end)

	T.describe("HighlightClipRules.checkPov (recalage)", function()
		local track = movingTrack(0, 4, 50)
		-- Cette méthode permet de lire la piste serveur du test lorsque le recalage la consulte.
		local function serverAt(t)
			return (R.trackAt(track, t))
		end
		local forward = { t = 2, dir = Vector3.new(0, 0, -1), aimed = true }

		T.it("accepte une caméra honnête, en avance de la latence", function()
			local ring = cameraOf(0, 4, 50, 0, 50 * 0.15)
			local ok, why = R.checkPov(R.cameraRows(ring, 0.5, 3.5), 0.5, serverAt, { forward })
			T.expect(ok, why)
		end)

		T.it("refuse une caméra loin de la piste serveur", function()
			local ring = cameraOf(0, 4, 50, 0, 40)
			local ok, why = R.checkPov(R.cameraRows(ring, 0.5, 3.5), 0.5, serverAt, {})
			T.expect(not ok)
			T.expect(string.find(why, "position") ~= nil, why)
		end)

		T.it("refuse une caméra qui ne regarde pas le tir accepté (aimbot masqué)", function()
			local ring = cameraOf(0, 4, 50, 0)
			local up = { t = 2, dir = Vector3.new(0, 0.5, -1).Unit, aimed = true }
			local ok, why = R.checkPov(R.cameraRows(ring, 0.5, 3.5), 0.5, serverAt, { up })
			T.expect(not ok)
			T.expect(string.find(why, "visée") ~= nil, why)
		end)

		T.it("ignore la direction d'un coup de couteau (non visé)", function()
			local ring = cameraOf(0, 4, 50, 0)
			local swing = { t = 2, dir = Vector3.new(1, 0, 0), aimed = false }
			local ok, why = R.checkPov(R.cameraRows(ring, 0.5, 3.5), 0.5, serverAt, { swing })
			T.expect(ok, why)
		end)

		T.it("refuse un tir hors de la caméra, des temps non croissants, une caméra vide", function()
			local ring = cameraOf(0, 1, 50, 0)
			T.expect(not R.checkPov(R.cameraRows(ring, 0.5, 1), 0.5, serverAt, { forward }))
			T.expect(not R.checkPov({ { 0, 0, 0, 0, 2, 0, 0, 0, 0 }, { 0, 0, 0, 0, 2, 0, 0, 0, 0 } }, 0, serverAt, {}))
			T.expect(not R.checkPov({}, 0, serverAt, {}))
		end)
	end)

	T.describe("HighlightClipRules.buildPov", function()
		local track = movingTrack(0, 4, 50)
		-- Cette méthode permet de lire position et cap de la piste du test lorsque le POV est reconstruit.
		local function serverAt(t)
			return R.trackAt(track, t)
		end

		T.it("reprend les échantillons du client quand ils couvrent l'instant", function()
			local ring = cameraOf(0, 4, 50, -20)
			local rows = R.buildPov(1, 31, R.cameraRows(ring, 1, 2), serverAt, {})
			T.expectEqual(#rows, 31)
			T.expectNear(rows[1][1], 50, 1e-6)
			T.expectNear(rows[16][6], -20, 1e-6, "tangage du client")
		end)

		T.it("sans client : position serveur, tangage dégradé tiré vers le tir", function()
			local shot = { t = 2, dir = Vector3.new(0, -0.5, -1).Unit, aimed = true }
			local rows = R.buildPov(1, 61, nil, serverAt, { shot })
			local atShot = rows[31]
			T.expectNear(atShot[1], 100, 1e-6)
			T.expectNear(atShot[4], R.DEFAULT_EYE)
			local _, shotPitch = R.anglesOf(shot.dir)
			T.expectNear(atShot[6], shotPitch, 1e-6, "visée du tir à son instant")
			T.expectEqual(rows[1][6], 0, "tangage neutre loin des tirs")
		end)

		T.it("déroule le lacet (pas de saut de 360°) et marque les absences", function()
			local spin = R.newTrack()
			R.recordTrack(spin, 0, Vector3.zero, math.rad(179))
			R.recordTrack(spin, 0.05, Vector3.zero, math.rad(-179))
			local rows = R.buildPov(0, 12, nil, function(t)
				return R.trackAt(spin, t)
			end, {})
			T.expect(math.abs(rows[2][5] - rows[1][5]) < 5, "lacets voisins")
			T.expectEqual(rows[12], false, "après la piste")
		end)
	end)

	T.describe("HighlightClipRules montage", function()
		local spans = { { start = 100, stop = 103.7 }, { start = 105, stop = 106.8 }, { start = 109, stop = 111.1 } }
		local segments, duration = R.montage(spans)

		T.it("plans bout à bout, début réel gardé", function()
			T.expectEqual(#segments, 3)
			T.expectNear(duration, 7.6, 1e-9)
			T.expectNear(segments[2].at, 3.7, 1e-9)
			T.expectNear(segments[2].from, 5, 1e-9)
			T.expectNear(segments[3].at, 5.5, 1e-9)
		end)

		T.it("instant réel placé dans le montage, nil dans une coupe", function()
			T.expectNear(R.clipTime(spans, segments, 100), 0, 1e-9)
			T.expectNear(R.clipTime(spans, segments, 106), 4.7, 1e-9)
			T.expectEqual(R.clipTime(spans, segments, 104), nil)
			T.expectEqual(R.clipTime(spans, segments, 99), nil)
			T.expectEqual(R.clipTime(spans, segments, 112), nil)
			T.expectNear(R.clipTime(spans, segments, 111.1), 7.6, 1e-9, "fin du clip comprise")
			T.expectEqual(R.clipTime(spans, segments, 103.7), nil, "la coupe appartient au plan suivant")
		end)

		T.it("plan joué et temps réel retrouvés à la lecture", function()
			T.expectEqual(R.segmentAt(segments, 0), 1)
			T.expectEqual(R.segmentAt(segments, segments[2].at), 2)
			T.expectEqual(R.segmentAt(segments, 99), 3)
			T.expectNear(R.sourceTime(segments, 4.7), 6, 1e-9)
		end)

		T.it("lecture d'une série : rien n'est interpolé d'un plan à l'autre", function()
			local ranges = R.rowRanges(segments, 10)
			local rows = {}
			for i, range in ranges do
				T.expectEqual(range.first, #rows + 1)
				for _ = 1, range.count do
					table.insert(rows, { i * 1000 })
				end
			end
			local out = {}
			local t = 0
			while t <= duration do
				local index = R.segmentAt(segments, t)
				T.expect(R.sampleRows(rows, 10, t - segments[index].at, out, nil, ranges[index]))
				T.expectEqual(out[1], index * 1000)
				t += 0.013
			end
		end)

		T.it("arme en main reprise à chaque plan, même changée pendant une coupe", function()
			local ring = R.newEquipRing()
			R.pushEquip(ring, 90, "AWP")
			R.pushEquip(ring, 104, "Knife")
			R.pushEquip(ring, 106, "AWP")
			R.pushEquip(ring, 108, "Glock")
			local list = R.montageEquips(ring, spans, segments)
			T.expectEqual(#list, 4)
			T.expectEqual(list[1].tool, "AWP")
			T.expectEqual(list[2].tool, "Knife")
			T.expectEqual(list[2].t, segments[2].at, "posée à la coupe exacte")
			T.expectEqual(list[3].tool, "AWP")
			T.expectNear(list[3].t, 4.7, 1e-9)
			T.expectEqual(list[4].tool, "Glock")
			T.expectEqual(list[4].t, segments[3].at)
		end)

		T.it("caméra plan par plan : client où il est connu, serveur ailleurs, réapparition tenue", function()
			local track = R.newTrack()
			local t = 100
			while t <= 112 do
				-- Mort de 104,5 à 105,5 : le deuxième plan commence sans personnage
				if t < 104.5 or t > 105.5 then
					R.recordTrack(track, t, Vector3.new(t, 0, 0), 0)
				end
				t += 0.05
			end
			local client = {}
			for i = 0, 40 do
				table.insert(client, { 99.99 + i / 10, 500, 0, 0, 2.1, 0, -5, 0, 0 })
			end
			local rows = R.montagePov(spans, segments, client, function(at)
				return R.trackAt(track, at)
			end, {})
			local ranges = R.rowRanges(segments, R.POV_HZ)
			T.expectEqual(#rows, ranges[3].first + ranges[3].count - 1)
			T.expectNear(rows[1][1], 500, 1e-6, "client")
			T.expect(rows[ranges[2].first] ~= false, "première position connue tenue")
			T.expectNear(rows[ranges[2].first][1], 105.5, 0.3)
			T.expectNear(rows[ranges[3].first][1], 109, 0.1, "serveur")
		end)

		T.it("monde figé après `limit`", function()
			local track = movingTrack(0, 2, 10)
			local rows = R.trackRows(track, 1, 41, 20, 2)
			T.expectNear(rows[41][1], 20, 1e-6)
			T.expectEqual(R.trackRows(track, 1, 41, 20)[41], false)
		end)
	end)

	T.describe("HighlightClipRules demandes de caméra", function()
		T.it("ne demande que les morceaux pas encore reçus", function()
			local spans = { { start = 0, stop = 4 }, { start = 6, stop = 8 }, { start = 10, stop = 12 } }
			local missing = R.missingWindows(spans, { { start = 6, stop = 7 }, { start = -5, stop = 4 } })
			T.expectEqual(#missing, 2)
			T.expectEqual(missing[1].start, 7)
			T.expectEqual(missing[1].stop, 8)
			T.expectEqual(missing[2].start, 10)
			T.expectEqual(#R.missingWindows(spans, {}), 3)
			T.expectEqual(#R.missingWindows(spans, { { start = 0, stop = 11.95 } }), 0, "reste trop court")
		end)

		T.it("répartit une longue demande sans dépasser POV_REQUEST_SECONDS ni rien perdre", function()
			local batches = R.requestBatches({ { start = 0, stop = 14 }, { start = 20, stop = 29 } })
			local total = 0
			for _, windows in batches do
				local seconds = 0
				for _, window in windows do
					seconds += window.stop - window.start
				end
				T.expect(seconds <= R.POV_REQUEST_SECONDS + 1e-9)
				total += seconds
			end
			T.expectNear(total, 23, 1e-9)
			T.expectEqual(#batches, 3)
			T.expectEqual(#R.requestBatches({}), 0)
		end)

		T.it("fenêtres du tampon : temps relatifs à la première, croissants, dans la borne du décodage", function()
			local ring = R.newCameraRing()
			for i = 1, 600 do
				R.pushCamera(ring, i / 30, i, 0, 0, 0, 0, 0, 0, 0)
			end
			local windows = { { start = 2, stop = 4 }, { start = 4, stop = 5 }, { start = 9, stop = 10 } }
			local rows = R.cameraWindows(ring, windows)
			T.expect(#rows <= R.maxCameraRows(windows))
			for i = 2, #rows do
				T.expect(rows[i][1] > rows[i - 1][1])
			end
			T.expectNear(rows[#rows][1], 8, 0.05)
		end)
	end)

	T.describe("HighlightClipRules.sampleRows", function()
		T.it("interpole et suit le plus court chemin pour un cap", function()
			local rows = { { 0, math.rad(170) }, { 10, math.rad(-170) } }
			local out = {}
			T.expect(R.sampleRows(rows, 1, 0.5, out, 2))
			T.expectNear(out[1], 5, 1e-9)
			T.expectNear(math.abs(out[2]), math.pi, 1e-6)
		end)

		T.it("absent au bord d'une ligne absente", function()
			local rows = { { 0 }, false, { 2 } }
			local out = {}
			T.expect(R.sampleRows(rows, 1, 0.2, out))
			T.expect(not R.sampleRows(rows, 1, 0.8, out))
			T.expect(not R.sampleRows(rows, 1, 1.2, out))
		end)
	end)

	T.describe("HighlightClipRules.readClip", function()
		T.it("refuse un clip abîmé ou d'une autre version", function()
			T.expectEqual(R.readClip(nil), nil)
			T.expectEqual(R.readClip({ version = 99 }), nil)
			local clip: any = {
				version = R.VERSION,
				duration = 4,
				segments = { { at = 0, from = 0, duration = 4 } },
				killerId = 1,
				killerName = "a",
				weapon = "AWP",
				degraded = false,
				pov = "",
				actors = {},
				shots = {},
				kills = {},
			}
			T.expect(R.readClip(clip) ~= nil)
			clip.duration = 60
			clip.segments = { { at = 0, from = 0, duration = 60 } }
			T.expectEqual(R.readClip(clip), nil, "trop long")
			clip.duration = 4
			T.expectEqual(R.readClip(clip), nil, "plans plus longs que le clip")
			clip.segments = {}
			T.expectEqual(R.readClip(clip), nil, "aucun plan")
			clip.segments = { { at = 0, from = 0, duration = 2 }, { at = 3, from = 5, duration = 2 } }
			T.expectEqual(R.readClip(clip), nil, "trou entre deux plans")
			clip.segments = { { at = 0, from = 0, duration = 2 }, { at = 2, from = 5, duration = 2 } }
			T.expect(R.readClip(clip) ~= nil)
		end)
	end)

	T.describe("HighlightClipRules.trackSpeed (#731)", function()
		T.it("vitesse horizontale des derniers instants, même si le dernier paquet date un peu", function()
			local track = movingTrack(10, 12, 260)
			for _, late in { 0, 0.05, 0.2 } do
				T.expect(math.abs(R.trackSpeed(track, 12 + late, 0.3) - 260) < 1, "retard " .. late)
			end
		end)

		T.it("téléportation dans la fenêtre : 0, puis de nouveau juste une fois passée", function()
			local track = R.newTrack()
			for i = 0, 20 do
				local x = i * 0.05 * 100 + (if i >= 15 then 90 else 0)
				R.recordTrack(track, 10 + i * 0.05, Vector3.new(x, 0, 0), 0)
				if i == 14 or i == 16 then
					T.expectEqual(math.round(R.trackSpeed(track, 10 + i * 0.05, 0.3)), if i == 14 then 100 else 0)
				end
			end
			T.expectEqual(R.trackSpeed(track, 11, 0.3), 0, "encore dans la fenêtre")
			R.recordTrack(track, 11.05, Vector3.new(105 + 90, 0, 0), 0)
			R.recordTrack(track, 11.1, Vector3.new(110 + 90, 0, 0), 0)
			T.expectEqual(math.round(R.trackSpeed(track, 11.1, 0.3)), 100)
		end)

		T.it("0 sans relevé récent, sans relevé, ou à l'arrêt ; hauteur ignorée", function()
			T.expectEqual(R.trackSpeed(movingTrack(10, 12, 260), 13, 0.3), 0, "trop vieux")
			T.expectEqual(R.trackSpeed(R.newTrack(), 12, 0.3), 0)
			T.expectEqual(R.trackSpeed(movingTrack(10, 12, 0), 12, 0.3), 0)
			local falling = R.newTrack()
			for i = 0, 20 do
				R.recordTrack(falling, 10 + i * 0.05, Vector3.new(0, -i * 20, 0), 0)
			end
			T.expectEqual(R.trackSpeed(falling, 11, 0.3), 0, "chute verticale")
		end)
	end)

	T.describe("HighlightClipRules.killFeedLine (#534)", function()
		local clip = {
			version = R.VERSION,
			duration = 4,
			killerId = 7,
			killerName = "Tireur",
			weapon = "AWP",
			degraded = false,
			pov = "",
			actors = { { id = -2, name = "Marcel", track = "" }, { id = 9, name = "Zoe", track = "" } },
			shots = {},
			kills = {},
		}

		T.it("compose tueur, arme du kill, tête et victime nommée par le kill", function()
			local line =
				R.killFeedLine(clip, { t = 1, victimId = 9, victimName = "Zoé", headshot = true, weapon = "Deagle" })
			T.expectEqual(line.killer, "Tireur")
			T.expectEqual(line.killerIsBot, false)
			T.expectEqual(line.victim, "Zoé")
			T.expectEqual(line.victimIsBot, false)
			T.expectEqual(line.weapon, "Deagle")
			T.expectEqual(line.headshot, true)
			T.expectEqual(line.mine, true)
		end)

		T.it("retombe sur le figurant, l'arme du clip et reconnaît un bot", function()
			local line = R.killFeedLine(clip, { t = 1, victimId = -2, headshot = false })
			T.expectEqual(line.victim, "Marcel")
			T.expectEqual(line.victimIsBot, true)
			T.expectEqual(line.weapon, "AWP")
			T.expectEqual(line.headshot, false)
		end)

		T.it("nomme « ? » une victime inconnue", function()
			T.expectEqual(R.killFeedLine(clip, { t = 1, victimId = 42, headshot = false }).victim, "?")
		end)
	end)
end
