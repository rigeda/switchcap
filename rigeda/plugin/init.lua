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
-- Tools > Switched capacitor transient (switchcap) runs switchcap's sim with the SCTRAN part's settings (clock, clock
-- periods, nets) and the input waveform of VIN's TRAN, and sends the voltages of the nets as a transient plot: one
-- value per clock phase, held through the phase (the voltages of a switched capacitor circuit are steps).
--
-- Settings: library (the name of the switchcap library in projects; default "switchcap").
-- Plugin functions (rigeda.plugins.get("switchcap")):
--   circuit([sch][, kind])  switchcap's states, nodeV and {input=, output=, phases=, settings=, netNode=, wave=}, or
--                      nil and the problems. kind: "ac" (default: needs an SCAC) or "tran" (needs an SCTRAN).
--                      netNode[phase][net]: the node of a net in a phase; wave: VIN's TRAN text
--   analyse([sch])     runs the AC analysis: the results (as the ngspice plugin's: plots, plot(kind), Plot:get) or nil
--                      and the problems
--   transient([sch])   runs the transient analysis: the results (a "tran" plot) or nil and the problems
--   waveform(text)     the function of time of a TRAN text (SPICE form or Lua expression), or nil and the problem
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
	if kind == "ac" and not forced[cfg.out] then
		local seen
		for _,c in ipairs(caps) do if c.a == cfg.out or c.b == cfg.out then seen = true end end
		if not seen then problem("The output net "..cfg.out.." is on no capacitor or op-amp") end
	end
	if kind == "tran" and sctran then
		local t = sctran.properties
		cfg = {fs = P.value(t.FS),periods = tonumber(t.PERIODS) or 100,nets = {}}
		if cfg.periods < 1 then problem("SCTRAN: PERIODS should be 1 or more") end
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
		grounds = grounds,wave = input.wave}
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

------------------------------------------------------------------------------------------------------------------------
-- The transient

