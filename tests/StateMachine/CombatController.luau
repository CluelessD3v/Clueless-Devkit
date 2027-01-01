--!strict
--[[
	CombatController (Shared)
	=========================
	Author: Clueless_Dev (1761758398)
	Updated: 27/01/01

	Try stunning the attacker before the swing lands. The controller
	cancels the hit and restores the old speed when the stun wears off.
	You decide what a hit does in onHit. Call destroy() when you're done.
]]

const StateMachine = require(game:GetService("ReplicatedStorage").Devkit.StateMachine)

type Context = { speed: number }
type Attack = {
	damage: { amount: number, knockback: number },
	windup: number,
	recovery: number,
	onHit: (amount: number, knockback: number) -> (),
}

type Moves = {
	Idle: () -> (),
	Attacking: (attack: Attack) -> (),
	Recovering: (seconds: number) -> (),
	Stunned: (seconds: number, onReady: () -> ()) -> (),
}

const states: StateMachine.States<Context, Moves> = {
	Idle = function() end,

	Attacking = function(ctx, state, attack)
		const previous = ctx.speed
		ctx.speed = 0

		state.delay(attack.windup, function()
			attack.onHit(attack.damage.amount, attack.damage.knockback)
			state.enter("Recovering", attack.recovery)
		end)

		return function()
			ctx.speed = previous
		end
	end,

	Recovering = function(_, state, seconds)
		state.delay(seconds, function()
			state.enter("Idle")
		end)
	end,

	Stunned = function(ctx, state, seconds, onReady)
		const previous = ctx.speed
		ctx.speed = 0

		state.delay(seconds, function()
			state.enter("Idle")
			onReady()
		end)

		return function()
			ctx.speed = previous
		end
	end,
}

const function create(ctx: Context)
	const machine = StateMachine.typed<<Context, Moves>>(ctx, states)
	machine.start("Idle")
	return machine
end

return create
