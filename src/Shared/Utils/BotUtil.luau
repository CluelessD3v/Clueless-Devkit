--!strict
--[[
    BotUtil (Shared)
    ================
    Author: Clueless_Dev (1761758398)
    Updated: 01/05/26

    Passive utility for spawning bot participants. No side effects on require.
]]
const ReplicatedStorage = game:GetService('ReplicatedStorage')

const CommonsTypes = require(ReplicatedStorage.CommonsLib.CommonsTypes)
const Constants    = require(ReplicatedStorage.Constants)
const FAH          = require(ReplicatedStorage.Vendor.FAH)

type ColorNamePair = { color: Color3, name: string }

const PALETTE: { ColorNamePair } = {
	{ color = Color3.fromRGB(255, 0,   0),   name = 'Redington'   },
	{ color = Color3.fromRGB(0,   0,   255), name = 'Blueford'    },
	{ color = Color3.fromRGB(0,   200, 0),   name = 'Greenwald'   },
	{ color = Color3.fromRGB(255, 255, 0),   name = 'Yellowstone' },
	{ color = Color3.fromRGB(255, 255, 255), name = 'Whitmore'    },
	{ color = Color3.fromRGB(20,  20,  20),  name = 'Blackwell'   },
	{ color = Color3.fromRGB(0,   255, 255), name = 'Cyansworth'  },
	{ color = Color3.fromRGB(255, 0,   255), name = 'Magsworth'   },
	{ color = Color3.fromRGB(255, 165, 0),   name = 'Orangeby'    },
	{ color = Color3.fromRGB(128, 0,   128), name = 'Purpleston'  },
	{ color = Color3.fromRGB(255, 192, 203), name = 'Pinkley'     },
	{ color = Color3.fromRGB(50,  205, 50),  name = 'Limerick'    },
	{ color = Color3.fromRGB(0,   128, 128), name = 'Tealford'    },
	{ color = Color3.fromRGB(139, 69,  19),  name = 'Brownstone'  },
	{ color = Color3.fromRGB(0,   0,   128), name = 'Navington'   },
	{ color = Color3.fromRGB(255, 215, 0),   name = 'Goldsworth'  },
}

const BotUtil = {}

function BotUtil.spawnBots(n: number): { CommonsTypes.BaseR15Rig }
	if n <= 0 then return {} end

	const shuffled = table.clone(PALETTE)
	Random.new():Shuffle(shuffled)

	const count = math.min(n, #shuffled)
	const bots: { CommonsTypes.BaseR15Rig } = {}

	for i = 1, count do
		const pair = shuffled[i]

		const botInstance = FAH.clonePrefab('Bot')
		assert(botInstance, `BotUtil.spawnBots: no FAH prefab "Bot"`)

		const bot = botInstance :: CommonsTypes.BaseR15Rig
		bot.Name = pair.name

		const upperTorso = bot:FindFirstChild('UpperTorso') :: BasePart?
		if upperTorso then upperTorso.Color = pair.color end

		const lowerTorso = bot:FindFirstChild('LowerTorso') :: BasePart?
		if lowerTorso then lowerTorso.Color = pair.color end

		bot:AddTag(Constants.tags.participant)
		bot.Parent = workspace

		table.insert(bots, bot)
	end

	return bots
end

return BotUtil
