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
-- Tools > Switched capacitor > Simulate runs the analyses the schematic's analysis parts ask for, in the
-- background, and sends their results together (simulationDone):
--   * an SCAC part: switchcap's freqResp with its settings (output net, clock, sweep, the phase the output is read
--     in): an AC plot, which the waveform viewer shows in dB on a log axis
--   * an SCTRAN part: switchcap's sim with its settings (clock, clock periods, nets) and the input waveform of VIN's
--     TRAN: a transient plot of the nets' voltages, one value per clock phase held through the phase (the voltages
--     of a switched capacitor circuit are steps); with its PHASE, one value per clock period: that phase's
--
-- Settings: library (the name of the switchcap library in projects; default "switchcap").
-- Plugin functions (rigeda.plugins.get("switchcap")):
--   circuit([sch][, kind])  switchcap's states, nodeV and {input=, output=, phases=, settings=, netNode=, wave=}, or
--                      nil and the problems. kind: "ac" (default: needs an SCAC) or "tran" (needs an SCTRAN).
--                      netNode[phase][net]: the node of a net in a phase; wave: VIN's TRAN text
--   analyse([sch])     runs the AC analysis: the results (as the ngspice plugin's: plots, plot(kind), Plot:get) or nil
--                      and the problems
--   transient([sch])   runs the transient analysis: the results (a "tran" plot) or nil and the problems
--   simulate([sch])    runs every analysis the schematic has (SCAC, SCTRAN): the results (one plot each), or nil
--                      and the problems
--   kinds([sch])       the analyses the schematic asks for: {"ac", "tran"}, one, or none
--   start([kind][, sch][, onDone])  runs in the background (rigeda.jobs: the window stays live, the status bar shows
--                      the progress, Tools > Stop background jobs ends it) the analysis kind ("ac" or "tran"), or
--                      without kind every analysis the schematic has: the job, or nil and the problems.
--                      onDone(results) or onDone(nil, problems). Tools > Switched capacitor > Simulate uses it
--   describe([sch][, kind])  the plain data of an analysis (core.lua's desc), or nil and the problems
--   waveform(text)     the function of time of a TRAN text (SPICE form or Lua expression), or nil and the problem
-- The computing part is core.lua (no rigeda: it runs in the background thread too).
--   value(text)        a number from a value: 1p, 0.5p, 100f, 2e-12, 1meg
local pluginName,folder = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Switched capacitor: AC response and transient of switched capacitor circuits with switchcap, from "..
		"the charges, phase by phase",
	menuTitle = "Switched capacitor",
	requires = {},
}

local R
local settings = {}

-- switchcap itself, next to this folder (../../src): core.lua loads it from there
local SRC = (folder or "."):gsub("[/\\]rigeda[/\\]plugin$","").."/src/?.lua"

-- the computing part (plain data in and out: it runs in background threads too)
local core = dofile((folder or ".").."/core.lua")
P.value = core.value
P.waveform = core.waveform

------------------------------------------------------------------------------------------------------------------------
-- The schematic to switchcap's circuit

local function phasesOf(text)
	local out = {}
	for n in tostring(text or ""):gmatch("%d+") do out[#out + 1] = tonumber(n) end
	return out
end

function P.circuit(sch,kind)
	kind = kind or "ac"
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
	local caps,switches,opamps,input,scac,sctran = {},{},{},nil,nil,nil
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
			input = input or {name = ref,node = pinNet(inst,"P"),ret = pinNet(inst,"N"),wave = inst.properties.TRAN}
		elseif inst.comp == "GND" then
			grounds[pinNet(inst,"G") or ""] = true
		elseif inst.comp == "SCAC" then
			scac = inst
		elseif inst.comp == "SCTRAN" then
			sctran = inst
		end
	end
	if #caps == 0 then problem("No capacitors") end
	if not input then problem("No input: place a VIN") end
	if kind == "ac" and not scac then problem("No analysis: place an SCAC (its OUT names the output net)") end
	if kind == "tran" and not sctran then problem("No transient analysis: place an SCTRAN") end
	if input and not grounds[input.ret or ""] then problem(input.name..": its - pin should go to ground") end
	local nphases = 1
	for _,s in ipairs(switches) do
		for _,p in ipairs(s.phases) do nphases = math.max(nphases,p) end
	end
	-- the nodes that keep their name in every phase: ground, the input, the op-amps' inputs and outputs. roles[net]:
	-- what the net is ({kind = "input"|"out"|"minus", op = <op-amp>, text = <for messages>})
	local forced,roles = {},{}
	local function force(net,role,op,text)
		if net and not grounds[net] then
			forced[net] = forced[net] or text
			roles[net] = roles[net] or {}
			table.insert(roles[net],{kind = role,op = op,text = text})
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
	local netNode = {}	-- netNode[phase][net]: its node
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
		netNode[ph] = {}
		for r,set in pairs(members) do
			for net in pairs(set) do netNode[ph][net] = nodeName[r] end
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
	-- the node rules (plain data: core.nodeV makes switchcap's nodeV of them)
	local rules = {{node = "G",kind = "const",value = 0}}
	if input and input.node then
		rules[#rules + 1] = {node = input.node,kind = "input"}
	end
	for _,o in ipairs(opamps) do
		if o.minus and o.out then
			rules[#rules + 1] = {node = o.minus,kind = "vg",out = o.out,level = o.level}
			local rs = {}
			for ph,outs in pairs(reset) do
				if outs[o.out] then rs[ph] = true end
			end
			rules[#rules + 1] = {node = o.out,kind = "out",out = o.out,level = o.level,reset = rs}
		else
			problem(o.name..": its - input and output must be connected")
		end
	end
	local nodeV = core.nodeV(rules)
	local p = scac and scac.properties or {}
	local cfg = {
		out = p.OUT ~= "" and p.OUT or "out",
		fs = P.value(p.FS),
		fstart = tonumber(p.FSTART) or 0.001,
		fstop = tonumber(p.FSTOP) or 0.5,
		ppd = tonumber(p.PPD) or 20,
		nsettle = tonumber(p.NSETTLE) or 1000,
		freqs = {},
		phase = tonumber(p.PHASE) or 1,
	}
	if kind == "ac" and (cfg.phase ~= math.floor(cfg.phase) or cfg.phase < 1 or cfg.phase > nphases) then
		problem("SCAC: PHASE "..tostring(p.PHASE).." should be a clock phase, 1 to "..nphases)
	end
	for v in tostring(p.FREQS or ""):gmatch("[^,%s]+") do
		local k = tonumber(v)
		if k and k > 0 and k <= 0.5 then
			cfg.freqs[#cfg.freqs + 1] = k
		else
			problem("SCAC: FREQS "..v.." should be an f/fs above 0 and 0.5 at most")
		end
	end
	if kind == "ac" and not forced[cfg.out] then
		local seen
		for _,c in ipairs(caps) do if c.a == cfg.out or c.b == cfg.out then seen = true end end
		if not seen then problem("The output net "..cfg.out.." is on no capacitor or op-amp") end
	end
	if kind == "tran" and sctran then
		local t = sctran.properties
		cfg = {fs = P.value(t.FS),periods = tonumber(t.PERIODS) or 100,nets = {},phase = tonumber(t.PHASE)}
		if cfg.periods < 1 then problem("SCTRAN: PERIODS should be 1 or more") end
		if tostring(t.PHASE or ""):match("%S") and (not cfg.phase or cfg.phase ~= math.floor(cfg.phase) or
				cfg.phase < 1 or cfg.phase > nphases) then
			problem("SCTRAN: PHASE "..tostring(t.PHASE).." should be empty or a clock phase, 1 to "..nphases)
		end
		for n in tostring(t.NETS or ""):gmatch("[^,%s]+") do
			local known
			for ph = 1,nphases do if netNode[ph] and netNode[ph][n] then known = true end end
			if known or grounds[n] then
				cfg.nets[#cfg.nets + 1] = n
			else
				problem("SCTRAN: the net "..n.." is on no capacitor, switch or op-amp")
			end
		end
	end
	if #problems > 0 then return nil,problems end
	return states,nodeV,{input = input.node,output = cfg.out,phases = nphases,settings = cfg,netNode = netNode,
		grounds = grounds,wave = input.wave,rules = rules}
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

-- The plain data of an analysis (core.lua's desc), or nil and the problems
function P.describe(sch,kind)
	kind = kind or "ac"
	local states,nodeV,info = P.circuit(sch,kind)
	if not states then return nil,nodeV end
	if kind == "tran" then
		local ok,msg = core.waveform(info.wave)
		if not ok then return nil,{"VIN TRAN: "..msg} end
	end
	return {kind = kind,src = SRC,states = states,rules = info.rules,input = info.input,output = info.output,
		settings = info.settings,netNode = info.netNode,grounds = info.grounds,wave = info.wave},info
end

-- The analyses the schematic asks for: "ac" for an SCAC part, "tran" for an SCTRAN part
function P.kinds(sch)
	sch = sch or R.schematic()
	local libName = settings.library or "switchcap"
	local has = {}
	for _,inst in ipairs(sch and sch:instances() or {}) do
		if inst.lib == libName then
			if inst.comp == "SCAC" then has.ac = true end
			if inst.comp == "SCTRAN" then has.tran = true end
		end
	end
	local out = {}
	if has.ac then out[#out + 1] = "ac" end
	if has.tran then out[#out + 1] = "tran" end
	return out
end

-- The descs of the analyses (kind, or all the schematic has), the infos, or nil and the problems
local function describeAll(sch,kind)
	local kinds = kind and {kind} or P.kinds(sch)
	if #kinds == 0 then
		return nil,{"No analysis: place an SCAC (AC) or an SCTRAN (transient) part of the switchcap library"}
	end
	local descs,infos = {},{}
	for _,k in ipairs(kinds) do
		local d,info = P.describe(sch,k)
		if not d then return nil,info end
		descs[#descs + 1],infos[#infos + 1] = d,info
	end
	return descs,infos
end

-- A plot of core's output
local function plotOf(desc,out)
	local c = desc.settings
	if desc.kind == "tran" then
		local vars,values = {{name = "time",type = "time"}},{out.time}
		for j,net in ipairs(out.nets) do
			vars[#vars + 1] = {name = "v("..net..")",type = "voltage"}
			values[#values + 1] = out.columns[j]
		end
		return setmetatable({kind = "tran",points = #out.time,
			name = "Switched capacitor transient"..(c.fs and "" or " (time in clock periods)"),
			vars = vars,values = values},Plot)
	end
	return setmetatable({kind = "ac",complex = true,points = #out.f,
		name = "Switched capacitor AC"..(c.fs and "" or " (frequency as f/fs)"),
		vars = {{name = "frequency",type = "frequency"},{name = "v("..desc.output..")",type = "voltage"}},
		values = {out.f,out.v}},Plot)
end

-- The results of core's outputs (one per desc); sends simulationDone
local function results(sch,descs,infos,outs)
	local plots = {}
	for i,d in ipairs(descs) do plots[i] = plotOf(d,outs[i]) end
	local res = setmetatable({plots = plots,problems = {},circuit = {states = descs[1].states,info = infos[1]}},
		Results)
	P.last = res
	R.events.emit("simulationDone",sch,res)
	return res
end

local function runNow(sch,kind)
	sch = sch or R.schematic()
	local descs,infos = describeAll(sch,kind)
	if not descs then return nil,infos end
	local outs = {}
	for i,d in ipairs(descs) do
		local ok,out,msg = pcall(core.run,d)
		if not ok then return nil,{"switchcap: "..tostring(out)} end
		if not out then return nil,{msg} end
		outs[i] = out
	end
	return results(sch,descs,infos,outs)
end

function P.analyse(sch)
	return runNow(sch,"ac")
end

function P.transient(sch)
	return runNow(sch,"tran")
end

function P.simulate(sch)
	return runNow(sch)
end

-- The body of the background job: loads core.lua in the thread and runs the analyses
local JOB = [[
local progress,corefile,descs = ...
local core = dofile(corefile)
local outs = {}
for i,desc in ipairs(descs) do
	local name = desc.kind == "tran" and "transient" or "AC"
	local out,msg = core.run(desc,function(text) progress(name..": "..text) end)
	if not out then error(msg,0) end
	outs[i] = out
end
return outs
]]

function P.start(kind,sch,onDone)
	sch = sch or R.schematic()
	local descs,infos = describeAll(sch,kind)
	if not descs then
		if onDone then onDone(nil,infos) end
		return nil,infos
	end
	local job,msg = R.jobs.start{name = "switchcap",key = "switchcap",body = JOB,args = {folder.."/core.lua",descs},
		onDone = function(j,ok,outs)
			if not onDone then return end
			if j.state == "stopped" then
				onDone(nil,{"The simulation was stopped",stopped = true})
			elseif not ok then
				onDone(nil,{"switchcap: "..tostring(outs)})
			else
				onDone(results(sch,descs,infos,outs))
			end
		end}
	if not job then
		if onDone then onDone(nil,{msg}) end
		return nil,{msg}
	end
	return job
end

local function report(res,problems)
	if problems and problems.stopped then return end		-- the status bar says it
	for i,p in ipairs(problems or {}) do
		if i > 20 then break end
		R.report("warning",p)
	end
	if res then
		local parts = {}
		for _,pl in ipairs(res.plots) do
			if pl.kind == "tran" then
				parts[#parts + 1] = "transient ("..(#pl.vars - 1).." nets)"
			else
				parts[#parts + 1] = "AC ("..pl.points.." frequencies)"
			end
		end
		R.report("info","Switched capacitor: "..table.concat(parts,", ")..", "..res.circuit.info.phases..
			" phases ("..pluginName..")")
	end
end

-- The plugin's start: rigeda calls it when the plugin loads, with its settings. Adds Tools > Switched capacitor >
-- Simulate
function P.init(rigeda,s)
	R = rigeda
	settings = s or {}
	R.gui.addMenu("&Tools","&Simulate",function()
		P.start(nil,nil,report)
	end)
end

return P
