-- rigeda library "switchcap": the parts the switched capacitor analysis (switchcap) understands. rigeda runs this file
-- once, with the library and rigeda as its arguments; each component describes itself in its component.lua. The
-- components are made by ../makelib.lua; this file is not.
local lib = ...

local L = {
	name = "switchcap",
	description = "Switched capacitor circuits: capacitors, switches with clock phases, ideal op-amps, the input "..
		"and the analysis, for the switchcap plugin",
	version = "0.2",
	pinTypes = {"passive", "input", "output", "power"},
	events = {},
}

-- Ground: the net of a GND pin is the ground net 0, unless a label names it
function L.events.netsComputed(_, nets)
	for _, n in ipairs(nets) do
		if not n.properties.name then
			for _, p in ipairs(n.ports) do
				if p.instance.lib == lib.name and p.instance.comp == "GND" then
					n.properties.name = "0"
					break
				end
			end
		end
	end
end

return L
