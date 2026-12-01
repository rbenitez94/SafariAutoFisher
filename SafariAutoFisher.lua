-- Safari Auto-Fisher: extension for the Ironmon Tracker (Pokemon FireRed/LeafGreen).
-- Casts the registered rod, hooks, checks the wild encounter, and runs until the target species+level appears.
-- Toggle with the K keyboard key (BizHawk) or L + R (mGBA).

local function SafariAutoFisher()
	local self = {}
	self.version = "1.0"
	self.name = "Safari Auto-Fisher"
	self.author = "rbenitez94"
	self.description = "Auto-fishes in the Safari Zone (FRLG): casts, checks the encounter, and runs away until the target species/level appears. Toggle with K (BizHawk) or L+R (mGBA)."
	self.github = "rbenitez94/SafariAutoFisher"
	self.url = string.format("https://github.com/%s", self.github)

	------------------------- Settings (saved via TrackerAPI) -------------------------
	local ExtLabel = "SafariAutoFisher"
	local S = {
		TargetSpecies = 147, -- internal ID (= National Dex # for 1-251). Dratini=147, Poliwag=60, Magikarp=129, Goldeen=118, Psyduck=54
		TargetLevel = 0,     -- 0 = any level
		DotsWait = 50,       -- frames after casting WITHOUT pressing A
		HookTimeout = 240,   -- frames without a battle before recasting
	}
	local function loadSettings()
		for key, default in pairs(S) do
			local v = tonumber(TrackerAPI.getExtensionSetting(ExtLabel, key))
			if v ~= nil then S[key] = v else S[key] = default end
		end
	end
	local function saveSettings()
		for key, v in pairs(S) do TrackerAPI.saveExtensionSetting(ExtLabel, key, v) end
	end

	------------------------- Constants -------------------------
	local CAST_BUTTON = "Select"
	-- Safari menu is 2x2: BALL BAIT / ROCK RUN. Right+Down reaches RUN from any cursor position.
	local FLEE_MOVES = { "Right", "Down" }
	local EVAL_MIN_FRAMES = 120-- Tracker refreshes battle data every 30 frames; wait for fresh enemy data
	local FLEE_TIMEOUT = 360
	local TOGGLE_KEY_BIZHAWK = "K"  -- keyboard key on BizHawk
	local TOGGLE_COMBO = { "L", "R" } -- mGBA fallback (joypad)

	local enabled = false
	local state, sf, frame, done = "IDLE", 0, 0, false
	local DEBUG = false -- set true only for troubleshooting
	local encounterCount = 0
	local FLEE_SEQ = { [0] = "Right", [20] = "Down", [40] = "Right", [60] = "Down", [90] = "A" }
	local comboHeld = false
	local lastLoggedState = nil
	local lastEnemyKey = nil -- avoid evaluating stale data from the previous encounter

	local function log(msg) print("[Safari Auto-Fisher] " .. msg) end
	local function pulse(p) return (frame % p) < 2 end

	-- Tracker APIs (no hardcoded RAM addresses)
	-- inBattleScreen turns true as soon as the battle starts (transition); inActiveBattle() only once the action menu is shown
	local function isInBattle() return Battle and Battle.inBattleScreen == true end
	local function isBattleReady() return Battle and Battle.inActiveBattle and Battle.inActiveBattle() == true end
	local readyFrames = 0
	local function getEnemy()
		local mon = Tracker.getPokemon(1, false)
		if mon and mon.pokemonID and mon.pokemonID > 0 then
			return mon.pokemonID, (mon.level or 0), mon.personality
		end
		return 0, 0, nil
	end

	------------------------- Input output (BizHawk / mGBA) -------------------------
	local MGBA_KEYS = { A = 0, B = 1, Select = 2, Start = 3, Right = 4, Left = 5, Up = 6, Down = 7, R = 8, L = 9 }
	local function setButtons(btn)
		if Main.IsOnBizhawk() then
			joypad.set(btn)
		elseif emu then
			local mask = 0
			for k, on in pairs(btn) do
				if on and MGBA_KEYS[k] then mask = mask + 2 ^ MGBA_KEYS[k] end
			end
			emu:setKeys(math.floor(mask))
		end
	end
	local function releaseAll()
		if not Main.IsOnBizhawk() and emu then emu:setKeys(0) end
	end

	local function speciesName(id)
		local ok, name = pcall(function() return PokemonData.Pokemon[id].name end)
		return ok and name or tostring(id)
	end

	local function setEnabled(on)
		enabled = on
		state, sf, done = "IDLE", 0, false
		if on then
			local _, _, pid = getEnemy()
			lastEnemyKey = pid
			log(string.format("ON  - target: %s (#%d) Lv%s", speciesName(S.TargetSpecies), S.TargetSpecies,
				S.TargetLevel == 0 and "any" or tostring(S.TargetLevel)))
		else
			releaseAll()
			log("OFF")
		end
	end

	local function checkToggleCombo()
		local all
		if Main.IsOnBizhawk() then
			-- Keyboard key, not a GBA button, so the game never sees it
			all = (input.get() or {})[TOGGLE_KEY_BIZHAWK] == true
		else
			local pressed = Input.getJoypadInputFormatted() or {}
			all = true
			for _, k in ipairs(TOGGLE_COMBO) do
				if not pressed[k] then all = false break end
			end
		end
		if all and not comboHeld then setEnabled(not enabled) end
		comboHeld = all
	end

	------------------------- State machine -------------------------
	function self.afterEachFrame()
		checkToggleCombo()
		if not enabled or done then return end
		frame = frame + 1
		local btn = {}

		if state == "IDLE" then
			if not isInBattle() then state, sf = "CAST", 0 end

		elseif state == "CAST" then
			if sf < 4 then btn[CAST_BUTTON] = true end -- single press, no A during the dots
			sf = sf + 1
			if sf > S.DotsWait then state, sf = "HOOK", 0 end

		elseif state == "HOOK" then
			local _, _, newPid = getEnemy()
			if isInBattle() or (newPid ~= nil and newPid ~= lastEnemyKey) then
				-- A new wild mon was generated (bite hooked): stop pressing A immediately
				state, sf, readyFrames = "EVAL", 0, 0
			else
				if pulse(18) then btn["A"] = true end
				sf = sf + 1
				if sf > S.HookTimeout then state, sf = "CAST", 0 end
			end

		elseif state == "EVAL" then
			sf = sf + 1
			if isBattleReady() then readyFrames = readyFrames + 1 end
			local sp, lv, pid = getEnemy()
			if readyFrames > EVAL_MIN_FRAMES and sp > 0 and pid ~= lastEnemyKey then
				lastEnemyKey = pid
				if sp == S.TargetSpecies and (S.TargetLevel == 0 or lv == S.TargetLevel) then
					done, enabled = true, false
					releaseAll()
					log(string.format("FOUND: %s (#%d) Lv%d", speciesName(sp), sp, lv))
					-- No client.pause(): it halts the Tracker loop too and looks like a freeze.
					-- The battle menu waits for player input anyway.
					return
				end
				encounterCount = encounterCount + 1
				if DEBUG or encounterCount % 25 == 0 then
					log(string.format("#%d %s Lv%d - running", encounterCount, speciesName(sp), lv))
				end
				state, sf = "FLEE", 0
			elseif sf > 900 then -- ~15 s safety: battle intro never became ready
				state, sf = isInBattle() and "FLEE" or "CAST", 0
			end

		elseif state == "FLEE" then
			-- Cycle of 150 frames: Right, Down, Right, Down (6-frame holds, 20 apart), A at 90, then wait.
			-- Repeating the directions before every A guarantees the cursor sits on RUN.
			if isInBattle() then
				local c = sf % 150
				for start, key in pairs(FLEE_SEQ) do
					if c >= start and c < start + 6 then btn[key] = true end
				end
				sf = sf + 1
				if sf > 150 * 6 then log("Flee timed out, stopping") enabled = false releaseAll() return end
			else
				state, sf = "IDLE", 0
			end
		end

		-- DEBUG logging (off by default: BizHawk's Lua console slows down/freezes as text accumulates)
		if DEBUG and state ~= lastLoggedState then
			log(string.format("f%d state %s -> %s", frame, tostring(lastLoggedState), state))
			lastLoggedState = state
		end
		if DEBUG and frame % 30 == 0 then
			local pressed = {}
			for k in pairs(btn) do pressed[#pressed + 1] = k end
			local sp, lv, pid = getEnemy()
			log(string.format("f%d %s sf=%d btn=[%s] screen=%s ready=%s rf=%d enemy=%d Lv%d pid=%s last=%s",
				frame, state, sf, table.concat(pressed, ","), tostring(Battle.inBattleScreen),
				tostring(isBattleReady()), readyFrames, sp, lv, tostring(pid), tostring(lastEnemyKey)))
		end

		setButtons(btn)
	end

	------------------------- Options (BizHawk form) -------------------------
	function self.configureOptions()
		if not Main.IsOnBizhawk() or not forms then
			log("Options form only on BizHawk. On mGBA, edit the defaults at the top of SafariAutoFisher.lua.")
			return
		end
		local form = forms.newform(300, 230, "Safari Auto-Fisher", function() client.unpause() end)
		local fields = {
			{ "TargetSpecies", "Pokemon name" },
			{ "TargetLevel", "Level (0 = any)" },
			{ "DotsWait", "Dots wait (frames)" },
			{ "HookTimeout", "Hook timeout (frames)" },
		}
		-- Name -> Tracker species ID (case/spaces/punctuation ignored). A plain number is also accepted.
		local function normalize(s) return (tostring(s or ""):lower():gsub("[^%w]", "")) end
		local function speciesIdFromName(text)
			local n = tonumber(text)
			if n and PokemonData.isValid(n) then return n end
			local want = normalize(text)
			if want == "" then return nil end
			for id, mon in pairs(PokemonData.Pokemon) do
				if type(id) == "number" and mon.name and mon.name ~= "none" and normalize(mon.name) == want then return id end
			end
			return nil
		end
		local boxes = {}
		for i, f in ipairs(fields) do
			local y = 10 + (i - 1) * 32
			forms.label(form, f[2], 10, y + 3, 140, 20)
			if f[1] == "TargetSpecies" then
				boxes[f[1]] = forms.textbox(form, speciesName(S.TargetSpecies), 110, 20, nil, 160, y)
			else
				boxes[f[1]] = forms.textbox(form, tostring(S[f[1]]), 80, 20, "UNSIGNED", 160, y)
			end
		end
		forms.button(form, "Save", function()
			for key, box in pairs(boxes) do
				local text = forms.gettext(box)
				if key == "TargetSpecies" then
					local id = speciesIdFromName(text)
					if id then S[key] = id else log("Unknown Pokemon name: '" .. tostring(text) .. "' - target not changed") end
				else
					local v = tonumber(text)
					if v then S[key] = v end
				end
			end
			saveSettings()
			log(string.format("Saved - target %s (#%d) Lv%s", speciesName(S.TargetSpecies), S.TargetSpecies,
				S.TargetLevel == 0 and "any" or tostring(S.TargetLevel)))
			forms.destroy(form)
			client.unpause()
		end, 100, 150, 90, 25)
	end

	-- "Check for Updates" button: compares self.version with the latest GitHub release tag (e.g. v1.0)
	function self.checkForUpdates()
		local versionResponsePattern = '"tag_name":%s+"%w+(%d+%.%d+)"'
		local versionCheckUrl = string.format("https://api.github.com/repos/%s/releases/latest", self.github or "")
		local downloadUrl = string.format("%s/releases/latest", self.url or "")
		local compareFunc = function(a, b) return a ~= b and not Utils.isNewerVersion(a, b) end
		local isUpdateAvailable = Utils.checkForVersionUpdate(versionCheckUrl, self.version, versionResponsePattern, compareFunc)
		return isUpdateAvailable, downloadUrl
	end

	function self.startup()
		loadSettings()
		state, sf, frame, done, enabled = "IDLE", 0, 0, false, false
	end

	function self.unload()
		enabled = false
		releaseAll()
	end

	return self
end
return SafariAutoFisher
