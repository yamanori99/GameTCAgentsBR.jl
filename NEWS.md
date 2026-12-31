# Release notes

## 0.4.1

- **`run_batch`**: raises an `ArgumentError` when `trial_seeds` has duplicates.

## 0.4.0

- **`run_simulation`**: best responses are computed again only when a memory they depend on changes. The same seed gives the same trial as in 0.3.0. Matching rules and strategy overrides may change `memory`, but not `population` or `config`. The `memory` they get holds wrapper arrays, not `Matrix{Int8}`. A write position out of range raises a `BoundsError`.
- **`match_agents`**: the method for `OnePair` returns a tuple holding the pair, not a `Vector`. Custom matching rules may still return a `Vector`.
- **`MemorySystem`**: the type has two parameters, `MemorySystem{M, V}`, instead of none. `MemorySystem(config)` and methods that take a `MemorySystem` work as before.
- **`demo/run.jl`**: the cases run 10,000 steps per trial instead of 5,000.

## 0.3.0

- **`SimConfig`**: the type has four parameters, `SimConfig{O, M, T, I}`, instead of two (breaking for code that names them). Calls of `SimConfig(; ...)` written for 0.2.0 run unchanged and give the same results.
- **`SimConfig`**: new optional keyword `type_conditioning` (a `TypeConditioningRule`). The default `ByProbability()` is the behaviour of 0.2.0, with the same random stream. `ByCount(a, b)` fixes the number of type-conditioning agents in Group A and Group B.
- **`SimConfig`**: new optional keyword `initial_memory` (an `InitialMemoryRule`). The default `EmptyMemory()` is the behaviour of 0.2.0, with the same random stream. `UniformMemory()` fills every slot of the memories that choices read with a strategy drawn with equal probability.

## 0.2.0

### Fail closed (explicit configuration)

- **`SimConfig`**: `num_agents`, `group_a_size`, the type-conditioning ratios, memory lengths, trial count, and steps have no defaults; omitting one raises `ArgumentError`. Only `strategy_override` (`NoOverride()`), `matching` (`OnePair()`), and `random_seed` (`nothing`) may be omitted.
- **`SimConfig`**: `group_a_ratio` is removed. Set `group_a_size`, the number of agents in Group A, e.g. `group_a_size = round(Int, 0.3 * num_agents)`.
- **`SimConfig`**: the `num_strategies` field is removed. Use `num_strategies(config)`.
- **`PairGame`**: only `PairGame(labels, U, play_a, play_b)` remains; other forms raise `MethodError`. Pass `1:n` for a group that can play every strategy.
- **`count_final_strategies`**: strategy codes out of range raise `ArgumentError`. Empty slots (`-1`) are still ignored.

### Payoffs and analysis

- **`compute_payoff_outcome`**: `advantage` is `:balanced`, `:payoff_a_higher`, or `:payoff_b_higher` instead of `:fair`, `:a_advantage`, or `:b_advantage`. `PAYOFF_BALANCE_REL_TOL` (`0.01`) names the balance band.
- **`compute_payoff_outcome`**: when a count vector sums to zero, `payoff_*` and `advantage` are `missing` and `missing_reason` is `:empty_strategy_counts`, instead of `NaN` and `:unknown`. Otherwise `missing_reason` is `missing`.
- **`compute_payoff_outcome`**: count vectors whose length does not match a square payoff matrix raise `ArgumentError`.
- **`compute_payoff_outcome`**: the result no longer has `L_value`. Use `payoff_matrix[1, 1]`.
- **`compute_payoff_outcome`**: a total payoff of zero is detected exactly (`iszero`), not approximately.

### Errors and demo CLI

- **Errors**: validation messages name the field and how to fix it. `run_batch` raises `ArgumentError`, not `ErrorException`, when the length of `trial_seeds` does not match.
- **`demo/run.jl`**: without arguments it prints the usage to stderr and exits with code 2. `-h` and `--help` print it to stdout and exit with 0; usage errors print a hint to stderr and exit with 2.
- **`demo/run.jl`**: the mode `trajectory` is removed. Use `traj`.
- **`demo/run.jl`**: undefined payoff gaps in a trajectory are `missing` with a reason, not `0.0`.
- **`demo/run.jl`**: `effective_traj_interval` raises `ArgumentError` when `samples <= 0`.

### RNG, matching, and overrides

- **`PairGame`**: more than 127 strategies raise `ArgumentError`.
- **`run_simulation`**: uses its own `Xoshiro(seed)` and leaves the caller's default RNG unchanged. The same seed gives other trials than in 0.1.x.
- **`match_agents`**: gets a sixth argument, `rng::AbstractRNG`. Add it to the methods of your own `MatchingRule`; without it a trial raises `MethodError`.
- **`AgentPopulation`**: `AgentPopulation(config)` is removed. Use `AgentPopulation(config, rng)`.
- **`determine_strategy`**: `rng` is required.
- **`sample_strategy_shares`**: `rng` is required, e.g. `sample_strategy_shares(memory, config, population, rng; step)`.
- **`run_simulation`**: raises `ArgumentError` when neither `seed` nor `config.random_seed` is set, instead of drawing a seed.
- **`run_batch`**: raises `ArgumentError` when neither `trial_seeds` nor `config.random_seed` is set.
- **`override_strategies`**: each returned strategy must be one that the agent's group can play (`playable_A` / `playable_B`); otherwise `run_simulation` and `sample_strategy_shares` raise `ArgumentError`.

## 0.1.2

- Group A is never larger than Group B.
- With `group_a_ratio = 0.5` and an odd number of agents, the groups cannot be equal: Group A is one agent smaller, and a warning is printed (once per session). Even populations, and any other ratio, match 0.1.1.
- The only trial-result change from 0.1.1 is the odd 50/50 case with 3, 7, 11, ... agents (for 7 agents, Group A was 4 and is now 3). With 5, 9, 13, ... agents the sizes are unchanged; only the warning is new.
- A `SimConfig` that could not run correctly now raises `ArgumentError` when you construct it: one agent, a `group_a_size` that does not match `group_a_ratio`, or a `num_strategies` that does not match the game. Previously these either failed later in the trial or ran with inconsistent sizes or counts.
