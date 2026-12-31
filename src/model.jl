# Payoff, configuration, population, memory, strategy selection, and one trial.

# Group ids for the two-group game
const GROUP_A = Int8(1)
const GROUP_B = Int8(2)

# Strategy codes in memory matrices use this element type.
const MEMORY_STRATEGY_ELTYPE = Int8
const MAX_NUM_STRATEGIES = typemax(MEMORY_STRATEGY_ELTYPE)

"""
    PairGame(labels, U, play_a, play_b)

One strategy set and one row-player payoff matrix. `U[i, j]` is the payoff of
strategy `i` against strategy `j`. The opponent's payoff is `U[j, i]`.

`labels` names the rows for display. It is not used when a strategy is chosen.
`play_a` and `play_b` are the strategy indices each group can play (required).
"""
struct PairGame
    labels::Vector{String}
    U::Matrix{Float64}
    playable_A::Vector{Int}
    playable_B::Vector{Int}

    function PairGame(
            labels::Vector{String},
            U::Matrix{Float64},
            playable_A::Vector{Int},
            playable_B::Vector{Int},
        )
        n = size(U, 1)
        @argcheck size(U, 2) == n "PairGame: payoff matrix U must be square (got $(size(U))); e.g. `PairGame([\"a\", \"b\"], [1.0 0.0; 0.0 1.0])`"
        @argcheck n <= MAX_NUM_STRATEGIES "PairGame: strategy count $n exceeds $MAX_NUM_STRATEGIES (memory stores strategy codes as $MEMORY_STRATEGY_ELTYPE); use at most $MAX_NUM_STRATEGIES rows/columns in U"
        @argcheck length(labels) == n "PairGame: length(labels) is $(length(labels)) but U has $n rows; pass one label per strategy, e.g. `labels = string.(1:$n)`"
        @argcheck !isempty(playable_A) && !isempty(playable_B) "PairGame: each group needs at least one playable strategy index; got playable_A=$(repr(playable_A)), playable_B=$(repr(playable_B)) — e.g. `play_a = 1:$n`, `play_b = 1:$n`"
        @argcheck allunique(playable_A) && allunique(playable_B) "PairGame: playable_A and playable_B must list unique strategy indices (no duplicates); got playable_A=$(repr(playable_A)), playable_B=$(repr(playable_B))"
        @argcheck all(i -> 1 <= i <= n, playable_A) &&
            all(i -> 1 <= i <= n, playable_B) "PairGame: playable strategy indices must lie in 1:$n (matrix size); got playable_A=$(repr(playable_A)), playable_B=$(repr(playable_B))"
        return new(labels, U, playable_A, playable_B)
    end
end

function PairGame(
        labels::AbstractVector{<:AbstractString},
        U::AbstractMatrix{<:Real},
        play_a::AbstractVector{<:Integer},
        play_b::AbstractVector{<:Integer},
    )
    return PairGame(String.(labels), Matrix{Float64}(U), collect(Int, play_a), collect(Int, play_b))
end

"""Algorithm that may replace the two strategies chosen for an encounter."""
abstract type StrategyOverride end

"""Strategy override that returns the chosen strategies unchanged."""
struct NoOverride <: StrategyOverride end

"""Rule that chooses which agents meet in one step."""
abstract type MatchingRule end

"""One uniformly chosen pair of distinct agents per step."""
struct OnePair <: MatchingRule end

"""Rule that decides which agents use type conditioning."""
abstract type TypeConditioningRule end

"""Each agent uses type conditioning with probability `type_conditioning_ratio_a` / `_b` of its group."""
struct ByProbability <: TypeConditioningRule end

"""Exactly `a` agents of Group A and `b` of Group B use type conditioning; which agents is drawn at random."""
struct ByCount <: TypeConditioningRule
    a::Int
    b::Int
end

_check_type_conditioning(::TypeConditioningRule, ::Int, ::Int) = nothing
function _check_type_conditioning(rule::ByCount, group_a_size::Int, group_b_size::Int)
    @argcheck 0 <= rule.a <= group_a_size && 0 <= rule.b <= group_b_size "SimConfig: ByCount($(rule.a), $(rule.b)) must lie within the group sizes ($group_a_size, $group_b_size)"
    return nothing
end

"""How the memories of a trial start. Subtype it and add a method to [`initial_memory!`](@ref) to add a rule."""
abstract type InitialMemoryRule end

