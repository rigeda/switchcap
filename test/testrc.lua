-- To test the switch cap simulator for the simple circuit below:

--[[
              (1)           (2)
	Vin o-----/ -----*------/ -------*-----o Vout
					 |				 |
					 =	C1   		 = C2
					 |				 |
					 V				 V
	
	In state 1 we have:

	Vin o------------* N1         N2 *-----o Vout
					 |				 |
					 =				 =
					 |				 |
					 V				 V
	
	In state 2 we have:

	Vin o         N2 *---------------*-----o Vout
					 |				 |
					 =				 =
					 |				 |
					 V				 V
]]

-- First lets define the state connectivities
states = {
	-- State 1
	{
		{name="C1",n1="N1",n2="G",val=10e-12},
		--{name="C2",n1="G",n2="N2",val=100e-12}	-- This should just give the output result in negative form
		{name="C2",n1="N2",n2="G",val=100e-12}
	},
	-- State 2
	{
		{name="C1",n1="N2",n2="G",val=10e-12},
		--{name="C2",n1="G",n2="N2",val=100e-12}	-- This should just give the output result in negative form
		{name="C2",n1="N2",n2="G",val=100e-12}
	}
}

-- Now lets create the node voltage table
nodeV = {
	["N1"] = function(stateNum,vnodes,n)
		return 1	-- Just a unit step input
	end,
	["G"] = function(stateNum,vnodes,n)
		return 0	-- Ground connection
	end
}

-- Vout which is voltage on C2 should basically follow the series:
-- 0, 0.091, 0.091, 0.1736, 0.1736, 0.2487, 0.2487, 0.317, 0.317, 0.379, 0.379, ...

sc = require("switchcap")
vout = sc.sim(states,nodeV,20)

-- Print the vout voltages
for k,v in pairs(vout.C2) do
	print(k,v)
end


