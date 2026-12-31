"""
GameTCAgentsBR.jl — simulation of repeated pairwise play in a finite population.

Each agent records opponent strategies in a finite memory and can keep a separate
memory for each opponent group. A run takes a `PairGame` and a `SimConfig`.
`run_simulation` returns a `TrialResult`. `run_batch` returns
trial counts and each `TrialResult`. Any square payoff `PairGame` is supported;
the CLI demo (`demo/run.jl`) runs Nash demand games.
See the README for complete examples.

# Extended From

This implementation builds upon the following works (in order of importance):

1. O'Connor, C. (2017). The cultural Red King effect. The Journal of Mathematical Sociology, 41(3), 155–171.
   https://doi.org/10.1080/0022250X.2017.1335723
   ** Primary code base (code provided by the author) **

2. O'Connor, C. (2019). The Origins of Unfairness: Social Categories and Cultural Evolution.
   Oxford University Press. (Theoretical foundation)

3. Bruner, J. P. (2017). Minority (dis)advantage in population games. Synthese, 196(1), 413–427.
   https://doi.org/10.1007/s11229-017-1487-8
   (Cultural Red King effect - evolutionary game theory)

4. Cochran, C., & O'Connor, C. (2019). Inequality and inequity in the emergence of conventions.
   Politics, Philosophy & Economics, 18(3), 264–281.
   https://doi.org/10.1177/1470594X19828371
   (Implementation reference - ABM for demand-style games)

# Public surface

Experiments vary conditions through `PairGame` and `SimConfig`, run them with
`run_simulation` and `run_batch`, and observe each `TrialResult` plus
`count_final_strategies` and `compute_payoff_outcome`.
"""
module GameTCAgentsBR

using ArgCheck
using Random

include("model.jl")
include("batch.jl")
include("analysis.jl")

# model.jl
export PairGame, SimConfig, num_strategies
export GROUP_A, GROUP_B
export Agent, AgentPopulation
export MemorySystem
export NoOverride, StrategyOverride, override_strategies
export MatchingRule, OnePair, match_agents
export ByCount, ByProbability, TypeConditioningRule, type_conditioning_flags
export EmptyMemory, InitialMemoryRule, UniformMemory, initial_memory!
export TrialResult, run_simulation

# batch.jl
export run_batch

# analysis.jl
export count_final_strategies
export compute_payoff_outcome
export sample_strategy_shares

end # module GameTCAgentsBR