"""Every slot is empty, and an agent with an empty memory picks a playable strategy at random."""
struct EmptyMemory <: InitialMemoryRule end

"""
Every slot of a memory that choices read holds a strategy drawn with equal probability from those the
remembered group can play. A memory of a group with no other agent, and the common memory, stay empty.
"""
struct UniformMemory <: InitialMemoryRule end

function _required_simconfig_kw(name::Symbol, value, example::String)
    value === missing &&
        throw(ArgumentError("SimConfig requires `$(name)`; e.g. $(example)"))
    return value
end

# The two ratios to store. With ByCount the ratio keywords are left out and the ratio is the count over the group size.
function _type_conditioning_ratios(::TypeConditioningRule, ratio_a, ratio_b, ::Int, ::Int)
    return (
        _required_simconfig_kw(:type_conditioning_ratio_a, ratio_a, "type_conditioning_ratio_a = 1.0"),
        _required_simconfig_kw(:type_conditioning_ratio_b, ratio_b, "type_conditioning_ratio_b = 1.0"),
    )
end
function _type_conditioning_ratios(rule::ByCount, ratio_a, ratio_b, group_a_size::Int, group_b_size::Int)
    ratio_a === missing && ratio_b === missing ||
        throw(ArgumentError("SimConfig: leave out type_conditioning_ratio_a and type_conditioning_ratio_b with `type_conditioning = ByCount(...)`"))
    return (group_a_size > 0 ? rule.a / group_a_size : 0.0, group_b_size > 0 ? rule.b / group_b_size : 0.0)
end

"""
    SimConfig(; game, num_agents, group_a_size, ...)

Configuration of a run. Leaving out a required keyword raises `ArgumentError`.

# Required keywords
- `game`: the `PairGame`
- `num_agents`: population size, at least 2
- `group_a_size`: number of Group A agents, from 0 to `num_agents ÷ 2`
- `type_conditioning_ratio_a`, `type_conditioning_ratio_b`: probability in `[0, 1]` that an agent of the group uses type conditioning; leave both out with `ByCount`
- `memory_length_for_group_a`, `memory_length_for_group_b`: number of observed strategies of each group that an agent remembers
- `common_memory_length`: length of the memory of all observed strategies, which choices do not read
- `num_initializations`: number of trials in `run_batch`
- `steps_per_initialization`: number of steps in one trial

# Optional keywords
- `type_conditioning = ByProbability()`: which agents use type conditioning; `ByCount(a, b)` fixes their number
- `initial_memory = EmptyMemory()`: memories at the start of a trial; `UniformMemory()` fills them at random
- `strategy_override = NoOverride()`: rule that may replace the chosen strategies
- `matching = OnePair()`: rule that chooses who meets in a step
- `random_seed = nothing`: seed of the run; without it, pass `seed` to `run_simulation` or `trial_seeds` to `run_batch`
"""
struct SimConfig{O <: StrategyOverride, M <: MatchingRule, T <: TypeConditioningRule, I <: InitialMemoryRule}
    game::PairGame
    num_agents::Int
    group_a_size::Int
    type_conditioning_ratio_a::Float64
    type_conditioning_ratio_b::Float64
    memory_length_for_group_a::Int
    memory_length_for_group_b::Int
    common_memory_length::Int
    strategy_override::O
    matching::M
    num_initializations::Int
    steps_per_initialization::Int
    random_seed::Union{Int, Nothing}
    type_conditioning::T
    initial_memory::I

    function SimConfig{O, M, T, I}(
            game::PairGame,
            num_agents::Int,
            group_a_size::Int,
            type_conditioning_ratio_a::Float64,
            type_conditioning_ratio_b::Float64,
            memory_length_for_group_a::Int,
            memory_length_for_group_b::Int,
            common_memory_length::Int,
            strategy_override::O,
            matching::M,
            num_initializations::Int,
            steps_per_initialization::Int,
            random_seed::Union{Int, Nothing},
            type_conditioning::T,
            initial_memory::I,
        ) where {O <: StrategyOverride, M <: MatchingRule, T <: TypeConditioningRule, I <: InitialMemoryRule}
        @argcheck 0.0 <= type_conditioning_ratio_a <= 1.0 &&
            0.0 <=
            type_conditioning_ratio_b <=
            1.0 "SimConfig: type_conditioning_ratio_a and type_conditioning_ratio_b must lie in [0, 1] (probabilities of opponent-group-specific memory); got a=$type_conditioning_ratio_a, b=$type_conditioning_ratio_b"
        @argcheck num_agents >= 2 "SimConfig: num_agents must be at least 2 for pairwise matching (got $num_agents); e.g. `num_agents = 100`"
        @argcheck memory_length_for_group_a > 0 "SimConfig: memory_length_for_group_a must be positive (got $memory_length_for_group_a); e.g. `memory_length_for_group_a = 10`"
        @argcheck memory_length_for_group_b > 0 "SimConfig: memory_length_for_group_b must be positive (got $memory_length_for_group_b); e.g. `memory_length_for_group_b = 10`"
        @argcheck common_memory_length > 0 "SimConfig: common_memory_length must be positive (got $common_memory_length); e.g. `common_memory_length = 20`"
        @argcheck num_initializations > 0 "SimConfig: num_initializations must be positive (got $num_initializations); e.g. `num_initializations = 100`"
        @argcheck steps_per_initialization > 0 "SimConfig: steps_per_initialization must be positive (got $steps_per_initialization); e.g. `steps_per_initialization = 10_000`"
        @argcheck group_a_size >= 0 "SimConfig: group_a_size must be non-negative (got $group_a_size); e.g. `group_a_size = 30` with `num_agents = 100`"
        @argcheck 2 * group_a_size <=
            num_agents "SimConfig: Group A size ($group_a_size) cannot exceed Group B; require 2 * group_a_size <= num_agents ($num_agents)"
        @argcheck group_a_size <
            num_agents "SimConfig: group_a_size ($group_a_size) must leave at least one Group B agent (need group_a_size < num_agents=$num_agents); use `group_a_size = 0` for a one-group run"
        _check_type_conditioning(type_conditioning, group_a_size, num_agents - group_a_size)
        return new{O, M, T, I}(
            game,
            num_agents,
            group_a_size,
            type_conditioning_ratio_a,
            type_conditioning_ratio_b,
            memory_length_for_group_a,
            memory_length_for_group_b,
            common_memory_length,
            strategy_override,
            matching,
            num_initializations,
            steps_per_initialization,
            random_seed,
            type_conditioning,
            initial_memory,
        )
    end
