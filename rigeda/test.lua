-- Test of the rigeda switchcap plugin and library: the biquad of test/../filter.lua's circuit drawn in a rigeda
-- schematic with the library gives the same frequency response as switchcap run on the states written by hand, and
-- follows the analytic transfer function. Headless (no window).
-- Run from this folder with Lua 5.3: lua test.lua [rigeda folder] (default: ../../rigeda)
local RIGEDA = arg and arg[1] or "../../rigeda"
package.path = RIGEDA.."/src/?.lua;"..RIGEDA.."/src/?/init.lua;../src/?.lua;"..package.path
require("submodsearcher")
package.loaded["lua-gl.guifw"] = require("lua-gl.guifw_headless")
local rigeda = require("rigeda")
rigeda.trustAsker = function() return true end
local files = rigeda.files

local passed,failed = 0,0
local function check(cond,msg)
	if cond then passed = passed + 1 else failed = failed + 1 print("FAIL "..msg) end
	return cond
end

-- the biquad of filter.lua
local K1,K4,K5,K6,C1,C2 = 0.05,0.05,0.05,1.36,2e-12,2e-12

-- a library worked on, with the switchcap library in its list
local dir = files.join(os.getenv("TEMP") or os.getenv("TMPDIR") or ".","switchcap_rigeda_test")
files.removeTree(dir)
local prj = assert(rigeda.newLibrary(dir,"sctest"))
assert(prj:addLibrary{name = "switchcap",path = files.abs("library"),pathMode = "absolute",componentMode = "linked"})
assert(prj:newSchematic("biquad"))
local sch = assert(rigeda.openSchematic("biquad"))

-- parts placed apart, their nets named by labels on their pins
local x = 0
local function part(comp,ref,props,nets)
	local inst = assert(sch:place("switchcap",comp,nil,x,0))
	x = x + 200
	if ref then inst:setRef(ref) end
	for k,v in pairs(props or {}) do inst:setProperty(k,v) end
	for port,net in pairs(nets or {}) do
		local px,py = inst:port(port):position()
		assert(sch:label(net,px,py))
	end
	return inst
end
-- a capacitor fixed between two nets
local function cap(ref,val,a,b) part("C",ref,{VALUE = string.format("%.17g",val)},{["1"] = a,["2"] = b}) end
-- a switched capacitor: each plate to a net in phase 1 and to another in phase 2
local swn = 0
local function sw(phase,a,b)
	swn = swn + 1
	part("SW","S"..swn,{PHASE = tostring(phase)},{["1"] = a,["2"] = b})
end
local function switched(ref,val,a1,a2,b1,b2)
	cap(ref,val,ref.."a",ref.."b")
	sw(1,ref.."a",a1) sw(2,ref.."a",a2)
	sw(1,ref.."b",b1) sw(2,ref.."b",b2)
end
part("VIN","V1",nil,{P = "N1",N = "0"})
part("OPAMP","U1",nil,{N = "N2",P = "0",OUT = "N3"})
part("OPAMP","U2",nil,{N = "N4",P = "0",OUT = "N5"})
switched("K1C1",K1*C1,"N1","0","N2","0")
cap("C1",C1,"N2","N3")
cap("K6C1",K6*C1,"N2","N5")
switched("K4C1",K4*C1,"N2","0","N5","0")
switched("K5C2",K5*C2,"N3","0","0","N4")
cap("C2",K6*C2,"N4","N5")
part("SCAC",nil,{OUT = "N5",FS = "",FSTART = "0.001",FSTOP = "0.5",PPD = "10",NSETTLE = "100"})

-- the plugin
local folder = files.abs("plugin")
local SC = assert(loadfile(folder.."/init.lua"))("switchcap",folder)
SC.init(rigeda,{})
check(SC.value("2p") == 2e-12 and SC.value("100f") == 1e-13 and SC.value("1e-12") == 1e-12 and
	SC.value("1meg") == 1e6,"values with suffixes")
