-- Switch cap module to simulate a switched capacitor circuit

local modname = ...
local math = math
local pairs = pairs

local tu = require("tableutils")

local M = {} 
package.loaded[modname] = M
if setfenv then
	setfenv(1,M)
else
	_ENV = M
end

_VERSION = "1.21.07.02"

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
-- The program will evaluate the 1st state cap voltages, then the next and then loop for N iterations
-- nodeV is an mapping containing input signals with the following format
--[[
	{
		["node1"] = sig=function	-- a function which is passed the state number, table of all node voltages and the time point n and it should return the voltage value. 
	}
]]
-- cfg is a table containing the following:
-- {
-- 		reltol is the relative tolerance for convergence if each node voltage changes less than reltol times the previous iteration then reltol criteria is satisfied. Default = 0.001.
-- 		abstol is the absolute tolerance for convergence on each node. Default = 1e-6
-- }
function sim(states,nodeV, N,cfg)
	local reltol = cfg and cfg.reltol or RELTOL
	local abstol = cfg and cfg.abstol or ABSTOL
	-- For every state make a list of all nodes
	local nodes = {}
	-- For every state we need a lookup table that can map the node to the capacitors connected to it
	local conn = {}
	local vi = {}	-- Table to store initial voltages of all the components
	local vout = {}	-- To store the voltages of every component across all iterations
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
				vout[comp.name] = {}
				--vout[comp.name][1] = vi[comp.name]	-- The 1st iteration initial guess is the initial condition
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
	N = N or #states
	local stateNum = 1	-- Start with the 1st state
	for i = 1,N do 		-- Do it for N iterations
		local nds = nodes[stateNum]	-- Node list for this state
		local con = conn[stateNum]	-- Connectivity map for this state
		-- Create the initial guess for the node voltages
		local vnodes = {}
		-- Initialize everything to 0 
		for j = 1,#nds do
			vnodes[nds[j]] = 0
		end
		for j = 1,#nds do
			vnodes[nds[j]] = nodeV[nds[j]] and nodeV[nds[j]](stateNum,vnodes,i) or 0
		end
		local relCon 	-- To flag relative convergence is satisfied or not
		while true do
			local maxError
			relCon = true
			-- Loop through all the nodes
			for j = 1,#nds do
				local nodeN = nds[j]
				-- For this node evaluate the voltage if it is not forced
				if not nodeV[nodeN] then
					local num,den = 0,0
					for m = 1,#con[nodeN] do	-- Loop through all components connected to this node
						local Fm = con[nodeN][m].n2 == nodeN and -1 or 1
						local Nm = con[nodeN][m].n1 == nodeN and con[nodeN][m].n2 or con[nodeN][m].n1
						num = num + (Fm*vi[con[nodeN][m].name]+vnodes[Nm])*con[nodeN][m].val
						den = den + con[nodeN][m].val
					end
					local newV = num/den
					if not maxError then 
						maxError = math.abs(vnodes[nodeN]-newV)
					elseif math.abs(vnodes[nodeN]-newV) > maxError then
						maxError = math.abs(vnodes[nodeN]-newV)
					end
					if math.abs(newV-vnodes[nodeN]) > reltol*vnodes[nodeN] then
						relCon = false
					end
					vnodes[nodeN]=num/den
				end
			end
			-- Check if any of the nodes applied voltages change as a result of the new calculated values
			for j = 1,#nds do
				if nodeV[nds[j]] then
					local newV = nodeV[nds[j]](stateNum,vnodes,i)
					if math.abs(newV-vnodes[nds[j]]) > maxError then
						maxError = math.abs(newV-vnodes[nds[j]])
					end
					if math.abs(newV-vnodes[nds[j]]) > reltol*vnodes[nds[j]] then
						relCon = false
					end
					vnodes[nds[j]] = newV
				end
			end				
			-- Check if convergence reached
			if maxError <  abstol and relCon then
				break	-- Convergence reached
			end
		end		-- Convergence loop
		-- Now setup vi for the next state and iteration and fill up vout for this iteration
		for k,v in pairs(vi) do
			local comp = states[stateNum][tu.inArray(states[stateNum],k,function(v1,v2) return v1.name == v2 end)]
			vi[k] = vnodes[comp.n1]-vnodes[comp.n2]
			vout[k][i] = vi[k]
		end
		
		stateNum = stateNum + 1
		if stateNum > #states then
			stateNum = 1
		end
	end		-- for i = 1,N do ends here
	return vout
end

-- Function to calculate the frequency response of the switched cap circuit
-- Give input signal in the form A cos(2 pi k n) where k <= 1/2 and n is the sample number
-- Bode plot can be plotted in decades of k
-- states is the circuit description in states as described in the sim function above
-- nodeV is the node voltage description
-- inp is the input node where the input is applied to the circuit
-- out is the output node where the output comes from
-- inik is the initial value of k
-- fink is the final value of k
-- ppd is the points per decade of k to be taken
-- ss is the optional small signal input amplitude added to the output. If not given it is taken as 1.
function freqResp(states,nodeV,inp,out,inik,fink,ppd,ss)
	if inik > 0.5 or fink > 0.5 then
		return nil, "Initial and final values of k should be < 0.5"
	end
	if inik >= fink then
		return nil, "Initial value of k should be less than final value of k"
	end
	ss = ss or 1
	local VOUT = {}	-- To store the VOUT complex signal
	local VIN = {}	-- To store the VIN complex signal
	-- First we have to simulate to have teh circuit settle to a steady state
	-- Then we will simulate it for 10 cycles of the test tone
	 
	
end
