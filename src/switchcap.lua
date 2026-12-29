-- Switch cap module to simulate a switched capacitor circuit

local modname = ...
local math = math
local pairs = pairs
local type = type
local tostring = tostring
local ipairs = ipairs
local table = table

local tu = require("tableUtils")

-- The running mean (LuaMath's stat.data.arMeanS, the only thing switchcap used from LuaMath: so switchcap needs only
-- tableUtils, which rigeda has too): mean of n numbers, and the next number num -> the mean of the n+1
local data = {}
function data.arMeanS(mean,n,num)
	local fac = n/(n+1)
	return mean*fac + num/(n+1)
end

local M = {} 
package.loaded[modname] = M
if setfenv then
	setfenv(1,M)
else
	_ENV = M
end

_VERSION = "1.21.10.17"

RELTOL = 0.001
ABSTOL = 1e-6


-- states should be a an array of circuit states
-- each state contains a table with the following format
--[[
	-- All nodes should be defined in the states
	-- All states should have the same components
	{
		{name = "C1", n1 = "node1", n2 = "node2",val=10e-12[,ic=2]},	-- Capacitor definitions and node connectivity
	}
]]
-- The program will evaluate the 1st state cap voltages, then the next and then loop for N periods
-- nodeV is an mapping containing input signals with the following format
--[[
	{
		["node1"] = sig(=function)	-- a function which is passed the state number, table of all node voltages and the time point n and it should return the voltage value. 
									-- Note that if simMode=1 then n can be fractional given as n = (iteration+#states-1)/#states otherwise it is just iteration
	}
]]
-- N is the number of state iterations the circuit has to be evaluated on. Note this is not the sampling interval but the number of states the circuit has to switch for the simulation. If not given and hook is given then hook will determine when to stop
-- 			If hook is also not given then N is set to number of states
-- cfg is an optional table containing the following:
-- {
-- 		reltol is the relative tolerance for convergence if each node voltage changes less than reltol times the previous iteration then reltol criteria is satisfied. Default = 0.001.
-- 		abstol is the absolute tolerance for convergence on each node. Default = 1e-6
--		hookNum hookNum iterations the hook function if given is called (Default = 10)
--		simMode is a 1 or 2 (Default = 1) When simMode = 1 then all the states are taken tobepart of a single sampling clock.
--				When simMode == 2 then each state is taken to be a separate sampling clock
--				The simMode is only important when doing sim is when generating the sample number n when calling the node voltage functions defined in nodeV
--				if simMode == 1 then n = (iteration+#states-1)/#states otherwise it is just iteration
--				Note that the return values arrays are indexed with iteration in both cases to provide all the info
-- }
-- hook is an optional function that is called after every cfg.hookNum iterations. if cfg.hookNum is not given then it is called every 10 iterations. The function is passed the current node voltages, the iteration number and all the component voltages table
--		If hook returns false the simulation ends

-- Returns:
-- vcomps - A structure containing voltages across all the components for all the iterations. Structure looks like:
--[[
		{
			[comp name] = {
				[1] = Voltage,
				[2] = Voltage,
				...
				...
			},
			...
			...
		}
]]
-- vnodes - A structure containing voltages across all the nodes for all the iterations. Structure looks like:
--[[
		{
			[1]= {
				[Node 1 Name] = Voltage,
				[Node 2 Name] = Voltage,
				...
				...
			},
			[2] = {
				[Node 1 Name] = Voltage,
				[Node 2 Name] = Voltage,
				...
				...
			},
			...
			...
		}
]]
function sim(states, nodeV, N, cfg, hook)
	local reltol = cfg and cfg.reltol or RELTOL
	local abstol = cfg and cfg.abstol or ABSTOL
	local hookNum = cfg and cfg.hookNum or 10
	local simMode = cfg and cfg.simMode == 2 and 2 or 1
	if hook and type(hook) ~= "function" then
		return nil,"The hook argument should be a function."
	end
	-- For every state make a list of all nodes
	local nodes = {}
	-- For every state we need a lookup table that can map the node to the capacitors connected to it
	local conn = {}
	local vi = {}	-- Table to store initial voltages of all the components
	local vcomps = {}	-- To store the voltages of every component across all iterations
	local vnodes = {}	-- To store the node voltages of the current iteration	
	for i = 1,#states do
		conn[i] = {}	-- Connectivity lookup table for this state
		nodes[i] = {}	-- Nodes list for this state
		if i > 1 and #states[i] ~= #states[i-1] then
			return nil,"All states should have the same number of components."
		end
		for j = 1,#states[i] do
			local comp = states[i][j]
			-- The component should be in the previous state
			if i > 1 then
				if not tu.inArray(states[i-1],comp,function(v1,v2) return v1.name == v2.name end) then
					return nil,"Every state should have the same components."
				end
			end
			
			-- Every component should be unique
			if tu.inArray(states[i],comp,function(v1,v2) return v1.name == v2.name end) ~= j then
				return nil,"Each state should have all unique components."
			end
			if i == 1 then
				-- Gather all the components and set their initial voltages
				vi[comp.name] = comp.ic or 0
				vcomps[comp.name] = {}
			end
			if not conn[i][comp.n1] then
				conn[i][comp.n1] = {}
			end
			if not conn[i][comp.n2] then
				conn[i][comp.n2] = {}
			end
			conn[i][comp.n1][#conn[i][comp.n1] + 1] = comp	-- Add the component entry
			conn[i][comp.n2][#conn[i][comp.n2] + 1] = comp	-- Add the component entry
			if not tu.inArray(nodes[i],comp.n1) then
				nodes[i][#nodes[i] + 1] = comp.n1
			end
			if not tu.inArray(nodes[i],comp.n2) then
				nodes[i][#nodes[i] + 1] = comp.n2
			end
		end		-- for j = 1,#states[i] do ends
	end		-- for i = 1,#states do ends
	NI = N or #states
	local i = 1		-- To track the period number
	local stateNum = 1	-- Start with the 1st state
	while i <= NI do		-- Do it for NI iterations
		local nds = nodes[stateNum]	-- Node list for this state
		local con = conn[stateNum]	-- Connectivity map for this state
		-- Create the initial guess for the node voltages
		vnodes[i] = {}
		local vNds = vnodes[i]
		-- Initialize everything to 0
		for j = 1,#nds do
			vNds[nds[j]] = 0
		end
		local period
		if simMode == 1 then
			period = (i+#states-1)/#states
		else
			period = i
		end
		for k,v in pairs(nodeV) do
			vNds[k] = v(stateNum,vnodes,period)
		end
		local relCon 	-- To flag relative convergence is satisfied or not
		while true do
			local maxError
			relCon = true
			-- Loop through all the nodes
			for j = 1,#nds do
				local nodeN = nds[j]
				local newV,vgn
				-- For this node evaluate the voltage if it is not forced
				if not nodeV[nodeN] then
					local num,den = 0,0
					for m = 1,#con[nodeN] do	-- Loop through all components connected to this node
						local Fm = con[nodeN][m].n2 == nodeN and -1 or 1
						local Nm = con[nodeN][m].n1 == nodeN and con[nodeN][m].n2 or con[nodeN][m].n1
						num = num + (Fm*vi[con[nodeN][m].name]+vNds[Nm])*con[nodeN][m].val
						den = den + con[nodeN][m].val
					end
					newV = num/den
				else
					if simMode == 1 then
						period = (i+#states-1)/#states
					else
						period = i
					end
					newV,vgn = nodeV[nodeN](stateNum,vnodes,period)
					if vgn then
						-- Use the virtual ground equation to calculate voltage of node vgn
						local chgpre,chgpost,chgother,cvg = 0,0,0,0
						for m = 1,#con[nodeN] do	-- Loop through all components connected to this node
							local comp = con[nodeN][m]
							local Fm = comp.n2 == nodeN and -1 or 1
							local Nm = comp.n1 == nodeN and comp.n2 or comp.n1
							if comp.n1 == vgn or comp.n2 == vgn then
								-- This cap is connected to the node controlling the virtual ground
								cvg = cvg + comp.val
							else
								chgother = chgother + vNds[Nm]*comp.val
							end
							chgpost = chgpost + comp.val
							chgpre = chgpre + Fm*vi[comp.name]*comp.val
						end
						local result = (chgpost*newV-chgpre-chgother)/cvg
						if not maxError then 
							maxError = math.abs(vNds[vgn]-result)
						elseif math.abs(vNds[vgn]-result) > maxError then
							maxError = math.abs(vNds[vgn]-result)
						end
						if math.abs(result-vNds[vgn]) > reltol*math.abs(vNds[vgn]) then
							relCon = false
						end
						vNds[vgn] = result
					end
				end
				if not maxError then 
					maxError = math.abs(vNds[nodeN]-newV)
				elseif math.abs(vNds[nodeN]-newV) > maxError then
					maxError = math.abs(vNds[nodeN]-newV)
				end
				if math.abs(newV-vNds[nodeN]) > reltol*math.abs(vNds[nodeN]) then
					relCon = false
				end
				vNds[nodeN]=newV
			end
			-- Recalculate the forved voltages in case they changes
			for k,v in pairs(nodeV) do
				if simMode == 1 then
					period = (i+#states-1)/#states
				else
					period = i
				end
				newV = v(stateNum,vnodes,period)
				if math.abs(vNds[k]-newV) > maxError then
					maxError = math.abs(vNds[k]-newV)
				end
				if math.abs(newV-vNds[k]) > reltol*math.abs(vNds[k]) then
					relCon = false
				end
				vNds[k]=newV
			end
			-- Check if convergence reached
			if maxError <  abstol and relCon then
				break	-- Convergence reached
			end
		end		-- Convergence loop
		-- Now setup vi for the next state and iteration and fill up vcomps for this iteration
		for k,v in pairs(vi) do
			-- Get the component structure from the compname k
			local comp = states[stateNum][tu.inArray(states[stateNum],k,function(v1,v2) return v1.name == v2 end)]
			vi[k] = vNds[comp.n1]-vNds[comp.n2]
			vcomps[k][i] = vi[k]
		end
		-- Check if Hook needs to be called
		if hook and i%hookNum == 0 then
			if not hook(vNds,i,vcomps) then
				break
			end
		end
		stateNum = stateNum + 1
		if stateNum > #states then
			stateNum = 1
		end
		if not N and hook then
			NI = NI + 1	-- So that the while condition will not be false
		end
		i = i + 1
	end		-- while i <= NI do ends here
	return vcomps, vnodes
end

-- Function to calculate the frequency response of the switched cap circuit
-- Give input signal in the form A cos(2 pi k n) where k <= 1/2 (k=f/fs for sampled systems with sampling frequency fs) and n is the sample number
-- Bode plot can be plotted in decades of k
-- states is the circuit description in states as described in the sim function above
-- nodeV is the node voltage description
-- inp is the input node where the input is applied to the circuit - if inp is not in the nodeV mapping then the default value is set to 0
-- out is the output node where the output comes from, or a table of the output node in each state
--   ({[stateNum] = node}) for an output that is not the same node in every state. The output is read in the
--   states the response samples (simMode 1: one state per period); there it must be a node (else nil and the problem)
-- Nsettle is the number of states to sample for the circuit to settle to steady state. Note this is not the time period.
-- inik is the initial value of k
-- fink is the final value of k
-- ppd is the points per decade of k to be taken
-- ss is the optional small signal input amplitude added to the output. If not given it is taken as 1.
-- statfunc if given then it is called with progress
-- cfg is the configuration array as described in the sim function, and cfg.freqs: more values of k to measure, which
--   need not be 1/integer (such as 0.4, which repeats after 5 samples), each above 0 and 0.5 at most. They join the
--   sweep's in order of k
-- nodeV is not changed: the test tone is added to the input on a copy of it
function freqResp(states, nodeV, inp, out, Nsettle, inik, fink, ppd, ss, statfunc,cfg)
	if inik > 0.5 or fink > 0.5 then
		return nil, "Initial and final values of k should be < 0.5"
	end
	if inik >= fink then
		return nil, "Initial value of k should be less than final value of k"
	end
	ss = ss or 1
	local simMode = cfg and cfg.simMode == 2 and 2 or 1
	--[[
	-- All states should have a path to node out from a node defined in nodeV through components defined in that state
	local paths = {}
	local function compsOnNode(stateNum,node)
		local comps = {}
		for i = 1,#states[stateNum] do
			if states[stateNum][i].n1 == node or states[stateNum][i].n2 == node then
				comps[#comps + 1] = states[stateNum][i]
			end
		end
		return comps
	end
	local function nextStep(stateNum,nodeList,compList)
		local currNode = nodeList[#nodeList]
		-- Find all components connected to this node
		local comps = compsOnNode(stateNum,currNode)
		local nextNode 
		for i = 1,#comps do
			if comps[i].n1 == currNode then 
				nextNode = comps[i].n2
			else
				nextNode = comps[i].n1
			end
			if nextNode == out then
				-- Found the end node
				nodeList[#nodeList + 1] = out
				compList[#compList + 1] = comps[i]
				return true
			end
			if not tu.inArray(nodeList,nextNode) then
				-- Recurse into this node as a step
				nodeList[#nodeList + 1] = nextNode
				compList[#compList + 1] = comps[i]
				if nextStep(stateNum,nodeList,compList) then
					return true
				end
				-- Did not find path, reset nodeList and compList
				nodeList[#nodeList] = nil
				compList[#compList] = nil
			end
		end
		return false	-- Not found path from the current node
	end
	for i = 1,#states do
		paths[i] = {	-- To store the sequence of components and the multiplying factors and starting node
			--start = starting node name,
			--[1] = {1st component name,1 or -1} depending on how component is connected
			--[2] = same as 1st component structure but second component in path
			--..
			--..
		}
		local found
		for k in pairs(nodeV) do
			-- From node k see if you can find a path to node out in state i
			local nodeList = {k}
			local compList = {}
			if nextStep(i,nodeList,compList) then
				found = true
				-- Setup the path
				paths[i].start = k
				local currNode = k
				for j = 1,#compList do
					local mul = compList[j].n1 == currNode and -1 or 1
					local currNode = compList[j].n1 == currNode and compList[j].n2 or compList[j].n1
					paths[i][j] = {compList[j].name,mul}
				end
				break
			end
		end
		if not found then
			return nil, "Could not find any path from a defined node to the output node for state "..i
		end
	end
	]]
	local VOUT = {}	-- To store the VOUT complex signal
	local VIN = {}	-- To store the VIN complex signal
	-- Lets create the input generation function wrapper
	local k		-- frequency of the input tone
	-- Set k such that 1/k is an integer so that the waveforms are 1/k periodic 
	-- i.e. 2*pi*k*n = 2*pi*k(n+1/k)
	-- so if 1/k is integer the discrete signal will be periodic after 1/k samples
	local inpS = nodeV[inp] or function() return 0 end
	
	local function inpGen(stateNum,vnodes,i)
		return inpS(stateNum,vnodes,i) + ss*math.cos(2*math.pi*k*i)		-- Because cos gives the right signal for k = 1/2
	end
	-- a copy of nodeV with the test tone on the input, so that the caller's nodeV stays as it was
	local nodeVIn = {}
	for node,fn in pairs(nodeV) do nodeVIn[node] = fn end
	nodeVIn[inp] = inpGen
	-- the output node of a state
	local outOf
	if type(out) == "table" then
		outOf = function(stateNum) return out[stateNum] end
	else
		outOf = function() return out end
	end

	-- Simulate the tone k (the upvalue above) and keep its Fourier coefficients in VOUT and VIN, measured over L
	-- samples (clock periods in simMode 1): a whole number of the tone's repeats. nil and the problem if the output is no node
	local function measure(L)
		-- First we have to simulate to have the circuit settle to a steady state
		-- Then we will simulate it for 10 cycles of the test tone
		local N 
		if simMode == 1 then
			N = Nsettle + L*(#states)	-- If all states constitute 1 period then for each period we need #states to be evaluated
		else
			N = Nsettle + L
		end
		local vcomps,vnodes = sim(states,nodeVIn,N,cfg)
		-- Get the voltage waveforms for inp and out from Nsettle + 1 to N
		local vout = {}
		local vinp = {}
		local stateNum = Nsettle%(#states)+1
		for i = Nsettle+1,N do
			local ind = i-Nsettle
			--[=[
			-- Add the voltage of the starting node
			local vo = vnodes[i][paths[stateNum].start]
			for j = 1,#paths[stateNum] do
				vo = vo + vcomps[paths[stateNum][j][1]][i]*paths[stateNum][j][2]
			end
			]=]
			vout[ind] = vnodes[i][outOf(stateNum)] --vo
			if vout[ind] == nil and (simMode ~= 1 or (ind - 1) % #states == 0) then
				return nil, "The output "..tostring(outOf(stateNum)).." is not a node in state "..stateNum
			end
			vinp[ind] = vnodes[i][inp]
			stateNum = stateNum + 1
			if stateNum > #states then
				stateNum = 1
			end
		end
		-- Now we have the input and output discrete sample waveform in vout and vinp arrays
		-- Now lets get the Fourier coefficient for the frequency 2*pi*k
		local vore = vout[1]*math.cos(2*math.pi*k)
		local voim = vout[1]*math.sin(2*math.pi*k)
		local vire = vinp[1]*math.cos(2*math.pi*k)
		local viim = vinp[1]*math.sin(2*math.pi*k)
		local step = 1
		if simMode == 1 then
			step = #states 
		end
		for i = 1+step,#vout,step do
			local n = ((i-1)/step + 1)
			vore = data.arMeanS(vore,n-1,vout[i]*math.cos(2*math.pi*k*n))
			voim = data.arMeanS(voim,n-1,vout[i]*math.sin(2*math.pi*k*n))
			vire = data.arMeanS(vire,n-1,vinp[i]*math.cos(2*math.pi*k*n))
			viim = data.arMeanS(viim,n-1,vinp[i]*math.sin(2*math.pi*k*n))
		end
		voim = voim * (-1)
		viim = viim * (-1)
		-- Multiply with 2 since it is a 2 sided spectrum so take powers from both sides
		VOUT[#VOUT + 1] = {k,2*vore,2*voim}
		VIN[#VIN + 1] = {k,2*vire,2*viim}
		return true
	end

	local inikd = inik	-- Initial k for the decade
	local doStatus
	if statfunc and type(statfunc) == "function" then
		doStatus = true
		statfunc("Do frequency sweep for k="..inik.." to k="..fink)
	end
	-- Now start the loop to go through all the frequencies
	while inikd <= fink do
		k = inikd
		-- Make 1/k integer
		k = 1/(math.floor(1/k+0.5))
		local kmul = 10^(1/ppd)	-- Multiplication factor to get the next frequency for plotting 
		_ = doStatus and statfunc("Start Next Decade")
		-- Loop to do the decade from inikd to inikd*10
		while k < inikd*10 do
			if doStatus then
				statfunc("Simulate for k="..k.." "..kmul.." "..inikd)
			end
			local ok,msg = measure(math.floor(10/k))
			if not ok then return nil,msg end
			local prek = k
			k = k*kmul
			-- Make 1/k integer
			k = 1/(math.floor(1/k+0.5))
			if k == prek or k > fink then
				break
			end
		end		-- while k <= inikd*10 do
		inikd = inikd*10
	end		-- while inikd <= fink do ends here
	-- cfg.freqs: more values of k, such as 0.4, that need not be 1/integer. The tone repeats after q samples, the
	-- smallest q with k*q an integer, so it is measured over whole repeats: 10 cycles or the next whole repeat after
	if cfg and cfg.freqs and #cfg.freqs > 0 then
		local have = {}
		for i = 1,#VOUT do have[#have + 1] = VOUT[i][1] end
		for _,kx in ipairs(cfg.freqs) do
			if type(kx) ~= "number" or kx <= 0 or kx > 0.5 then
				return nil, "cfg.freqs: "..tostring(kx).." should be a value of k above 0 and 0.5 at most"
			end
			local q
			for n = 1,10000 do
				if math.abs(kx*n - math.floor(kx*n + 0.5)) < 1e-9*n then q = n break end
			end
			if not q then return nil, "cfg.freqs: "..kx.." does not repeat within 10000 samples" end
			local seen
			for _,kh in ipairs(have) do if math.abs(kh - kx) < 1e-12 then seen = true end end
			if not seen then
				k = kx
				if doStatus then
					statfunc("Simulate for k="..k)
				end
				local cycles = math.floor(kx*q + 0.5)	-- cycles of the tone in one repeat
				local ok,msg = measure(q*math.ceil(10/cycles))
				if not ok then return nil,msg end
				have[#have + 1] = kx
			end
		end
		-- in order of k, VOUT and VIN together
		local order = {}
		for i = 1,#VOUT do order[i] = i end
		table.sort(order,function(a,b) return VOUT[a][1] < VOUT[b][1] end)
		local vo,vi = {},{}
		for i,j in ipairs(order) do vo[i],vi[i] = VOUT[j],VIN[j] end
		VOUT,VIN = vo,vi
	end
	-- Calculate the Magnitude and the phase of the signal here
	local MAG = {}
	local PHASE = {}
	for i = 1,#VOUT do
		local v = VOUT[i]
		local vin = VIN[i]
		local simMag = math.sqrt((v[2]^2+v[3]^2)/(vin[2]^2+vin[3]^2))
		local simPhase = ((180/math.pi*(math.atan2(v[3],v[2])-math.atan2(vin[3],vin[2])))+180)%360-180
		--if simPhase > 0 then simPhase = simPhase-360 end
		MAG[#MAG + 1] = {v[1],simMag}
		PHASE[#PHASE + 1] = {v[1],simPhase}
	end	
	return MAG,PHASE,VOUT,VIN
end