end

function SimConfig(;
        game = missing,
        num_agents = missing,
        group_a_size = missing,
        type_conditioning_ratio_a = missing,
        type_conditioning_ratio_b = missing,
        memory_length_for_group_a = missing,
        memory_length_for_group_b = missing,
        common_memory_length = missing,
        strategy_override = NoOverride(),
        matching = OnePair(),
        num_initializations = missing,
        steps_per_initialization = missing,
        random_seed = nothing,
        type_conditioning = ByProbability(),
        initial_memory = EmptyMemory(),
    )
    game = _required_simconfig_kw(:game, game, "game = PairGame([\"L\", \"M\", \"H\"], U, play_a, play_b)")
    num_agents = _required_simconfig_kw(:num_agents, num_agents, "num_agents = 500")
    group_a_size = _required_simconfig_kw(:group_a_size, group_a_size, "group_a_size = 150")
    type_conditioning_ratio_a, type_conditioning_ratio_b = _type_conditioning_ratios(
        type_conditioning, type_conditioning_ratio_a, type_conditioning_ratio_b, group_a_size, num_agents - group_a_size,
    )
    memory_length_for_group_a = _required_simconfig_kw(
        :memory_length_for_group_a, memory_length_for_group_a,
        "memory_length_for_group_a = 10",
    )
    memory_length_for_group_b = _required_simconfig_kw(
        :memory_length_for_group_b, memory_length_for_group_b,
        "memory_length_for_group_b = 10",
    )
    common_memory_length = _required_simconfig_kw(
        :common_memory_length, common_memory_length,
        "common_memory_length = 20",
    )
    num_initializations = _required_simconfig_kw(
        :num_initializations, num_initializations,
        "num_initializations = 10_000",
    )
    steps_per_initialization = _required_simconfig_kw(
        :steps_per_initialization, steps_per_initialization,
        "steps_per_initialization = 200_000",
    )
    O = typeof(strategy_override)
    M = typeof(matching)
    T = typeof(type_conditioning)
    I = typeof(initial_memory)
    return SimConfig{O, M, T, I}(
        game,
        num_agents,
        group_a_size,
        type_conditioning_ratio_a,
        type_conditioning_ratio_b,
        memory_length_for_group_a,
        memory_length_for_group_b,
        common_memory_length,
        strategy_override,
        matching,
        num_initializations,
        steps_per_initialization,
        random_seed,
        type_conditioning,
        initial_memory,
    )
