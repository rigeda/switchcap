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

_VERSION = "1.21.07.01"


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
function sim(states,nodeV, N)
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
		while true do
			local maxError
			-- Loop through all the nodes
			for j = 1,#nds do
				local nodeN = nds[j]
				-- For this node evaluate the voltage if it is not forced
				if not nodeV[nodeN] then
					local num,den = 0,0
					for m = 1,#con[nodeN] do	-- Loop through all components connected to this node
						local Fm = con[nodeN][m].n2 == nodeN and -1 or 1
						local Nm = con[nodeN][m].n1 == nodeN and con[nodeN][m].n2 or con[nodeN][m].n1
						num = num + (vi[con[nodeN][m].name]+Fm*vnodes[Nm])*con[nodeN][m].val
						den = den + Fm*con[nodeN][m].val
					end
					if not maxError then 
						maxError = math.abs(vnodes[nodeN]-num/den)
					elseif math.abs(vnodes[nodeN]-num/den) > maxError then
						maxError = math.abs(vnodes[nodeN]-num/den)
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
					vnodes[nds[j]] = newV
				end
			end				
			-- Check if convergence reached
			if maxError <  1e-6 then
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
