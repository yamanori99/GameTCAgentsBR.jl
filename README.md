# GameTCAgentsBR.jl

[English](README.md) | [日本語](README.ja.md)

[![Test](https://img.shields.io/github/actions/workflow/status/yamanori99/GameTCAgentsBR.jl/ci.yml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=Test)](https://github.com/yamanori99/GameTCAgentsBR.jl/actions/workflows/ci.yml)
[![Codecov](https://img.shields.io/codecov/c/github/yamanori99/GameTCAgentsBR.jl?style=flat-square&logo=codecov&logoColor=white)](https://codecov.io/gh/yamanori99/GameTCAgentsBR.jl)
[![docs-dev](https://img.shields.io/badge/docs-dev-blue?style=flat-square&logo=gitbook&logoColor=white)](https://yamanori99.github.io/GameTCAgentsBR.jl/dev/)
[![Julia 1.13+](https://img.shields.io/badge/Julia-1.13+-9558B2?style=flat-square&logo=julia&logoColor=white)](https://julialang.org/)
[![code style: runic](https://img.shields.io/badge/code_style-%E1%9A%B1%E1%9A%A2%E1%9A%BE%E1%9B%81%E1%9A%B2-black)](https://github.com/fredrikekre/Runic.jl)

GameTCAgentsBR.jl simulates repeated pairwise games in a finite population.
Each agent records opponents' strategies in a finite memory and can keep separate memories for each opponent type (group).
In each encounter, the agent plays a best response to that memory.

> [!NOTE]
> This package generalizes and extends the model of O'Connor (2017); see that paper for background.
> It accepts any `PairGame` payoff matrix and includes a CLI demo (`demo/run.jl`) of Nash demand games that correspond to settings in the literature.

## Simulation procedure

```txt
PairGame  →  SimConfig                                    src/model.jl
        │
        ▼
run_batch (N trials)                                      src/batch.jl
        │
        │    per trial:
        │         run_simulation                          src/model.jl
        │         │
        │         └──►  step loop:
        │               [1] Pair ──► [2] Strategy ──► [3] Update ──► [4] track_callback
        │         │
        │         ▼
        │         count_final_strategies(memory, config)  ──► memory-slot counts  src/analysis.jl
        │
        ▼
    aggregate  ──►  number of trials with each strategy present
```

## Setup

Julia 1.13 or later is required. Instantiate the environment from the repository root:

```bash
cd GameTCAgentsBR.jl
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

## Basic use

Start Julia in the repository root with `julia --project=.` and run each code block below in a fresh session.

### Trial counts at the stopping step

`run_batch` runs `num_initializations` trials and counts the trials in which each strategy is present in memory at the stopping step.

```julia
using GameTCAgentsBR

game = PairGame(
    ["L", "M", "H"],
    [4.5 4.5 4.5; 5.0 5.0 0.0; 5.5 0.0 0.0],
    1:3,
    1:3,
)

config = SimConfig(
    game = game,
    num_agents = 100,
    group_a_size = 30,
    type_conditioning = ByProbability(),
    type_conditioning_ratio_a = 1.0,
    type_conditioning_ratio_b = 1.0,
    memory_length_for_group_a = 10,
    memory_length_for_group_b = 10,
    common_memory_length = 20,
    initial_memory = EmptyMemory(),
    strategy_override = NoOverride(),
    matching = OnePair(),
    num_initializations = 10_000,
    steps_per_initialization = 50_000,
    random_seed = 42,
)

results = run_batch(config)
println(results.b_remembers_a_trial_count)  # played by A against B
println(results.a_remembers_b_trial_count)  # played by B against A
println(results.a_remembers_a_trial_count)  # within A
println(results.b_remembers_b_trial_count)  # within B
```

Each line gives trial counts in the order of `game.labels` (here L, M, H).
Because several strategies can remain in memory in a single trial, a line's total can exceed `num_initializations`.
`run_batch` does not check whether the population has stopped changing by the stopping step.

### Track one trial

`track_callback` runs every `track_interval` steps. Here it prints the shares of the strategies that Group A would play next against Group B.

```julia
using GameTCAgentsBR
using Random

game = PairGame(
    ["L", "M", "H"],
    [4.5 4.5 4.5; 5.0 5.0 0.0; 5.5 0.0 0.0],
    1:3,
    1:3,
)

config = SimConfig(
    game = game,
    num_agents = 100,
    group_a_size = 30,
    type_conditioning = ByProbability(),
    type_conditioning_ratio_a = 1.0,
    type_conditioning_ratio_b = 1.0,
    memory_length_for_group_a = 10,
    memory_length_for_group_b = 10,
    common_memory_length = 20,
    initial_memory = EmptyMemory(),
    strategy_override = NoOverride(),
    matching = OnePair(),
    num_initializations = 1,
    steps_per_initialization = 10_000,
    random_seed = 42,
)

rng = Xoshiro(config.random_seed)
function record(step, memory, config, population)
    shares = sample_strategy_shares(memory, config, population, rng; step)
    println(step, " ", shares.group_a_against_group_b)
end
run_simulation(config; seed = config.random_seed, track_callback = record, track_interval = 1_000)
```

### Game definitions

`U[i, j]` is the payoff of a player who plays strategy `i` against strategy `j`. Labels are used only for display. The last two arguments specify which strategies Groups A and B can play.

Here B cannot play H:

```julia
using GameTCAgentsBR

game = PairGame(
    ["L", "M", "H"],
    [
        4.5 4.5 4.5
        5.0 5.0 0.0
        5.5 0.0 0.0
    ],
    1:3,
    1:2,
)
```

Here A plays strategies 1 to 3 and B plays 4 and 5:

```julia
using GameTCAgentsBR

game = PairGame(
    ["a", "b", "c", "d", "e"],
    [
        1.0 0.0 0.0 0.2 0.2
        0.0 1.0 0.0 0.2 0.2
        0.0 0.0 1.0 0.2 0.2
        0.2 0.2 0.2 1.0 0.0
        0.2 0.2 0.2 0.0 1.0
    ],
    1:3,
    4:5,
)
```

## Change the matching rule

To customize matching, define a subtype of `MatchingRule` and a method of `match_agents` that returns the pairs for a single step.

`Round` pairs the entire population in each step; if the population size is odd, one agent sits out. Here each step has 50 encounters, so the number of steps is divided by 50 to keep the total number of encounters the same:

```julia
using GameTCAgentsBR
using Random

struct Round <: MatchingRule end

function GameTCAgentsBR.match_agents(::Round, _step, _memory, population, _config, rng)
    order = randperm(rng, length(population.agents))
    return [(order[i], order[i + 1]) for i in 1:2:(length(order) - 1)]
end

game = PairGame(
    ["L", "M", "H"],
    [4.5 4.5 4.5; 5.0 5.0 0.0; 5.5 0.0 0.0],
    1:3,
    1:3,
)

config = SimConfig(
    game = game,
    num_agents = 100,
    group_a_size = 30,
    type_conditioning = ByProbability(),
    type_conditioning_ratio_a = 1.0,
    type_conditioning_ratio_b = 1.0,
    memory_length_for_group_a = 10,
    memory_length_for_group_b = 10,
    common_memory_length = 20,
    initial_memory = EmptyMemory(),
    strategy_override = NoOverride(),
    matching = Round(),
    num_initializations = 10_000,
    steps_per_initialization = 1_000,
    random_seed = 42,
)

results = run_batch(config)
println(results.b_remembers_a_trial_count)  # played by A against B
println(results.a_remembers_b_trial_count)  # played by B against A
println(results.a_remembers_a_trial_count)  # within A
println(results.b_remembers_b_trial_count)  # within B
```

`SameGroupBias` picks the opponent from the same group with a given probability:

```julia
using GameTCAgentsBR

struct SameGroupBias <: MatchingRule
    probability::Float64
end

function GameTCAgentsBR.match_agents(rule::SameGroupBias, _step, _memory, population, _config, rng)
    agents = population.agents
    a1 = rand(rng, 1:length(agents))
    same = rand(rng) < rule.probability
    pool = [a.id for a in agents if a.id != a1 && (a.group == agents[a1].group) == same]
    isempty(pool) && throw(ArgumentError("SameGroupBias: no partner in the chosen group"))
    return [(a1, rand(rng, pool))]
end

game = PairGame(
    ["L", "M", "H"],
    [4.5 4.5 4.5; 5.0 5.0 0.0; 5.5 0.0 0.0],
    1:3,
    1:3,
)

config = SimConfig(
    game = game,
    num_agents = 100,
    group_a_size = 30,
    type_conditioning = ByProbability(),
    type_conditioning_ratio_a = 1.0,
    type_conditioning_ratio_b = 1.0,
    memory_length_for_group_a = 10,
    memory_length_for_group_b = 10,
    common_memory_length = 20,
    initial_memory = EmptyMemory(),
    strategy_override = NoOverride(),
    matching = SameGroupBias(0.8),
    num_initializations = 10_000,
    steps_per_initialization = 50_000,
    random_seed = 42,
)

results = run_batch(config)
println(results.b_remembers_a_trial_count)  # played by A against B
println(results.a_remembers_b_trial_count)  # played by B against A
println(results.a_remembers_a_trial_count)  # within A
println(results.b_remembers_b_trial_count)  # within B
```

## Change an agent's behavior rule

By default, an agent plays a best response to its memory, or chooses uniformly at random among its playable strategies when the relevant memory is empty. To override the chosen strategies, define a subtype of `StrategyOverride` and a method of `override_strategies`. Each returned strategy must be one that the agent's group can play.

`PlayMWhenEmpty` plays M (`2`) whenever the memory that the agent reads for the current opponent is empty. Empty slots hold `-1`.

```julia
using GameTCAgentsBR

struct PlayMWhenEmpty <: StrategyOverride end

function reads_nothing(memory, agent, opponent)
    a = memory.group_a_memories[agent.id, :]
    b = memory.group_b_memories[agent.id, :]
    slots = !agent.uses_type_conditioning ? [a; b] : opponent.group == GROUP_A ? a : b
    return all(==(-1), slots)
end

function GameTCAgentsBR.override_strategies(
        ::PlayMWhenEmpty, strategy1, strategy2, agent1, agent2, _step, memory, _population, _config,
    )
    reads_nothing(memory, agent1, agent2) && (strategy1 = Int8(2))
    reads_nothing(memory, agent2, agent1) && (strategy2 = Int8(2))
    return strategy1, strategy2
end

game = PairGame(
    ["L", "M", "H"],
    [4.5 4.5 4.5; 5.0 5.0 0.0; 5.5 0.0 0.0],
    1:3,
    1:3,
)

config = SimConfig(
    game = game,
    num_agents = 100,
    group_a_size = 30,
    type_conditioning = ByProbability(),
    type_conditioning_ratio_a = 1.0,
    type_conditioning_ratio_b = 1.0,
    memory_length_for_group_a = 10,
    memory_length_for_group_b = 10,
    common_memory_length = 20,
    initial_memory = EmptyMemory(),
    strategy_override = PlayMWhenEmpty(),
    matching = OnePair(),
    num_initializations = 10_000,
    steps_per_initialization = 50_000,
    random_seed = 42,
)

results = run_batch(config)
println(results.b_remembers_a_trial_count)  # played by A against B
println(results.a_remembers_b_trial_count)  # played by B against A
println(results.a_remembers_a_trial_count)  # within A
println(results.b_remembers_b_trial_count)  # within B
```

## `demo/`

`demo/run.jl` runs Nash demand games (L from 0.5 to 4.5) with 20 agents and 10,000 steps. `counts` prints trial counts, and `traj` plots strategy shares over a single trial.

```bash
julia --project=demo demo/run.jl l45 counts
julia --project=demo demo/run.jl --help
```

## Tests

```bash
julia --project=. -e 'using Pkg; Pkg.test()'
./.github/jetls-check.sh
```

## References

If you use this package, please also cite the works below.

1. O'Connor, C. (2017). The cultural Red King effect. *The Journal of Mathematical Sociology*, 41(3), 155–171. [https://doi.org/10.1080/0022250X.2017.1335723](https://doi.org/10.1080/0022250X.2017.1335723)
2. O'Connor, C. (2019). *The Origins of Unfairness: Social Categories and Cultural Evolution*. Oxford University Press.
3. Bruner, J. P. (2017). Minority (dis)advantage in population games. *Synthese*, 196(1), 413–427. [https://doi.org/10.1007/s11229-017-1487-8](https://doi.org/10.1007/s11229-017-1487-8)
4. Cochran, C., & O'Connor, C. (2019). Inequality and inequity in the emergence of conventions. *Politics, Philosophy & Economics*, 18(3), 264–281. [https://doi.org/10.1177/1470594X19828371](https://doi.org/10.1177/1470594X19828371)