local states,nodeV,info = SC.circuit(sch)
check(states,"the circuit: "..table.concat(type(nodeV) == "table" and nodeV[1] and nodeV or {},"; "))
if not states then
	print(passed.." passed, "..failed.." failed")
	os.exit(1)
end
check(#states == 2 and info.phases == 2,"two phases")
check(info.input == "N1" and info.output == "N5","the input and the output")
local function capIn(state,name)
	for _,c in ipairs(state) do if c.name == name then return c end end
end
local function nodes(c) local a,b = c.n1,c.n2 if a > b then a,b = b,a end return a.."-"..b end
check(nodes(capIn(states[1],"K1C1")) == "N1-N2" and nodes(capIn(states[2],"K1C1")) == "G-G",
	"K1C1: N1-N2, then grounded")
check(nodes(capIn(states[1],"K5C2")) == "G-N3" and nodes(capIn(states[2],"K5C2")) == "G-N4","K5C2: N3-G, then G-N4")
check(nodes(capIn(states[1],"C1")) == "N2-N3" and nodes(capIn(states[2],"C1")) == "N2-N3","C1 in both phases")

local events = {}
rigeda.events.subscribe("simulationDone",function(_,r) events[#events + 1] = r end,"sctest")
local res,problems = SC.analyse(sch)
check(res,"analysed: "..table.concat(problems or {},"; "))
check(events[1] == res,"simulationDone sent")
local pl = res and res:plot("ac")
local v = pl:get("N5")
check(v and #v > 20,"the response of v(N5)")

-- the same with filter.lua's states written by hand
local sc = require("switchcap")
local handStates = {
	{{name="K1C1",n1="N1",n2="N2",val=K1*C1},{name="C1",n1="N2",n2="N3",val=C1},{name="K6C1",n1="N2",n2="N5",val=K6*C1},
	 {name="K4C1",n1="N2",n2="N5",val=K4*C1},{name="K5C2",n1="N3",n2="G",val=K5*C2},{name="C2",n1="N4",n2="N5",val=K6*C2}},
	{{name="K1C1",n1="G",n2="G",val=K1*C1},{name="C1",n1="N2",n2="N3",val=C1},{name="K6C1",n1="N2",n2="N5",val=K6*C1},
	 {name="K4C1",n1="G",n2="G",val=K4*C1},{name="K5C2",n1="G",n2="N4",val=K5*C2},{name="C2",n1="N4",n2="N5",val=K6*C2}},
}
local handV = {
	N1 = function() return 0 end,
	G = function() return 0 end,
	N3 = function(_,vn) return vn[#vn].N3 end,
	N2 = function() return 0,"N3" end,
	N5 = function(_,vn) return vn[#vn].N5 end,
	N4 = function() return 0,"N5" end,
}
local mag,phase = sc.freqResp(handStates,handV,"N1","N5",100,0.001,0.5,10,1,nil,{simMode = 1})
check(#mag == #v,"as many frequencies as the hand written circuit ("..#mag.." and "..#v..")")
local worstDb,worstPh = 0,0
for i = 1,math.min(#mag,#v) do
	local m = math.sqrt(v[i][1]^2 + v[i][2]^2)
	worstDb = math.max(worstDb,math.abs(20*math.log(m,10) - 20*math.log(mag[i][2],10)))
	local d = math.abs(math.deg(math.atan(v[i][2],v[i][1])) - phase[i][2]) % 360
	worstPh = math.max(worstPh,math.min(d,360 - d))
end
check(worstDb < 0.01 and worstPh < 0.1,string.format("the same response as by hand (worst %.4f dB, %.3f degrees)",
	worstDb,worstPh))
-- and the transfer function of the circuit, from the charges at the two virtual grounds (N2 and N4), sampled in
-- phase 1:
--   N4: K6*C2*(V5(n+1) - V5(n)) = K5*C2*V3(n)                       (C2's value is K6*C2)
--   N2: C1*V3(n+1/2) + K6*C1*V5(n+1/2) = C1*V3(n) + K6*C1*V5(n)     (phase 2)
--       C1*V3(n+1) + (K6 + K4)*C1*V5(n+1) + K1*C1*V1(n+1) = C1*V3(n+1/2) + K6*C1*V5(n+1/2)
--   H(z) = V5/V1 = -K1*K5*z / (K6*(z - 1)*(z - 1 + K5) + K4*K5*z)
-- (filter.lua's formula, -K1*K5*z / (z^2 - (2 - K4*K5 - K5*K6)*z + 1 - K5*K6), is this one with C2 in place of
-- K6*C2.) Over the whole band, magnitude and phase. switchcap on the circuit read from the schematic, settled for
-- 1000 clock states: at 100 the start-up transient is still there, which shows where the response is small (2.5 dB
-- off at -60 dB)
local fstates,fnodeV = SC.circuit(sch)
local fmag,fphase = sc.freqResp(fstates,fnodeV,"N1","N5",1000,0.001,0.5,10,1,nil,{simMode = 1})
local function cmul(p,q) return {p[1]*q[1] - p[2]*q[2],p[1]*q[2] + p[2]*q[1]} end
local function cdiv(p,q)
	local d = q[1]^2 + q[2]^2
	return {(p[1]*q[1] + p[2]*q[2])/d,(p[2]*q[1] - p[1]*q[2])/d}
end
local function tf(z)
	local d = cmul({z[1] - 1,z[2]},{z[1] - 1 + K5,z[2]})
	return cdiv({-K1*K5*z[1],-K1*K5*z[2]},{K6*d[1] + K4*K5*z[1],K6*d[2] + K4*K5*z[2]})
end
local worst,worstP = 0,0
for i = 1,#fmag do
	local w = 2*math.pi*fmag[i][1]
	local h = tf({math.cos(w),math.sin(w)})
	worst = math.max(worst,math.abs(20*math.log(math.sqrt(h[1]^2 + h[2]^2),10) - 20*math.log(fmag[i][2],10)))
	local d = math.abs(math.deg(math.atan(h[2],h[1])) - fphase[i][2]) % 360
	worstP = math.max(worstP,math.min(d,360 - d))
end
check(#fmag > 20 and worst < 0.01 and worstP < 0.1,string.format(
	"the transfer function of the circuit over the whole band (worst %.4f dB, %.3f degrees)",worst,worstP))

-- the transient: input waveforms
local function near(a,b,tol) return a and b and math.abs(a - b) <= (tol or 1e-12) end
local W = SC.waveform
check(W("")(5) == 1 and W("0.5")(1) == 0.5 and W("100m")(0) == 0.1,"waveforms: empty (a 1 V step) and values")
local sinW = W("SIN(0 1 1k)")
check(near(sinW(0.25e-3),1) and near(sinW(0),0),"waveforms: SIN")
local pul = W("PULSE(-1 1 1u 1u 1u 5u 10u)")
check(pul(0) == -1 and near(pul(1.5e-6),0) and pul(4e-6) == 1 and pul(9e-6) == -1 and pul(14e-6) == 1,
	"waveforms: PULSE")
local pwl = W("PWL(0 0 1m 1 2m 1)")
check(near(pwl(0.5e-3),0.5) and pwl(3e-3) == 1,"waveforms: PWL")
local ex = W("EXP(0 1 0 1m)")
check(near(ex(1e-3),1 - math.exp(-1)),"waveforms: EXP")
local lw = W("0.5*sin(2*pi*1e3*t) + n*0")
check(lw and near(lw(0.25e-3,0,1e6),0.5),"waveforms: a Lua expression of t")
check(not W("SIN(0 x 1k)") and not W("foo(") and not W("'text'"),"waveforms: errors are reported")

-- the transient of the biquad: a 1 V step (VIN's TRAN is empty), 300 clock periods at 1 MHz
part("SCTRAN",nil,{FS = "1meg",PERIODS = "300",NETS = "N1 N3 N5"})
local tr,trp = SC.transient(sch)
check(tr,"the transient ran: "..table.concat(trp or {},"; "))
if tr then
	local tp = tr:plot("tran")
	local v5,tt = tp:get("N5")
	local v3 = tp:get("N3")
	local v1 = tp:get("N1")
	check(tp.points == 2*2*300 and near(tt[2],0.5e-6) and near(tt[#tt],300e-6),"the time: two points per clock phase")
	check(v1[1] == 1 and v1[#v1] == 1,"the input step")
	-- the phase 1 samples against the charge equations at the virtual grounds (as the transfer function above):
	--   V5(n+1) = V5(n) + K5/K6*V3(n)        V3(n+1) = (1 - K5)*V3(n) - K1*V1 - K4*V5(n+1)
	local a3,a5,worstT = 0,0,0
	for n = 1,300 do
		a5 = a5 + K5/K6*a3
		a3 = (1 - K5)*a3 - K1 - K4*a5
		local i = 4*(n - 1) + 1		-- the first point of phase 1 of period n
		worstT = math.max(worstT,math.abs(v5[i] - a5),math.abs(v3[i] - a3))
	end
	check(worstT < 1e-3,string.format("the step response follows the charge equations (worst %.2e V)",worstT))
	check(v5[#v5] < -0.9 and v5[#v5] > -1.1,"it settles near the DC gain -K1/K4 = -1 ("..v5[#v5]..")")
	-- SCTRAN's PHASE: the nets as they are in that phase only, one value per clock period held through it
	local sct
	for _,inst in ipairs(sch:instances()) do if inst.comp == "SCTRAN" then sct = inst end end
	for _,ph in ipairs{1,2} do
		sct.properties.PHASE = tostring(ph)
		local one = SC.transient(sch)
		local ov,ot
		if one then ov,ot = one:plot("tran"):get("N5") end
		local sameV = ov and #ov == 2*300
		for n = 1,300 do
			local full = v5[4*(n - 1) + 2*(ph - 1) + 1]
			if not (ov and ov[2*n - 1] == full and ov[2*n] == full) then sameV = false end
		end
		check(sameV and ot and near(ot[1],(ph - 1)*0.5e-6) and near(ot[2] - ot[1],1e-6),
			"SCTRAN PHASE = "..ph..": that phase's values, each held for a clock period")
	end
	sct.properties.PHASE = "3"
	local np3,npr3 = SC.transient(sch)
	check(not np3 and table.concat(npr3 or {},"; "):find("PHASE",1,true),"SCTRAN PHASE beyond the phases is refused")
	sct.properties.PHASE = ""
end

-- in the background (rigeda.jobs: a Lanes thread): the same results, progress, and a stop
check(rigeda.jobs.threads(),"rigeda runs jobs in threads (Lanes)")
local bg,texts = nil,{}
rigeda.events.subscribe("jobProgress",function(_,t) texts[#texts + 1] = t end,"sctest")
local job = SC.start("tran",sch,function(r2,p2) bg = {r2,p2} end)
check(job and rigeda.jobs.wait(job,60),"the background transient ends"..(job and "" or ""))
local bp = bg and bg[1] and bg[1]:plot("tran")
local same = bp and tr and #bp:get("N5") == #tr:plot("tran"):get("N5")
if same then
	local a5,b5 = tr:plot("tran"):get("N5"),bp:get("N5")
	for i = 1,#a5 do if a5[i] ~= b5[i] then same = false break end end
end
check(same,"the same transient as in the GUI thread"..(bg and bg[2] and (": "..table.concat(bg[2],"; ")) or ""))
check(#texts > 0 and texts[#texts]:find("^transient: period"),"its progress: "..tostring(texts[#texts]))
local bga
local ja = SC.start("ac",sch,function(r2) bga = r2 end)
check(ja and rigeda.jobs.wait(ja,120) and bga and #bga:plot("ac"):get("N5") == #v,"the background AC analysis")
-- the MCP server's simulate_switchcap (rigeda's mcpserver plugin): answers later, and get_signal reads the results
do
	local json = require("dkjson")
	local M = dofile(RIGEDA.."/plugins/mcpserver/init.lua")
	M.noAutoStart = true
	M.init(rigeda,{token = string.rep("a",32),adminToken = string.rep("b",32),port = 0})
	rigeda.plugins.loaded.switchcap = SC
	local later = M.call("simulate_switchcap",{analysis = "tran"})
	local r1 = later and later.wait and later:wait()
	local t1 = r1 and r1.content and r1.content[1].text or ""
	check(r1 and not r1.isError and t1:find('"kind":"tran"',1,true),"MCP simulate_switchcap: "..t1:sub(1,80))
	local sig = M.call("get_signal",{name = "N5",maxPoints = 10})
	local st = sig and sig.content and json.decode(sig.content[1].text)
	check(st and st.plot == "tran" and st.points > 100,"MCP get_signal reads the switchcap results")
	local bad = M.call("simulate_switchcap",{analysis = "noise"})
	check(bad and bad.isError,"MCP: an unknown analysis is refused")
	rigeda.plugins.loaded.switchcap = nil
	M.stop()
end
-- one command: every analysis the schematic has (here SCAC and SCTRAN), in one job
check(table.concat(SC.kinds(sch),",") == "ac,tran","the analyses of the schematic: SCAC and SCTRAN")
local both = SC.simulate(sch)
check(both and #both.plots == 2 and both:plot("ac") and both:plot("tran"),
	"simulate runs both: an AC and a transient plot")
local bgb
local jb = SC.start(nil,sch,function(r2) bgb = r2 end)
check(jb and rigeda.jobs.wait(jb,120) and bgb and #bgb.plots == 2,"in the background too")
-- a long one, stopped
for _,inst in ipairs(sch:instances()) do
	if inst.comp == "SCTRAN" then inst:setProperty("PERIODS","1000000") end
end
local stopped
local jl = SC.start("tran",sch,function(r2,p2) stopped = {r2,p2} end)
check(not SC.start("tran",sch),"one switchcap analysis at a time")
rigeda.jobs.wait(jl,0.5)
jl:stop()
check(rigeda.jobs.wait(jl,20) and jl.state == "stopped" and stopped and stopped[2] and stopped[2].stopped,
	"a stopped analysis ends and says so")
rigeda.events.unsubscribeOwner("sctest")

-- reset switches: an op-amp's output joined to its - input in a phase holds that node at the + input's voltage
local function circuitOf(name,build)
	assert(prj:newSchematic(name))
	local c = assert(rigeda.openSchematic(name))
	local cx = 0
	local function p(comp,ref,props,nets)
		local inst = assert(c:place("switchcap",comp,nil,cx,1000))
		cx = cx + 200
		if ref then inst:setRef(ref) end
		for k2,v2 in pairs(props or {}) do inst:setProperty(k2,v2) end
		for port,net in pairs(nets or {}) do
			local px,py = inst:port(port):position()
			assert(c:label(net,px,py))
		end
	end
	build(p)
	return c
end
local function flat(c,db,what)
	local r,pr = SC.analyse(c)
	if not check(r,what..": analysed ("..table.concat(pr or {},"; ")..")") then return end
	local vv,kk = r:plot("ac"):get("N3")
	local worstd = 0
	-- below the Nyquist frequency: at k = 0.5 a value sampled half a period late is 0 (cos(pi*(n + 1/2)))
	for i = 1,#vv do
		if kk[i] < 0.5 then worstd = math.max(worstd,math.abs(20*math.log(math.sqrt(vv[i][1]^2 + vv[i][2]^2),10) - db)) end
	end
	check(#vv > 10 and worstd < 0.01,string.format("%s: %.2f dB at every frequency (worst error %.4f dB)",what,db,worstd))
	c.dirty = false
end
-- a gain stage: Cs takes the input in phase 2 while U1 is reset, then gives its charge to Cf in phase 1: Cs/Cf = 2
local gain = circuitOf("gain",function(p)
	p("VIN","V1",nil,{P = "N1",N = "0"})
	p("SW","S1",{PHASE = "2"},{["1"] = "N1",["2"] = "A"})
	p("SW","S2",{PHASE = "1"},{["1"] = "A",["2"] = "0"})
	p("C","CS",{VALUE = "2p"},{["1"] = "A",["2"] = "N2"})
	p("C","CF",{VALUE = "1p"},{["1"] = "N2",["2"] = "N3"})
	p("SW","S3",{PHASE = "2"},{["1"] = "N2",["2"] = "N3"})
	p("OPAMP","U1",nil,{N = "N2",P = "0",OUT = "N3"})
	p("SCAC",nil,{OUT = "N3",FS = "",FSTART = "0.001",FSTOP = "0.5",PPD = "5",NSETTLE = "20"})
end)
local gs,gv = SC.circuit(gain)
check(gs and capIn(gs[2],"CF").n1 == "G" and capIn(gs[2],"CF").n2 == "G" and nodes(capIn(gs[1],"CF")) == "N2-N3",
	"the reset: CF is G-G in phase 2 and N2-N3 in phase 1"..(gs and "" or ": "..table.concat(gv,"; ")))
flat(gain,20*math.log(2,10),"the reset gain stage")
-- + on the input: the - input follows it and the reset node is the input: a follower, 0 dB
local follow = circuitOf("follow",function(p)
	p("VIN","V1",nil,{P = "N1",N = "0"})
	p("C","CF",{VALUE = "1p"},{["1"] = "N2",["2"] = "N3"})
	p("SW","S1",{PHASE = "2"},{["1"] = "N2",["2"] = "N3"})
	p("SW","S2",{PHASE = "1"},{["1"] = "N3",["2"] = "B"})
	p("C","CL",{VALUE = "1p"},{["1"] = "B",["2"] = "0"})
	p("OPAMP","U1",nil,{N = "N2",P = "N1",OUT = "N3"})
	p("SCAC",nil,{OUT = "N3",FS = "",FSTART = "0.001",FSTOP = "0.5",PPD = "5",NSETTLE = "20"})
end)
local fs1 = SC.circuit(follow)
check(fs1 and nodes(capIn(fs1[2],"CF")) == "N1-N1","the reset node of an op-amp with + on the input is the input")
flat(follow,0,"the follower with + on the input")
-- an output shorted to ground is still refused
local short = circuitOf("short",function(p)
	p("VIN","V1",nil,{P = "N1",N = "0"})
	p("C","C1",{VALUE = "1p"},{["1"] = "N1",["2"] = "N2"})
	p("C","C2",{VALUE = "1p"},{["1"] = "N2",["2"] = "N3"})
	p("SW","S1",{PHASE = "1"},{["1"] = "N3",["2"] = "0"})
	p("SW","S2",{PHASE = "2"},{["1"] = "N3",["2"] = "N4"})
	p("OPAMP","U1",nil,{N = "N2",P = "0",OUT = "N3"})
	p("SCAC",nil,{OUT = "N3"})
end)
local okS,prS = SC.circuit(short)
check(not okS and table.concat(prS,"; "):find("would hold different voltages",1,true),
	"an op-amp output joined to ground is refused")
short.dirty = false

-- an output that is no op-amp's output: a passive low-pass, CS takes the input in phase 1 and shares its charge with
-- CL in phase 2. OUT is then a node of its own in each phase (p1:OUT, p2:OUT): the AC analysis reads it in each
-- phase, the same response as the states written by hand with OUT in both
local passive = circuitOf("passive",function(p)
	p("VIN","V1",nil,{P = "N1",N = "0"})
	p("SW","S1",{PHASE = "1"},{["1"] = "N1",["2"] = "X"})
	p("SW","S2",{PHASE = "2"},{["1"] = "X",["2"] = "OUT"})
	p("C","CS",{VALUE = "1p"},{["1"] = "X",["2"] = "0"})
	p("C","CL",{VALUE = "4p"},{["1"] = "OUT",["2"] = "0"})
	p("SCAC",nil,{OUT = "OUT",FS = "",FSTART = "0.001",FSTOP = "0.5",PPD = "5",NSETTLE = "200"})
end)
local ps = SC.circuit(passive)
check(ps and capIn(ps[1],"CL").n1 ~= "OUT" and capIn(ps[2],"CL").n1 ~= "OUT",
	"the passive output is a node named by its phase ("..
	(ps and capIn(ps[1],"CL").n1.." and "..capIn(ps[2],"CL").n1 or "?")..")")
local pres,prp = SC.analyse(passive)
if check(pres,"the passive low-pass: analysed ("..table.concat(prp or {},"; ")..")") then
	local pv = pres:plot("ac"):get("OUT")
	local hs = {
		{{name = "CS",n1 = "N1",n2 = "G",val = 1e-12},{name = "CL",n1 = "OUT",n2 = "G",val = 4e-12}},
		{{name = "CS",n1 = "OUT",n2 = "G",val = 1e-12},{name = "CL",n1 = "OUT",n2 = "G",val = 4e-12}},
	}
	local hv = {N1 = function() return 0 end,G = function() return 0 end}
	local hm,hp = sc.freqResp(hs,hv,"N1","OUT",200,0.001,0.5,5,1,nil,{simMode = 1})
	local wd,wp = 0,0
	for i = 1,math.min(#hm,#pv) do
		local m = math.sqrt(pv[i][1]^2 + pv[i][2]^2)
		wd = math.max(wd,math.abs(20*math.log(m,10) - 20*math.log(hm[i][2],10)))
		local d = math.abs(math.deg(math.atan(pv[i][2],pv[i][1])) - hp[i][2]) % 360
		wp = math.max(wp,math.min(d,360 - d))
	end
	check(#pv == #hm and #pv > 10 and wd < 0.01 and wp < 0.1,string.format(
		"the passive low-pass: the same response as by hand (worst %.4f dB, %.3f degrees)",wd,wp))
	-- freqResp leaves the nodeV it is given as it was: a second call with the same table gives the same response.
	-- (A sweep that ends below 0.5: a test tone left on the input from the first call, at its last frequency, would
	-- put 0.24 dB on the second)
	local n1 = hv.N1
	local am,ap = sc.freqResp(hs,hv,"N1","OUT",200,0.001,0.1,5,1,nil,{simMode = 1})
	local bm2,bp2 = sc.freqResp(hs,hv,"N1","OUT",200,0.001,0.1,5,1,nil,{simMode = 1})
	local unchanged = hv.N1 == n1 and #bm2 == #am
	for i = 1,#am do
		if not (bm2[i] and bm2[i][2] == am[i][2] and bp2[i][2] == ap[i][2]) then unchanged = false end
	end
	check(unchanged,"freqResp does not change its nodeV: a second call gives the same response")
	-- an output that is no node where it is read is reported
	local bm,bmsg = sc.freqResp(hs,hv,"N1","NONE",200,0.001,0.5,5,1,nil,{simMode = 1})
	check(not bm and tostring(bmsg):find("NONE",1,true),"freqResp: an output that is not a node is reported")
	-- cfg.freqs: frequencies that are not fs/integer join the sweep in order, and match H(z) = 0.2/(z - 0.8) (CS/(CS +
	-- CL), CL/(CS + CL)); the sweep's own points stay as they were. Through the plugin: SCAC's FREQS
	local xm,xp = sc.freqResp(hs,hv,"N1","OUT",200,0.001,0.5,5,1,nil,{simMode = 1,freqs = {0.4,0.123}})
	local inOrder,kept,worstX = #xm == #hm + 2,true,0
	local j = 1
	for i = 1,#xm do
		local k = xm[i][1]
		if i > 1 and k <= xm[i-1][1] then inOrder = false end
		if hm[j] and math.abs(hm[j][1] - k) < 1e-12 then
			if xm[i][2] ~= hm[j][2] or xp[i][2] ~= hp[j][2] then kept = false end
			j = j + 1
		elseif k == 0.4 or k == 0.123 then
			local zr,zi = math.cos(2*math.pi*k) - 0.8,math.sin(2*math.pi*k)
			worstX = math.max(worstX,math.abs(20*math.log(0.2/math.sqrt(zr*zr + zi*zi),10) - 20*math.log(xm[i][2],10)),
				math.abs(-math.deg(math.atan(zi,zr)) - xp[i][2]))
		end
	end
	check(inOrder and kept and j - 1 == #hm and worstX < 1e-6,string.format(
		"freqResp: cfg.freqs 0.4 and 0.123 join the sweep in order and match H(z) (worst %.2g)",worstX))
	local scac
	for _,inst in ipairs(passive:instances()) do if inst.comp == "SCAC" then scac = inst end end
	scac.properties.FREQS = "0.4"
	local fres = SC.analyse(passive)
	local ff
	if fres then ff = select(2,fres:plot("ac"):get("OUT")) end
	local has
	for _,f in ipairs(ff or {}) do if math.abs(f - 0.4) < 1e-12 then has = true end end
	check(has and #ff == #hm + 1,"SCAC's FREQS = 0.4 adds 0.4 to the AC sweep")
	scac.properties.FREQS = "0.6"
	local nres,np = SC.analyse(passive)
	check(not nres and table.concat(np or {},"; "):find("FREQS",1,true),"SCAC's FREQS above 0.5 is refused")
	scac.properties.FREQS = ""
	-- SCAC's PHASE: the phase the output and the input are read in. Phase 1 whatever NSETTLE is (freqResp reads the
	-- state after the settling ones); phase 2 as freqResp reads it after an odd number of settling states
	local function respOf(r) return r and r:plot("ac"):get("OUT") end
	local function worstOf(a,m,p)
		local w = 0
		for i = 1,#m do
			local mm = math.sqrt(a[i][1]^2 + a[i][2]^2)
			local d = math.abs(math.deg(math.atan(a[i][2],a[i][1])) - p[i][2]) % 360
			w = math.max(w,math.abs(20*math.log(mm,10) - 20*math.log(m[i][2],10)),math.min(d,360 - d))
		end
		return w
	end
	scac.properties.NSETTLE = "201"
	local r1 = respOf(SC.analyse(passive))
	check(r1 and #r1 == #hm and worstOf(r1,hm,hp) < 1e-6,"SCAC PHASE (default 1): phase 1 with an odd NSETTLE too")
	scac.properties.PHASE = "2"
	scac.properties.NSETTLE = "200"
	local r2 = respOf(SC.analyse(passive))
	local m2,p2 = sc.freqResp(hs,hv,"N1","OUT",201,0.001,0.5,5,1,nil,{simMode = 1})
	check(r2 and #r2 == #m2 and worstOf(r2,m2,p2) < 1e-6 and worstOf(r2,hm,hp) > 0.01,
		"SCAC PHASE = 2: the response read in phase 2, not phase 1's")
	scac.properties.PHASE = "3"
	local r3,p3 = SC.analyse(passive)
	check(not r3 and table.concat(p3 or {},"; "):find("PHASE",1,true),"SCAC PHASE beyond the phases is refused")
	scac.properties.PHASE = "1"
end
passive.dirty = false

-- problems are reported
assert(prj:newSchematic("bad"))
local bad = assert(rigeda.openSchematic("bad"))
assert(bad:place("switchcap","C",nil,0,0))
local ok,pr = SC.circuit(bad)
check(not ok and table.concat(pr,"; "):find("No input",1,true),"a circuit without an input is refused")
local nores,nopr = SC.simulate(bad)
check(not nores and nopr[1]:find("No analysis",1,true),"no SCAC nor SCTRAN: no analysis")
bad.dirty = false
sch.dirty = false
print(passed.." passed, "..failed.." failed")
files.removeTree(dir)
os.exit(failed == 0 and 0 or 1)