-- The arguments of a SPICE form: numbers with suffixes, separated by spaces or commas
local function args(text)
	local out = {}
	for a in text:gmatch("[^%s,]+") do
		local v = P.value(a)
		if not v or not a:lower():match("^[%d%.%+%-e]+%a*$") then return nil,"not a number: "..a end
		out[#out + 1] = v
	end
	return out
end

local SPICE = {}
function SPICE.SIN(a)	-- VO VA FREQ TD THETA PHASE
	local vo,va,f,td,theta,ph = a[1] or 0,a[2] or 0,a[3] or 0,a[4] or 0,a[5] or 0,a[6] or 0
	return function(t)
		if t < td then return vo + va*math.sin(math.rad(ph)) end
		return vo + va*math.exp(-(t - td)*theta)*math.sin(2*math.pi*f*(t - td) + math.rad(ph))
	end
end
function SPICE.PULSE(a)	-- V1 V2 TD TR TF PW PER
	local v1,v2,td,tr,tf,pw,per = a[1] or 0,a[2] or 0,a[3] or 0,a[4] or 0,a[5] or 0,a[6],a[7]
	return function(t)
		if t < td then return v1 end
		local x = t - td
		if per and per > 0 then x = x % per end
		if x < tr then return v1 + (v2 - v1)*x/tr end
		x = x - tr
		if not pw or x < pw then return v2 end
		x = x - pw
		if x < tf then return v2 + (v1 - v2)*x/tf end
		return v1
	end
end
function SPICE.PWL(a)	-- T1 V1 T2 V2 ...
	if #a < 2 or #a % 2 ~= 0 then return nil,"PWL needs pairs of time and value" end
	return function(t)
		if t <= a[1] then return a[2] end
		for i = 3,#a,2 do
			if t <= a[i] then
				local t0,v0,t1,v1 = a[i-2],a[i-1],a[i],a[i+1]
				return t1 > t0 and v0 + (v1 - v0)*(t - t0)/(t1 - t0) or v1
			end
		end
		return a[#a]
	end
end
function SPICE.EXP(a)	-- V1 V2 TD1 TAU1 TD2 TAU2
	local v1,v2,td1,tau1,td2,tau2 = a[1] or 0,a[2] or 0,a[3] or 0,a[4] or 1,a[5],a[6] or 1
	return function(t)
		if t < td1 then return v1 end
		local v = v1 + (v2 - v1)*(1 - math.exp(-(t - td1)/tau1))
		if td2 and t >= td2 then v = v + (v1 - v2)*(1 - math.exp(-(t - td2)/tau2)) end
		return v
	end
end

-- The environment of a Lua expression: the math functions without math., pi, and t (and n, fs) set per call
local function exprEnv()
	local env = {}
	for k,v in pairs(math) do env[k] = v end
	env.math = math
	return env
end

-- The function of time t of a TRAN text, or nil and the problem. Empty: a 1 V step at t = 0
function P.waveform(text)
	text = tostring(text or ""):match("^%s*(.-)%s*$")
	if text == "" then return function() return 1 end end
	if text:lower():match("^[%d%.%+%-e]+%a*$") and P.value(text) then
		local v = P.value(text)
		return function() return v end
	end
	local name,inner = text:match("^(%a+)%s*%((.*)%)$")
	if name and SPICE[name:upper()] then
		local a,msg = args(inner)
		if not a then return nil,name:upper()..": "..msg end
		return SPICE[name:upper()](a)
	end
	-- a Lua expression of t
	local env = exprEnv()
	local fn,msg = load("return "..text,"=TRAN","t",env)
	if not fn then return nil,"not a SPICE form (a value, SIN, PULSE, PWL, EXP) nor a Lua expression: "..tostring(msg) end
	local function w(t,n,fs)
		env.t,env.n,env.fs = t,n,fs
		local v = fn()
		if type(v) ~= "number" then error("the expression gives "..type(v)..", not a number",0) end
		return v
	end
	local ok,res = pcall(w,0,0,1)
	if not ok then return nil,"the expression at t = 0: "..tostring(res) end
	return w
end

function P.transient(sch)
	sch = sch or R.schematic()
	local states,nodeV,info = P.circuit(sch,"tran")
	if not states then return nil,nodeV end
	local wave,msg = P.waveform(info.wave)
	if not wave then return nil,{"VIN TRAN: "..msg} end
	local sc = switchcap()
	local c = info.settings
	local np = #states
	local fs = c.fs or 1
	-- the input: time t of clock state i (simMode 1: period = (i + np - 1)/np, the first state at t = 0)
	nodeV[info.input] = function(_,_,period)
		return wave((period - 1)/fs,period - 1,c.fs)
	end
	local ok,vcomps,vnodes = pcall(sc.sim,states,nodeV,c.periods*np,{simMode = 1})
	if not ok then return nil,{"switchcap: "..tostring(vcomps)} end
	if not vcomps then return nil,{"switchcap: "..tostring(vnodes)} end
	-- the nets: the ones asked, else every net with a node (ground left out), the input first
	local nets = c.nets
	if #nets == 0 then
		local seen = {}
		for ph = 1,np do
			for net in pairs(info.netNode[ph] or {}) do
				if not seen[net] and not info.grounds[net] then
					seen[net] = true
					nets[#nets + 1] = net
				end
			end
		end
		table.sort(nets,function(a,b)
			if a == info.input or b == info.input then return a == info.input and b ~= info.input end
			return a < b
		end)
	end
	-- each clock state's value held through the state: two points per state (its start and its end)
	local dt = 1/(np*fs)
	local time = {}
	local values = {time}
	local vars = {{name = "time",type = "time"}}
	for _,net in ipairs(nets) do
		vars[#vars + 1] = {name = "v("..net..")",type = "voltage"}
		values[#values + 1] = {}
	end
	local last = {}
	for i = 1,#vnodes do
		local t0 = (i - 1)*dt
		time[#time + 1] = t0
		time[#time + 1] = t0 + dt
		local ph = (i - 1) % np + 1
		for j,net in ipairs(nets) do
			local node = info.netNode[ph] and info.netNode[ph][net]
			local v = node and vnodes[i][node]
			if v == nil and info.grounds[net] then v = 0 end
			if v == nil then v = last[j] or 0 end	-- a net on no capacitor in this phase: its last value
			last[j] = v
			local col = values[j + 1]
			col[#col + 1] = v
			col[#col + 1] = v
		end
	end
	local plot = setmetatable({kind = "tran",points = #time,
		name = "Switched capacitor transient"..(c.fs and "" or " (time in clock periods)"),
		vars = vars,values = values},Plot)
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
	R.gui.addMenu("&Tools","Switched capacitor &transient (switchcap)",function()
		local res,problems = P.transient()
		for i,p in ipairs(problems or {}) do
			if i > 20 then break end
			R.report("warning",p)
		end
		if res then
			R.report("info","Switched capacitor transient: "..res.circuit.info.settings.periods.." clock periods, "..
				(#res.plots[1].vars - 1).." nets ("..pluginName..")")
		end
	end)
end

return P