end

"""
    num_strategies(config) -> Int

Row count of `config.game.U` (the number of strategies in the payoff matrix).
"""
num_strategies(config::SimConfig) = size(config.game.U, 1)

"""
    assign_groups(config) -> Vector{Int8}

Group id for each agent (`1:num_agents`). Default layout is A then B,
with sizes from `config.group_a_size`.
"""
function assign_groups(config::SimConfig)
    n = config.num_agents
    n_a = config.group_a_size
    groups = Vector{Int8}(undef, n)
    @inbounds for i in 1:n_a
        groups[i] = GROUP_A
    end
    @inbounds for i in (n_a + 1):n
        groups[i] = GROUP_B
    end
    return groups
end

"""
    Agent

One member of the population.

# Fields
- `id::Int`: Unique agent identifier (1 to num_agents)
- `group::Int8`: Group id (`GROUP_A` or `GROUP_B`)
- `uses_type_conditioning::Bool`: Reads only the opponent's group memory
"""
struct Agent
    id::Int
    group::Int8
    uses_type_conditioning::Bool
end

"""
    type_conditioning_flags(rule, config, groups, rng) -> Vector{Bool}

Which agents use type conditioning, in agent order. Add a method to add a `TypeConditioningRule`.
"""
function type_conditioning_flags(::ByProbability, config, groups, rng::AbstractRNG)
    return [rand(rng) < (g == GROUP_A ? config.type_conditioning_ratio_a : config.type_conditioning_ratio_b) for g in groups]
end

# Agents 1:group_a_size are Group A (assign_groups), so the two shuffled blocks are in agent order.
function type_conditioning_flags(rule::ByCount, config, ::Any, rng::AbstractRNG)
    size_a = config.group_a_size
    flags_a = Random.shuffle!(rng, [i <= rule.a for i in 1:size_a])
    flags_b = Random.shuffle!(rng, [i <= rule.b for i in 1:(config.num_agents - size_a)])
    return vcat(flags_a, flags_b)
end

"""
    AgentPopulation

Manages agent collection with pre-computed group indices for efficient access.

# Fields
- `agents::Vector{Agent}`: All agents
- `group_a_indices::Vector{Int}`: Indices of Group A agents
- `group_b_indices::Vector{Int}`: Indices of Group B agents

Build a population from `config`. Pass an `AbstractRNG` for type-conditioning draws.
"""
struct AgentPopulation
    agents::Vector{Agent}
    group_a_indices::Vector{Int}
    group_b_indices::Vector{Int}

    function AgentPopulation(config::SimConfig, rng::AbstractRNG)
        (; num_agents) = config
        groups = assign_groups(config)

        agents = Vector{Agent}(undef, num_agents)
        group_a_indices = Int[]
        group_b_indices = Int[]
        sizehint!(group_a_indices, config.group_a_size)
        sizehint!(group_b_indices, num_agents - config.group_a_size)

        uses_tc = type_conditioning_flags(config.type_conditioning, config, groups, rng)
        for i in 1:num_agents
            group = groups[i]
            agents[i] = Agent(i, group, uses_tc[i])
            if group == GROUP_A
                push!(group_a_indices, i)
            else
                push!(group_b_indices, i)
            end
        end

        return new(agents, group_a_indices, group_b_indices)
    end
end

# Empty memory slot
const MEMORY_PLACEHOLDER = Int8(-1)

# A memory array whose writes also mark the agent's best responses as not computed.
struct TrackedArray{T, N, A <: AbstractArray{T, N}} <: AbstractArray{T, N}
    data::A                      # the first index is the agent
    num_optimal::Matrix{Int}
end
Base.size(a::TrackedArray) = size(a.data)
Base.IndexStyle(::Type{<:TrackedArray}) = IndexLinear()
Base.@propagate_inbounds Base.getindex(a::TrackedArray, i::Int) = a.data[i]
Base.@propagate_inbounds function Base.setindex!(a::TrackedArray, value, i::Int)
    a.data[i] = value
    a.num_optimal[:, mod1(i, size(a.data, 1))] .= 0
    return a
end

