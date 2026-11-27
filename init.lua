-- m_blocks_v4: one block per semitone from C1 to C8 (85 blocks).
-- Each block plays a plain sine tone of its exact frequency (4 seconds).
-- Step onto a block to hear its note. Stack more note blocks UNDER the one
-- you are standing on and the whole stack sounds together (a chord).
-- The notes stop immediately when you step off the blocks (or jump).
-- The played notes and their frequencies are shown in the chat log.
--
-- Textures (generated, one per note) show the note name. Naturals keep their
-- colour and get lighter with each octave; sharps are grey, also lighter
-- with each octave.

local modname = core.get_current_modname()

local NOTE_LABELS = {"C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"}
local FLAT_LABELS = {"", "Db", "", "Eb", "", "", "Gb", "", "Ab", "", "Bb", ""}
local NOTE_FILES  = {"c", "cs", "d", "ds", "e", "f", "fs", "g", "gs", "a", "as", "b"}

local FIRST_NOTE = 12 -- semitones above C0: C1
local LAST_NOTE  = 96 -- C8

local SHOW_NOTES        = true -- print played notes + Hz in the chat log
local MAX_HEAR_DISTANCE = 32   -- nodes
local TOTAL_GAIN        = 1.0  -- overall loudness of a chord

----------------------------------------------------------------------
-- Block registration
----------------------------------------------------------------------

-- notes[nodename] = {sound = "m_blocks_v4_c4", label = "C4", freq = 261.63}
local notes = {}

for n = FIRST_NOTE, LAST_NOTE do
	local pitch_class = n % 12
	local octave = math.floor(n / 12)
	local id = NOTE_FILES[pitch_class + 1] .. octave
	local label = NOTE_LABELS[pitch_class + 1] .. octave
	local freq = 440 * 2 ^ ((n - 57) / 12)
	local nodename = modname .. ":" .. id

	local name = label
	if FLAT_LABELS[pitch_class + 1] ~= "" then
		name = label .. " / " .. FLAT_LABELS[pitch_class + 1] .. octave
	end

	notes[nodename] = {sound = modname .. "_" .. id, label = label, freq = freq}

	core.register_node(nodename, {
		description = ("Music Block %s (%.2f Hz)"):format(name, freq),
		tiles = {modname .. "_" .. id .. ".png"},
		groups = {cracky = 3, oddly_breakable_by_hand = 3, musicblock = 1},
		is_ground_content = false,
	})
end

----------------------------------------------------------------------
-- Playing a stack
----------------------------------------------------------------------

-- Starting at `top`, walk down through contiguous note blocks and play
-- each distinct note at once. `who` (player name) gets the chat line.
-- Returns the list of sound handles so the notes can be stopped later.
local function play_stack(top, who)
	local seen, list = {}, {}
	local p = vector.copy(top)
	while #list < (LAST_NOTE - FIRST_NOTE + 1) do
		local node = core.get_node_or_nil(p)
		local note = node and notes[node.name]
		if not note then break end
		if not seen[note.sound] then
			seen[note.sound] = true
			list[#list + 1] = note
		end
		p.y = p.y - 1
	end

	local handles = {}
	if #list == 0 then return handles end

	table.sort(list, function(a, b) return a.freq < b.freq end)

	-- scale down so big chords do not clip
	local gain = TOTAL_GAIN / math.sqrt(#list)
	local parts = {}
	for _, note in ipairs(list) do
		-- not ephemeral: we need the handle to be able to stop it
		local handle = core.sound_play(note.sound, {
			pos = top,
			gain = gain,
			max_hear_distance = MAX_HEAR_DISTANCE,
		})
		if handle then
			handles[#handles + 1] = handle
		end
		parts[#parts + 1] = ("%s (%.2f Hz)"):format(note.label, note.freq)
	end

	if SHOW_NOTES and who then
		core.chat_send_player(who, "Played: " .. table.concat(parts, " + "))
	end

	return handles
end

----------------------------------------------------------------------
-- Detecting walking, stopping when the player leaves the blocks
----------------------------------------------------------------------

-- active[player name] = {hash = hash of the block stood on, handles = {...}}
local active = {}

local function stop_player(name)
	local state = active[name]
	if not state then return end
	for _, handle in ipairs(state.handles) do
		core.sound_stop(handle)
	end
	active[name] = nil
end

-- checked on every server step, so notes stop as soon as possible
core.register_globalstep(function(dtime)
	for _, player in ipairs(core.get_connected_players()) do
		local name = player:get_player_name()
		local pos = player:get_pos()
		-- feet are at block_top (= block_y + 0.5); look just below them
		local under = vector.round(vector.new(pos.x, pos.y - 0.6, pos.z))
		local node = core.get_node_or_nil(under)

		if node and notes[node.name] then
			local h = core.hash_node_position(under)
			local state = active[name]
			if not state or state.hash ~= h then
				-- stepped onto a (different) block: cut the old notes, play the new
				stop_player(name)
				active[name] = {hash = h, handles = play_stack(under, name)}
			end
		else
			-- not on a note block (walked off or jumped): stop immediately.
			-- Landing on a block again plays it again.
			stop_player(name)
		end
	end
end)

core.register_on_leaveplayer(function(player)
	stop_player(player:get_player_name())
end)

core.register_on_dieplayer(function(player)
	stop_player(player:get_player_name())
end)

----------------------------------------------------------------------
-- Convenience command: /notes <octave 1-8> gives the 12 blocks of an octave
-- (octave 8 only has C8).
----------------------------------------------------------------------

core.register_chatcommand("notes", {
	params = "<octave 1-8>",
	description = "Give yourself the music blocks of one octave",
	privs = {give = true},
	func = function(name, param)
		local octave = tonumber(param)
		if not octave or octave < 1 or octave > 8 or octave % 1 ~= 0 then
			return false, "Usage: /notes <octave 1-8>"
		end
		local player = core.get_player_by_name(name)
		if not player then return false, "Player not found" end
		local inv = player:get_inventory()
		local count = 0
		for i = 1, 12 do
			local n = octave * 12 + (i - 1)
			if n <= LAST_NOTE then
				inv:add_item("main", modname .. ":" .. NOTE_FILES[i] .. octave)
				count = count + 1
			end
		end
		return true, ("Gave %d music blocks for octave %d"):format(count, octave)
	end,
})
