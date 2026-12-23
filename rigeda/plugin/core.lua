-- The switchcap plugin's computing part: no rigeda, no GUI, only plain data in and out, so that it runs in a
-- background thread (rigeda.jobs) as well as in the plugin.
--
--   core.value(text)                  a number from a value: 1p, 0.5p, 100f, 2e-12, 1meg
--   core.waveform(text)               the function of time of a TRAN text, or nil and the problem
--   core.nodeV(rules, input)          switchcap's nodeV from the rules (plain data, see below); input(state, vnodes,
--                                     period) is the input node's function (default 0)
--   core.ac(desc[, progress])         the AC response: {f = {...}, v = {{re, im}, ...}} or nil and the problem
--   core.tran(desc[, progress])       the transient: {time = {...}, nets = {...}, columns = {{...}, ...}} or nil
--                                     and the problem
--   core.run(desc[, progress])        core.ac or core.tran by desc.kind ("ac" or "tran")
-- desc (from the plugin's circuit): {kind =, src = <switchcap's package path, ../../src/?.lua>, states =, rules =,
--   input = <the input node>, output =, settings = {...}, netNode =, grounds =, wave = <VIN's TRAN>}
-- rules: {node = <name>, kind = "const", value = v} | {node =, kind = "input"} | {node = <- input>, kind = "vg",
--   out = <output node>, level = "G" or the input node} | {node = <output>, kind = "out", level =,
--   reset = {[phase] = true}}
-- progress(text) is called now and then (a job's progress function: it ends a stopped job)

local core = {}

local function switchcap(src)
	if src and not package.path:find(src,1,true) then
		package.path = src..";"..package.path
	end
	return require("switchcap")
end

local SUFFIX = {f = 1e-15,p = 1e-12,n = 1e-9,u = 1e-6,m = 1e-3,k = 1e3,meg = 1e6,g = 1e9,t = 1e12}

function core.value(text)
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
-- Waveforms

-- The arguments of a SPICE form: numbers with suffixes, separated by spaces or commas
local function args(text)
	local out = {}
	for a in text:gmatch("[^%s,]+") do
		local v = core.value(a)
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

-- The function of time t (and n, the clock period, and fs) of a TRAN text, or nil and the problem. Empty: a 1 V step
-- at t = 0. A value, SIN, PULSE, PWL, EXP, or a Lua expression of t with the math functions (sin, pi ...)
function core.waveform(text)
	text = tostring(text or ""):match("^%s*(.-)%s*$")
	if text == "" then return function() return 1 end end
	if text:lower():match("^[%d%.%+%-e]+%a*$") and core.value(text) then
		local v = core.value(text)
		return function() return v end
	end
	local name,inner = text:match("^(%a+)%s*%((.*)%)$")
	if name and SPICE[name:upper()] then
		local a,msg = args(inner)
		if not a then return nil,name:upper()..": "..msg end
		return SPICE[name:upper()](a)
	end
	-- a Lua expression of t
	local env = {}
	for k,v in pairs(math) do env[k] = v end
	env.math = math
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

------------------------------------------------------------------------------------------------------------------------
-- The node rules

function core.nodeV(rules,input)
	local nodeV = {}
	for _,r in ipairs(rules) do
		local out,level = r.out,r.level
		if r.kind == "const" then
			local v = r.value or 0
			nodeV[r.node] = function() return v end
		elseif r.kind == "input" then
			nodeV[r.node] = input or function() return 0 end
		elseif r.kind == "vg" then
			if level and level ~= "G" then
				-- + on the input: the - input follows it
				nodeV[r.node] = function(_,vnodes) return vnodes[#vnodes][level] or 0,out end
			else
				nodeV[r.node] = function() return 0,out end
			end
		elseif r.kind == "out" then
			-- the output keeps the value solved for it; in a phase where it is in a reset node it is not a node
			-- itself: it is then at the reset node's voltage
			local reset = r.reset or {}
			nodeV[r.node] = function(stateNum,vnodes)
				local v = vnodes[#vnodes]
				if reset[stateNum] then
					return level and level ~= "G" and v[level] or 0
				end
				return v[out]
			end
		end
	end
	return nodeV
end

------------------------------------------------------------------------------------------------------------------------
-- The analyses

function core.ac(desc,progress)
	local sc = switchcap(desc.src)
	local c = desc.settings
	local nodeV = core.nodeV(desc.rules)
	local count = 0
	local function status(text)
		local k = tostring(text):match("^Simulate for k=([%d%.eE%-%+]+)")
		if k and progress then
			count = count + 1
			k = tonumber(k)
			progress("point "..count..", f/fs = "..string.format("%.4g",k))
		end
	end
	-- the output net's node in each phase: a net that is not an op-amp's output takes the name of the node its
	-- phase's switches join it into (p1:out ...)
	local out = {}
	for ph = 1,#desc.states do
		local node = desc.netNode and desc.netNode[ph] and desc.netNode[ph][desc.output]
		if node == nil and desc.grounds and desc.grounds[desc.output] then node = "G" end
		out[ph] = node or desc.output
	end
	-- freqResp reads the output in the state after the settling ones, then once per clock period: settle a whole
	-- number of periods and the states before c.phase, so that it reads c.phase
	local np = #desc.states
	local nsettle = c.nsettle
	local want = ((c.phase or 1) - 1) % np
	nsettle = nsettle + (want - nsettle % np) % np
	local ok,mag,phase = pcall(sc.freqResp,desc.states,nodeV,desc.input,out,nsettle,c.fstart,c.fstop,c.ppd,1,
		status,{simMode = 1,freqs = c.freqs})
	if not ok then error(mag,0) end		-- a stopped job goes on as an error
	if not mag then return nil,"switchcap: "..tostring(phase) end
	local f,v = {},{}
	for i = 1,#mag do
		local k,m,deg = mag[i][1],mag[i][2],phase[i][2]
		f[i] = c.fs and k*c.fs or k
		v[i] = {m*math.cos(math.rad(deg)),m*math.sin(math.rad(deg))}
	end
	return {f = f,v = v}
end

function core.tran(desc,progress)
	local wave,msg = core.waveform(desc.wave)
	if not wave then return nil,"VIN TRAN: "..msg end
	local sc = switchcap(desc.src)
	local c = desc.settings
	local np = #desc.states
	local fs = c.fs or 1
	-- the input: time t of clock state i (simMode 1: period = (i + np - 1)/np, the first state at t = 0)
	local nodeV = core.nodeV(desc.rules,function(_,_,period)
		return wave((period - 1)/fs,period - 1,c.fs)
	end)
	local total = c.periods*np
	local hookNum = math.max(np,math.floor(total/200/np)*np)
	local function hook(_,i)
		if progress then progress("period "..math.floor(i/np).." of "..c.periods) end
		return true
	end
	local ok,vcomps,vnodes = pcall(sc.sim,desc.states,nodeV,total,{simMode = 1,hookNum = hookNum},hook)
	if not ok then error(vcomps,0) end
	if not vcomps then return nil,"switchcap: "..tostring(vnodes) end
	-- the nets: the ones asked, else every net with a node (ground left out), the input first
	local nets = {}
	for _,n in ipairs(c.nets or {}) do nets[#nets + 1] = n end
	if #nets == 0 then
		local seen = {}
		for ph = 1,np do
			for net in pairs(desc.netNode[ph] or {}) do
				if not seen[net] and not desc.grounds[net] then
					seen[net] = true
					nets[#nets + 1] = net
				end
			end
		end
		table.sort(nets,function(a,b)
			if a == desc.input or b == desc.input then return a == desc.input and b ~= desc.input end
			return a < b
		end)
	end
	-- each clock state's value held through the state: two points per state (its start and its end). With
	-- c.phase, only that phase's: held from its start for a whole clock period
	local dt = 1/(np*fs)
	local time,columns,last = {},{},{}
	for j = 1,#nets do columns[j] = {} end
	for i = 1,#vnodes do
		local t0 = (i - 1)*dt
		local ph = (i - 1) % np + 1
		local keep = not c.phase or ph == c.phase
		if keep then
			time[#time + 1] = t0
			time[#time + 1] = t0 + (c.phase and np or 1)*dt
		end
		for j,net in ipairs(nets) do
			local node = desc.netNode[ph] and desc.netNode[ph][net]
			local v = node and vnodes[i][node]
			if v == nil and desc.grounds[net] then v = 0 end
			if v == nil then v = last[j] or 0 end	-- a net on no capacitor in this phase: its last value
			last[j] = v
			if keep then
				local col = columns[j]
				col[#col + 1] = v
				col[#col + 1] = v
			end
		end
	end
	return {time = time,nets = nets,columns = columns}
end

function core.run(desc,progress)
	if desc.kind == "tran" then
		return core.tran(desc,progress)
	end
	return core.ac(desc,progress)
end

return core