"""
    MemorySystem

Multi-type memory storage for agent strategy observations.

Each agent keeps three memories:
1. `group_a_memories`: Strategies observed from Group A
2. `group_b_memories`: Strategies observed from Group B
3. `common_memories`: All observed strategies. Strategy choice does not read this memory

# Fields
- `group_a_memories::Matrix{Int8}`: [agent, slot] → strategy
- `group_b_memories::Matrix{Int8}`: [agent, slot] → strategy
- `common_memories::Matrix{Int8}`: [agent, slot] → strategy
- `group_a_idx::Vector{Int}`: Next write position for group_a_memories
- `group_b_idx::Vector{Int}`: Next write position for group_b_memories
- `common_idx::Vector{Int}`: Next write position for common_memories

Matching rules and strategy overrides get the same memories through wrapper arrays that notice writes.
"""
struct MemorySystem{M <: AbstractMatrix{Int8}, V <: AbstractVector{Int}}
    group_a_memories::M
    group_b_memories::M
    common_memories::M

    # Next write position in each memory
    group_a_idx::V
    group_b_idx::V
    common_idx::V

    function MemorySystem(config::SimConfig)
        (; num_agents, memory_length_for_group_a, memory_length_for_group_b, common_memory_length) = config

        # Empty slots until a strategy is written
        group_a_memories = fill(MEMORY_PLACEHOLDER, num_agents, memory_length_for_group_a)
        group_b_memories = fill(MEMORY_PLACEHOLDER, num_agents, memory_length_for_group_b)
        common_memories = fill(MEMORY_PLACEHOLDER, num_agents, common_memory_length)

        # Next write starts at the first slot
        group_a_idx = ones(Int, num_agents)
        group_b_idx = ones(Int, num_agents)
        common_idx = ones(Int, num_agents)

        return new{Matrix{Int8}, Vector{Int}}(
            group_a_memories,
            group_b_memories,
            common_memories,
            group_a_idx,
            group_b_idx,
            common_idx,
        )
    end

    # The same memories, with writes tracked
    function MemorySystem(memory::MemorySystem, num_optimal::Matrix{Int})
        arrays = map(name -> TrackedArray(getfield(memory, name), num_optimal), fieldnames(MemorySystem))
        return new{typeof(arrays[1]), typeof(arrays[4])}(arrays...)
    end
end

"""
    initial_memory!(rule, memory, population, config, rng) -> memory

Set the memories a trial starts with. Add a method to add an `InitialMemoryRule`.
"""
initial_memory!(::EmptyMemory, memory::MemorySystem, ::Any, ::Any, ::AbstractRNG) = memory

function initial_memory!(::UniformMemory, memory::MemorySystem, population, config, rng::AbstractRNG)
    group_a_size = count(a -> a.group == GROUP_A, population.agents)
    sizes = (group_a_size, length(population.agents) - group_a_size)
    banks = (memory.group_a_memories, memory.group_b_memories)
    playable = (config.game.playable_A, config.game.playable_B)
    for agent in population.agents, (k, group) in enumerate((GROUP_A, GROUP_B))
        sizes[k] - (agent.group == group) >= 1 || continue   # nobody of that group to meet: the memory is never written
        for slot in axes(banks[k], 2)
            banks[k][agent.id, slot] = Int8(rand(rng, playable[k]))
        end
    end
    return memory
end

"""
    _push_memory!(memories, index, agent_id, strategy, length)

Write one observed strategy into this agent's memory.

`index[agent_id]` is the next slot to write, in `1:length`. After the write
it advances by one and wraps to `1`. Once every slot has been written, the
oldest strategy is overwritten first. Returns whether the slot's content changed.
"""
function _push_memory!(
        memories::Matrix{Int8},
        index::Vector{Int},
        agent_id::Int,
        strategy::Int8,
        length::Int,
    )
    idx = index[agent_id]
    1 <= idx <= length || throw(BoundsError(memories, (agent_id, idx)))   # a custom rule may have set idx
    @inbounds changed = memories[agent_id, idx] != strategy
    @inbounds memories[agent_id, idx] = strategy
    @inbounds index[agent_id] = idx == length ? 1 : idx + 1
    return changed
end

"""
    PAYOFF_TIE_EPS

Payoffs within this absolute gap count as a tie when choosing a strategy.
"""
const PAYOFF_TIE_EPS = 1.0e-10

