-- rigeda plugin "switchcap": the AC response of a switched capacitor circuit drawn with the switchcap library
-- (../library), computed by switchcap (../../src/switchcap.lua) from the charges, phase by phase: no SPICE run.
--
-- The schematic becomes switchcap's circuit:
--   * for each clock phase p, the switches closed in p join their nets into one node; each capacitor's two pins give
--     its two nodes in that phase (switchcap's states)
--   * the ground net (a GND part or a net named 0) is held at 0, the input (VIN's + pin) is driven, and each op-amp's
--     - input is a virtual ground held by its output at the voltage of its + input (switchcap's nodeV: return 0 or
--     the input, "<output node>"). The op-amp is always in negative feedback
--   * a phase whose switches join an op-amp's output to its own - input (a reset switch) holds that node at the
--     voltage of its + input: the node is ground (G), or the input when + goes to the input
-- Tools > Switched capacitor AC (switchcap) runs switchcap's freqResp with the SCAC part's settings (output net, clock,
-- sweep) and sends the response as an AC plot (simulationDone): the waveform viewer shows it in dB on a log axis.
--
-- Settings: library (the name of the switchcap library in projects; default "switchcap").
-- Plugin functions (rigeda.plugins.get("switchcap")):
--   circuit([sch])     switchcap's states, nodeV and {input=, output=, phases=, settings=}, or nil and the problems
--   analyse([sch])     runs the AC analysis: the results (as the ngspice plugin's: plots, plot(kind), Plot:get) or nil
--                      and the problems
--   value(text)        a number from a value: 1p, 0.5p, 100f, 2e-12, 1meg
local pluginName,folder = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Switched capacitor AC analysis with switchcap: Bode plots from the charges, phase by phase",
	requires = {},
}

local R
local settings = {}

-- switchcap itself, next to this folder (../../src)
local function switchcap()
	local src = (folder or "."):gsub("[/\\]rigeda[/\\]plugin$","").."/src/?.lua"
	if not package.path:find(src,1,true) then
		package.path = src..";"..package.path
	end
	return require("switchcap")
end

local SUFFIX = {f = 1e-15,p = 1e-12,n = 1e-9,u = 1e-6,m = 1e-3,k = 1e3,meg = 1e6,g = 1e9,t = 1e12}

function P.value(text)
	text = tostring(text or ""):lower():gsub("%s","")
	local num,rest = text:match("^([%d%.%+%-e]+)(%a*)")
	local v = tonumber(num)
	if not v then
		-- a number then letters: 1e-12 reads whole; 2p reads 2 and p
		num,rest = text:match("^([%d%.]+)(%a*)")
		v = tonumber(num)
	end
	if not v then return nil end
	rest = rest or ""
	local mul = SUFFIX[rest:sub(1,3)] or SUFFIX[rest:sub(1,1)] or 1
	if rest:sub(1,3) == "meg" then mul = 1e6 end
	return v*mul
end

------------------------------------------------------------------------------------------------------------------------
-- The schematic to switchcap's circuit

local function phasesOf(text)
	local out = {}
	for n in tostring(text or ""):gmatch("%d+") do out[#out + 1] = tonumber(n) end
	return out
end

function P.circuit(sch)
	sch = sch or R.schematic()
	if not sch then return nil,{"No schematic is open"} end
	local libName = settings.library or "switchcap"
	local problems = {}
	local function problem(s) problems[#problems + 1] = s end
	-- the net of each pin
	local netOf,grounds = {},{}
	for _,n in ipairs(sch:nets()) do
		local name = n:name()
		for _,p in ipairs(n.ports) do netOf[p.id] = name end
		if name == "0" or name:upper() == "GND" then grounds[name] = true end
	end
	local function pinNet(inst,port)
		local p = inst:port(port)
		return p and netOf[p.id]
	end
	local caps,switches,opamps,input,scac = {},{},{},nil,nil
	for _,inst in ipairs(sch:instances()) do
		local ref = inst.ref or inst.id
		if inst.lib ~= libName then
			problem(ref.." is not a part of the "..libName.." library: left out")
		elseif inst.comp == "C" then
			local v = P.value(inst.properties.VALUE)
			if not v or v <= 0 then problem(ref..": no capacitance ("..tostring(inst.properties.VALUE)..")") end
			caps[#caps + 1] = {name = ref,a = pinNet(inst,"1"),b = pinNet(inst,"2"),val = v or 0,
				ic = P.value(inst.properties.IC)}
		elseif inst.comp == "SW" then
			local ph = phasesOf(inst.properties.PHASE)
			if #ph == 0 then problem(ref..": no clock phase (PHASE)") end
			switches[#switches + 1] = {name = ref,a = pinNet(inst,"1"),b = pinNet(inst,"2"),phases = ph}
		elseif inst.comp == "OPAMP" then
			opamps[#opamps + 1] = {name = ref,minus = pinNet(inst,"N"),plus = pinNet(inst,"P"),out = pinNet(inst,"OUT")}
		elseif inst.comp == "VIN" then
			if input then problem("Several inputs (VIN): "..ref.." is left out") end
			input = input or {name = ref,node = pinNet(inst,"P"),ret = pinNet(inst,"N")}
		elseif inst.comp == "GND" then
			grounds[pinNet(inst,"G") or ""] = true
		elseif inst.comp == "SCAC" then
			scac = inst
		end
	end
	if #caps == 0 then problem("No capacitors") end
	if not input then problem("No input: place a VIN") end
	if not scac then problem("No analysis: place an SCAC (its OUT names the output net)") end
	if input and not grounds[input.ret or ""] then problem(input.name..": its - pin should go to ground") end
	local nphases = 1
	for _,s in ipairs(switches) do
		for _,p in ipairs(s.phases) do nphases = math.max(nphases,p) end
	end
	-- the nodes that keep their name in every phase: ground, the input, the op-amps' inputs and outputs. roles[net]:
	-- what the net is ({kind = "input"|"out"|"minus", op = <op-amp>, text = <for messages>})
	local forced,roles = {},{}
	local function force(net,kind,op,text)
		if net and not grounds[net] then
			forced[net] = forced[net] or text
			roles[net] = roles[net] or {}
			table.insert(roles[net],{kind = kind,op = op,text = text})
		end
	end
	if input then force(input.node,"input",nil,"input") end
	for _,o in ipairs(opamps) do
		force(o.out,"out",o,"output of "..o.name)
		force(o.minus,"minus",o,"- input of "..o.name)
		if grounds[o.plus or ""] then
			o.level = "G"
		elseif input and input.node and o.plus == input.node then
			o.level = input.node
		else
			problem(o.name..": its + input should go to ground (or to the input)")
		end
	end
	-- The name of a node that joins several of the forced nets and ground, or nil and the problem. Allowed: op-amps
	-- each with its output and its own - input (reset), all with + at the same voltage, and that voltage's net (ground
	-- or the input) when it is there: the node is held at that voltage
	local function joinedName(list,hasGround)
		local ops,parts,level,others = {},{},nil,{}
		for _,r in ipairs(list) do
			if r.op then
				ops[r.op] = ops[r.op] or {}
				ops[r.op][r.kind] = true
			else
				others[#others + 1] = r
			end
		end
		for o,k in pairs(ops) do
			if not (k.out and k.minus) or not o.level or (level and level ~= o.level) then return nil end
			level = o.level
			parts[#parts + 1] = o.name
		end
		if not level then return nil end
		if hasGround and level ~= "G" then return nil end
		for _,r in ipairs(others) do
			if not (r.kind == "input" and level ~= "G") then return nil end
		end
		return level
	end
	-- each phase: the nets joined by its closed switches, as nodes
	local states = {}
	local reset = {}	-- reset[phase][output net]: the op-amp output is in a reset node in that phase
	for ph = 1,nphases do
		local parent = {}
		local function find(x)
			parent[x] = parent[x] or x
			while parent[x] ~= x do
				parent[x] = parent[parent[x]]
				x = parent[x]
			end
			return x
		end
		for _,s in ipairs(switches) do
			for _,p in ipairs(s.phases) do
				if p == ph and s.a and s.b then
					local ra,rb = find(s.a),find(s.b)
					if ra ~= rb then parent[rb] = ra end
				end
			end
		end
		-- the name of each node: G for ground, a forced net's name, else the phase and its first net
		local members = {}
		local function collect(net)
			if net then
				local r = find(net)
				members[r] = members[r] or {}
				members[r][net] = true
			end
		end
		for _,c in ipairs(caps) do collect(c.a) collect(c.b) end
		for _,s in ipairs(switches) do collect(s.a) collect(s.b) end
		for net in pairs(forced) do collect(net) end
		local nodeName = {}
		for r,set in pairs(members) do
			local nets = {}
			for net in pairs(set) do nets[#nets + 1] = net end
			table.sort(nets)
			local name,kinds,list,hasGround = nil,{},{},false
			for _,net in ipairs(nets) do
				if grounds[net] then
					name = "G"
					hasGround = true
					kinds[#kinds + 1] = "ground"
				elseif forced[net] then
					kinds[#kinds + 1] = forced[net].." ("..net..")"
					for _,role in ipairs(roles[net]) do list[#list + 1] = role end
					if name ~= "G" then name = name or net end
				end
			end
			if #kinds > 1 then
				local joined = joinedName(list,hasGround)
				if joined then
					name = joined
					reset[ph] = reset[ph] or {}
					for _,role in ipairs(list) do
						if role.kind == "out" then reset[ph][role.op.out] = true end
					end
				else
					problem("Phase "..ph.." joins "..table.concat(kinds,", ")..
						": they would hold different voltages (an op-amp's output may only be joined to its own - input)")
				end
			end
			nodeName[r] = name or ("p"..ph..":"..nets[1])
		end
		local state = {}
		for _,c in ipairs(caps) do
			local function node(net)
				if not net then return "p"..ph..":open:"..c.name end
				return nodeName[find(net)]
			end
			state[#state + 1] = {name = c.name,n1 = node(c.a),n2 = node(c.b),val = c.val,ic = c.ic}
		end
		states[ph] = state
	end
	-- the node rules
	local nodeV = {G = function() return 0 end}
	if input and input.node then
		nodeV[input.node] = function() return 0 end
	end
	for _,o in ipairs(opamps) do
		if o.minus and o.out then
			local out,level = o.out,o.level
			if level and level ~= "G" then
				-- + on the input: the - input follows it
				nodeV[o.minus] = function(_,vnodes) return vnodes[#vnodes][level] or 0,out end
			else
				nodeV[o.minus] = function() return 0,out end
			end
			-- the output keeps the value solved for it; in a phase where it is in a reset node it is not a node
			-- itself: it is then at the reset node's voltage
			nodeV[out] = function(stateNum,vnodes)
				local v = vnodes[#vnodes]
				if reset[stateNum] and reset[stateNum][out] then
					return level and level ~= "G" and v[level] or 0
				end
				return v[out]
			end
		else
			problem(o.name..": its - input and output must be connected")
		end
	end
	local p = scac and scac.properties or {}
	local cfg = {
		out = p.OUT ~= "" and p.OUT or "out",
		fs = P.value(p.FS),
		fstart = tonumber(p.FSTART) or 0.001,
		fstop = tonumber(p.FSTOP) or 0.5,
		ppd = tonumber(p.PPD) or 20,
		nsettle = tonumber(p.NSETTLE) or 1000,
	}
	if not forced[cfg.out] then
		local seen
		for _,c in ipairs(caps) do if c.a == cfg.out or c.b == cfg.out then seen = true end end
		if not seen then problem("The output net "..cfg.out.." is on no capacitor or op-amp") end
	end
	if #problems > 0 then return nil,problems end
	return states,nodeV,{input = input.node,output = cfg.out,phases = nphases,settings = cfg}
end

------------------------------------------------------------------------------------------------------------------------
-- The analysis

local Plot = {}
Plot.__index = Plot
function Plot:get(name)
	name = tostring(name):lower()
	for _,try in ipairs{name,"v("..name..")"} do
		for i,v in ipairs(self.vars) do
			if v.name:lower() == try then return self.values[i],self.values[1] end
		end
	end
end
function Plot:names()
	local out = {}
	for _,v in ipairs(self.vars) do out[#out + 1] = v.name end
	return out
end

local Results = {}
Results.__index = Results
function Results:plot(kind)
	for i = #self.plots,1,-1 do
		if not kind or self.plots[i].kind == kind then return self.plots[i] end
	end
end

function P.analyse(sch)
	sch = sch or R.schematic()
	local states,nodeV,info = P.circuit(sch)
	if not states then return nil,nodeV end
	local sc = switchcap()
	local c = info.settings
	local ok,mag,phase = pcall(sc.freqResp,states,nodeV,info.input,info.output,c.nsettle,c.fstart,c.fstop,c.ppd,1,nil,
		{simMode = 1})
	if not ok then return nil,{"switchcap: "..tostring(mag)} end
	if not mag then return nil,{"switchcap: "..tostring(phase)} end
	local f,v = {},{}
	for i = 1,#mag do
		local k,m,deg = mag[i][1],mag[i][2],phase[i][2]
		f[i] = c.fs and k*c.fs or k
		v[i] = {m*math.cos(math.rad(deg)),m*math.sin(math.rad(deg))}
	end
	local plot = setmetatable({kind = "ac",complex = true,points = #f,
		name = "Switched capacitor AC"..(c.fs and "" or " (frequency as f/fs)"),
		vars = {{name = "frequency",type = "frequency"},{name = "v("..info.output..")",type = "voltage"}},
		values = {f,v}},Plot)
	local res = setmetatable({plots = {plot},problems = {},circuit = {states = states,info = info}},Results)
	P.last = res
	R.events.emit("simulationDone",sch,res)
	return res
end

function P.init(rigeda,s)
	R = rigeda
	settings = s or {}
	R.gui.addMenu("&Tools","Switched capacitor &AC (switchcap)",function()
		local res,problems = P.analyse()
		for i,p in ipairs(problems or {}) do
			if i > 20 then break end
			R.report("warning",p)
		end
		if res then
			local pl = res.plots[1]
			R.report("info","Switched capacitor AC: "..pl.points.." frequencies, "..res.circuit.info.phases..
				" phases ("..pluginName..")")
		end
	end)
end

return P
