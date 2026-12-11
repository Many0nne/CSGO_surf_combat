-- Tutoriel jouable (#702), côté client : suit les placements décidés par le serveur (TutorialService, remote
-- Tutorial). START : le serveur fait entrer le joueur dans le tutoriel, le client quitte le menu et attend le
-- personnage (GameStateController.enterTutorial) ; STAGE : placé au départ d'une étape, regard remis vers la piste.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local TutorialLayout = require(Shared:WaitForChild("TutorialLayout"))
local TutorialRules = require(Shared:WaitForChild("TutorialRules"))

local TutorialClient = {}

type Deps = {
	gameState: any, -- GameStateController (enterTutorial)
	fpsCamera: any, -- FPSCamera (setAngles)
}

local remote: RemoteEvent? = nil
local currentStage: TutorialLayout.Stage? = nil
-- Appelés à chaque placement au départ d'une étape (sonde de mesure, consignes à l'étape 2)
local placedListeners: { (TutorialLayout.Stage) -> () } = {}

-- Cette méthode permet de lire l'étape en cours lorsque l'écran ou la sonde en a besoin ; nil hors tutoriel.
function TutorialClient.stage(): TutorialLayout.Stage?
	return currentStage
end

-- Cette méthode permet de demander au serveur de repartir du départ de l'étape lorsque le joueur recommence (ou que la
-- sonde de mesure lance un essai).
function TutorialClient.reset()
	if remote then
		remote:FireServer(TutorialRules.RESET)
	end
end

-- Cette méthode permet d'être prévenu de chaque placement au départ d'une étape lorsque la sonde de mesure attend le
-- début de son essai.
function TutorialClient.onPlaced(listener: (TutorialLayout.Stage) -> ()): () -> ()
	table.insert(placedListeners, listener)
	return function()
		local index = table.find(placedListeners, listener)
		if index then
			table.remove(placedListeners, index)
		end
	end
end

-- Cette méthode permet de brancher le remote Tutorial lorsque le client démarre.
function TutorialClient.init(deps: Deps)
	task.spawn(function()
		local found = ReplicatedStorage:WaitForChild(NetworkProtocol.Names.TUTORIAL, 30)
		if not found or not found:IsA("RemoteEvent") then
			return
		end
		remote = found
		found.OnClientEvent:Connect(function(message: any, stage: any)
			if not table.find(TutorialLayout.STAGES, stage) then
				return
			end
			currentStage = stage
			if message == TutorialRules.START then
				deps.gameState.enterTutorial()
			end
			-- Regard vers la piste (-Z, cap 0) à chaque départ
			deps.fpsCamera.setAngles(0, 0)
			for _, listener in table.clone(placedListeners) do
				task.spawn(listener, stage)
			end
		end)
	end)
end

return TutorialClient