"""
    determine_strategy(memory::MemorySystem, agent::Agent, opponent::Agent,
                      config::SimConfig, payoffs::Vector{Float64},
                      optimal_strategies::Vector{Int},
                      rng::AbstractRNG) -> (Int8, Int, Bool)

Choose a strategy using memory for this encounter type.

Returns `(strategy, num_optimal, has_memory)` where:
- `strategy`: index in `1:num_strategies`
- `num_optimal`: number of playable strategies tied for the highest memory-average payoff
  (or the playable count when memory is empty)
- `has_memory`: whether the relevant memory had any observations

`payoffs` and `optimal_strategies` must be at least as long as `num_strategies`.
`rng` supplies the random choice among tied or uninformed strategies.

# Strategy Selection Rules
1. If the relevant memory has observations:
   - Average `U[s, j]` for each strategy `s` this group can play
   - A type-conditioning agent uses only the current opponent's group memory
   - Otherwise both group memories are used
   - Choose uniformly among the maximizing strategies
2. If that memory is empty:
   - Choose uniformly from the strategies this group can play
"""
function determine_strategy(
        memory::MemorySystem,
        agent::Agent,
        opponent::Agent,
        config::SimConfig,
        payoffs::Vector{Float64},
        optimal_strategies::Vector{Int},
        rng::AbstractRNG,
    )
    num_optimal, has_memory = _best_strategies!(optimal_strategies, payoffs, memory, agent, opponent.group, config)
    # Draw one of the tied strategies, also when there is only one.
    strategy = Int8(optimal_strategies[rand(rng, 1:num_optimal)])
    return (strategy, num_optimal, has_memory)
end

"""
Write the strategies tied for the best mean payoff to the start of `optimal_strategies`.
Returns their number and whether the relevant memory had any observations.
"""
function _best_strategies!(
        optimal_strategies::Vector{Int},
        payoffs::Vector{Float64},
        memory::MemorySystem,
        agent::Agent,
        opponent_group::Int8,
        config::SimConfig,
    )
    playable = _playable_for(agent, config.game)

    # Type conditioning reads only the opponent's group memory. Otherwise both
    # group memories are read. Common memory is not a column of U.
    banks = if agent.uses_type_conditioning
        (
            opponent_group == GROUP_A ?
                (@view memory.group_a_memories[agent.id, :]) :
                (@view memory.group_b_memories[agent.id, :]),
        )
    else
        (
            @view(memory.group_a_memories[agent.id, :]),
            @view(memory.group_b_memories[agent.id, :]),
        )
    end

    filled = false
    for bank in banks
        if any(!=(MEMORY_PLACEHOLDER), bank)
            filled = true
            break
        end
    end
    # An empty sample means each playable strategy is equally likely.
    if !filled
        copyto!(optimal_strategies, playable)
        return (length(playable), false)
    end

    fill!(payoffs, 0.0)
    n_observations = 0
    for bank in banks
        n_observations += _add_remembered_payoffs!(payoffs, bank, config.game, playable)
    end

    # The mean is the expected payoff under the empirical distribution in this row.
    if n_observations > 0
        payoffs ./= n_observations
    end

    # Keep every own strategy within PAYOFF_TIE_EPS of the best mean.
    max_payoff = maximum(s -> payoffs[s], playable)
    num_optimal = 0
    for s in playable
        if payoffs[s] >= max_payoff - PAYOFF_TIE_EPS
            num_optimal += 1
            optimal_strategies[num_optimal] = s
        end
    end
    return (num_optimal, true)
end

# The tied best strategies of each agent, kept until a memory they were computed from changes.
# The ties are kept, not the choice, because every encounter draws among them.
struct BestResponses
    strategies::Array{Int8, 3}   # [rank, opponent group, agent]
    num_optimal::Matrix{Int}     # [opponent group, agent]; 0 means not computed
    payoffs::Vector{Float64}
    optimal_strategies::Vector{Int}
end

function BestResponses(config::SimConfig)
    n = num_strategies(config)
    return BestResponses(
        Array{Int8}(undef, n, 2, config.num_agents), zeros(Int, 2, config.num_agents), zeros(n), Vector{Int}(undef, n),
    )
end

# Without type conditioning the opponent's group does not matter, so there is one entry.
_response_column(agent::Agent, opponent_group::Int8) = agent.uses_type_conditioning ? Int(opponent_group) : 1

"""The strategy `determine_strategy` would choose, with the same draw from `rng`."""
function _choose_strategy!(best::BestResponses, memory, agent::Agent, opponent::Agent, config, rng::AbstractRNG)
    column = _response_column(agent, opponent.group)
    num_optimal = best.num_optimal[column, agent.id]
    if num_optimal == 0
        num_optimal, _ = _best_strategies!(best.optimal_strategies, best.payoffs, memory, agent, opponent.group, config)
        for rank in 1:num_optimal
            best.strategies[rank, column, agent.id] = best.optimal_strategies[rank]
        end
        best.num_optimal[column, agent.id] = num_optimal
    end
    return best.strategies[rand(rng, 1:num_optimal), column, agent.id]
end

"""Add `U[s, j]` for each remembered strategy `j` and each playable `s`."""
function _add_remembered_payoffs!(
        payoffs::Vector{Float64},
        bank,
        game::PairGame,
        playable::Vector{Int},
    )
    n = size(game.U, 1)
    n_observations = 0
    for code in bank
        # An unfilled slot is MEMORY_PLACEHOLDER, not an opponent strategy.
        code == MEMORY_PLACEHOLDER && continue
        j = Int(code)
        if !(1 <= j <= n)
            throw(
                ArgumentError(
                    "determine_strategy (memory slot): strategy index $j is outside 1:$n for this PairGame; " *
                        "memories store opponent strategy indices — reset corrupted slots or shorten the game matrix",
                ),
            )
        end
        for s in playable
            payoffs[s] += game.U[s, j]
        end
        n_observations += 1
    end
    return n_observations
end

"""
    override_strategies(::NoOverride, strategy1, strategy2, agent1, agent2,
                    step, memory, population, config)

Return the two chosen strategies unchanged.

Called once per encounter. The other arguments are that encounter's trial
state. `NoOverride` ignores them. Another `StrategyOverride` method may use
them and return replacement strategies, which the trial then records.

After this returns, `run_simulation` requires each strategy to lie in that
agent's group playable set (`playable_A` or `playable_B`); otherwise it raises
`ArgumentError`.
"""
function override_strategies(
        ::NoOverride,
        strategy1::Int8,
        strategy2::Int8,
        _agent1::Agent,
        _agent2::Agent,
        _step::Int,
        _memory::MemorySystem,
        _population::AgentPopulation,
        _config::SimConfig,
    )
    return strategy1, strategy2
end

"""Playable strategy indices for `agent`'s group."""
function _playable_for(agent::Agent, game::PairGame)
    return agent.group == GROUP_A ? game.playable_A : game.playable_B
end

"""
    _assert_override_playable(agent, strategy, game)

Require `strategy` to be an element of the playable set for `agent`'s group.
"""
function _assert_override_playable(agent::Agent, strategy::Int8, game::PairGame)
    playable = _playable_for(agent, game)
    s = Int(strategy)
    any(==(s), playable) && return nothing
    group_label = agent.group == GROUP_A ? "A" : "B"
    throw(
        ArgumentError(
            "override_strategies: returned strategy $s for group $group_label agent $(agent.id), " *
                "but that group's playable set is $playable; return an index from that list, " *
                "e.g. `strategy1 = Int8($(first(playable)))`",
        ),
    )
end

"""
    match_agents(::OnePair, step, memory, population, config, rng) -> Tuple{Tuple{Int,Int}}

One pair of distinct agent indices, drawn uniformly with `rng`.

Called once per step. The other arguments are that step's trial state.
`OnePair` ignores them. Another `MatchingRule` method may use them and return
the pairs for that step, as a `Vector` or any other iterable.
"""
function match_agents(
        ::OnePair,
        _step::Int,
        _memory::MemorySystem,
        population::AgentPopulation,
        _config::SimConfig,
        rng::AbstractRNG,
    )
    n = length(population.agents)
    a1 = rand(rng, 1:n)
    temp = rand(rng, 1:(n - 1))
    a2 = temp >= a1 ? temp + 1 : temp
    return ((a1, a2),)
end

# Slot counts from `count_final_strategies` (one `Vector{Int}` per observer/actor pair).
const StrategySlotCounts = NamedTuple{
    (
        :a_remembers_a_slot_count,
        :a_remembers_b_slot_count,
        :b_remembers_a_slot_count,
        :b_remembers_b_slot_count,
    ),
    Tuple{Vector{Int}, Vector{Int}, Vector{Int}, Vector{Int}},
}

"""
    TrialResult

One finished trial.

# Fields
- `seed::Int`: Seed used for this trial
- `counts`: `count_final_strategies` at the stopping step
- `memory::MemorySystem`: Memory state at the stopping step
"""
struct TrialResult
    seed::Int
    counts::StrategySlotCounts
    memory::MemorySystem{Matrix{Int8}, Vector{Int}}
end

function _require_simulation_seed(seed::Union{Int, Nothing})
    seed === nothing &&
        throw(
        ArgumentError(
            "run_simulation requires a seed; pass `run_simulation(config; seed = 1234)` or set `SimConfig(random_seed = 1234)`. " *
                "For a random seed, generate it explicitly, e.g. `seed = rand(Random.RandomDevice(), Int)`",
        ),
    )
    return seed
end

"""
    run_simulation(config::SimConfig;
                   seed::Union{Int,Nothing}=config.random_seed,
                   track_callback=nothing,
                   track_interval::Int=1000) -> TrialResult

Run one trial from `seed` and return that seed, the stopping-step memory
counts, and the memory itself. `seed` must be set via the keyword or
`SimConfig.random_seed`; otherwise `ArgumentError`.
This function does not test whether the process has converged.

Each agent plays a best response to the mean payoff over the memory it reads.
Strategies whose mean payoffs lie within `1e-10` of the best count as tied, and
one of them is drawn with equal probability. If that memory is empty, a playable
strategy is drawn with equal probability.

Random choices use a trial-local `Xoshiro(seed)`; the caller's default RNG is
not modified.

`track_callback` is `track_callback(step, memory, config, population)`.
Matching rules and strategy overrides may change `memory`, but not `population` or `config`.
"""
function run_simulation(
        config::SimConfig;
        seed::Union{Int, Nothing} = config.random_seed,
        track_callback = nothing,
        track_interval::Int = 1000,
    )
    seed = _require_simulation_seed(seed)
    rng = Random.Xoshiro(seed)

    # Initialize simulation state
    population = AgentPopulation(config, rng)
    memory = MemorySystem(config)
    initial_memory!(config.initial_memory, memory, population, config, rng)

    best = BestResponses(config)
    tracked = MemorySystem(memory, best.num_optimal)

    # Run interactions
    for step in 1:config.steps_per_initialization
        pairs = match_agents(config.matching, step, tracked, population, config, rng)
        for (a1, a2) in pairs
            agent1 = population.agents[a1]
            agent2 = population.agents[a2]

            strategy1 = _choose_strategy!(best, memory, agent1, agent2, config, rng)
            strategy2 = _choose_strategy!(best, memory, agent2, agent1, config, rng)
            # Optional replacement of the two chosen strategies. NoOverride leaves them unchanged.
            strategy1, strategy2 = override_strategies(
                config.strategy_override,
                strategy1,
                strategy2,
                agent1,
                agent2,
                step,
                tracked,
                population,
                config,
            )
            if !(config.strategy_override isa NoOverride && config.matching isa OnePair)
                _assert_override_playable(agent1, strategy1, config.game)
                _assert_override_playable(agent2, strategy2, config.game)
            end

            # Each agent records the opponent's strategy.
            if _record_observation!(memory, agent1.id, strategy2, agent2.group, config)
                best.num_optimal[_response_column(agent1, agent2.group), agent1.id] = 0
            end
            if _record_observation!(memory, agent2.id, strategy1, agent1.group, config)
                best.num_optimal[_response_column(agent2, agent1.group), agent2.id] = 0
            end
        end

        # Always pass population; callers that do not need it ignore the 4th argument.
        if track_callback !== nothing && step % track_interval == 0
            track_callback(step, memory, config, population)
            fill!(best.num_optimal, 0)   # the callback may have changed the memory
        end
    end

    return TrialResult(seed, count_final_strategies(memory, config), memory)
end

"""
    _record_observation!(mem, receiver_id, strategy, opponent_group, config)

Write the opponent's strategy into the receiver's group memory and common memory.

`strategy` is an index of `U`. Returns whether the group memory changed.
"""
function _record_observation!(
        mem::MemorySystem,
        receiver_id::Int,
        strategy::Int8,
        opponent_group::Int8,
        config::SimConfig,
    )
    changed = if opponent_group == GROUP_A
        _push_memory!(
            mem.group_a_memories,
            mem.group_a_idx,
            receiver_id,
            strategy,
            config.memory_length_for_group_a,
        )
    else
        _push_memory!(
            mem.group_b_memories,
            mem.group_b_idx,
            receiver_id,
            strategy,
            config.memory_length_for_group_b,
        )
    end
    _push_memory!(
        mem.common_memories,
        mem.common_idx,
        receiver_id,
        strategy,
        config.common_memory_length,
    )
    return changed
end
