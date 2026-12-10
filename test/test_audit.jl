# Implementation audit (branch test/implementation-audit). No source is changed here.
# Checks: memory update (in-group / out-group, ring length, empty start), type conditioning
# reading, best response by hand, pair selection, the two ends (r = 0 and r = 1), and seeds.
# Known gaps are recorded as @test_broken.

using GameTCAgentsBR: Agent, AgentPopulation, MemorySystem, NoOverride, OnePair,
    PairGame, SimConfig, StrategyOverride, _derive_trial_seeds, _push_memory!,
    _record_observation!, determine_strategy, match_agents, run_batch, run_simulation
using Random: Xoshiro

# Fixed strategies for the encounter, so memory contents are known exactly.
struct AuditFixedPlay <: StrategyOverride
    s1::Int8
    s2::Int8
end

function override_strategies(o::AuditFixedPlay, _s1, _s2, _a1, _a2, _step, _mem, _pop, _cfg)
    return o.s1, o.s2
end

# Paper payoff (L = 4, H = 6): row = own strategy (L, M, H), column = opponent strategy.
const AUDIT_U = [4.0 4.0 4.0; 5.0 5.0 0.0; 6.0 0.0 0.0]
const AUDIT_GAME = PairGame(["L", "M", "H"], AUDIT_U, 1:3, 1:3)

audit_cfg(; game = AUDIT_GAME, kw...) = test_sim_config(; game, kw...)

# A memory with one row per agent; bank contents are set by the caller.
function audit_memory(cfg)
    return MemorySystem(cfg)
end

@testset "audit 1: memory update" begin
    @testset "empty start" begin
        cfg = audit_cfg(num_agents = 4, group_a_size = 2)
        mem = audit_memory(cfg)
        @test all(==(MEMORY_PLACEHOLDER), mem.group_a_memories)
        @test all(==(MEMORY_PLACEHOLDER), mem.group_b_memories)
        @test all(==(MEMORY_PLACEHOLDER), mem.common_memories)
        @test all(==(1), mem.group_a_idx) && all(==(1), mem.group_b_idx) && all(==(1), mem.common_idx)
    end

    @testset "out-group encounter writes the opponent's strategy to the opponent-group bank" begin
        # Agent 1 (A) meets agent 3 (B). Agent 1 plays L, agent 3 plays H.
        cfg = audit_cfg(
            num_agents = 4, group_a_size = 2, steps_per_initialization = 1,
            matching = FixedPair(1, 3), strategy_override = AuditFixedPlay(Int8(1), Int8(3)),
        )
        res = run_simulation(cfg; seed = 1)
        mem = res.memory
        # Agent 1 records what agent 3 played, in its group-B bank (out-group).
        @test mem.group_b_memories[1, 1] == Int8(3)
        @test all(==(MEMORY_PLACEHOLDER), mem.group_a_memories[1, :])
        # Agent 3 records what agent 1 played, in its group-A bank (out-group).
        @test mem.group_a_memories[3, 1] == Int8(1)
        @test all(==(MEMORY_PLACEHOLDER), mem.group_b_memories[3, :])
        # Both also write the common memory.
        @test mem.common_memories[1, 1] == Int8(3)
        @test mem.common_memories[3, 1] == Int8(1)
        # Bystanders are untouched.
        for id in (2, 4)
            @test all(==(MEMORY_PLACEHOLDER), mem.group_a_memories[id, :])
            @test all(==(MEMORY_PLACEHOLDER), mem.group_b_memories[id, :])
            @test all(==(MEMORY_PLACEHOLDER), mem.common_memories[id, :])
        end
    end

    @testset "in-group encounter writes to the group-A bank for both agents" begin
        cfg = audit_cfg(
            num_agents = 4, group_a_size = 2, steps_per_initialization = 1,
            matching = FixedPair(1, 2), strategy_override = AuditFixedPlay(Int8(2), Int8(3)),
        )
        mem = run_simulation(cfg; seed = 1).memory
        @test mem.group_a_memories[1, 1] == Int8(3)
        @test mem.group_a_memories[2, 1] == Int8(2)
        @test all(==(MEMORY_PLACEHOLDER), mem.group_b_memories[1, :])
        @test all(==(MEMORY_PLACEHOLDER), mem.group_b_memories[2, :])
    end

    @testset "ring: a length-3 bank keeps the newest 3 and drops the oldest" begin
        mem = fill(MEMORY_PLACEHOLDER, 1, 3)
        idx = [1]
        for s in Int8[1, 2, 3]
            _push_memory!(mem, idx, 1, s, 3)
        end
        @test sort(mem[1, :]) == Int8[1, 2, 3]
        _push_memory!(mem, idx, 1, Int8(4), 3)
        @test sort(mem[1, :]) == Int8[2, 3, 4]   # 1 (oldest) was dropped
        _push_memory!(mem, idx, 1, Int8(5), 3)
        @test sort(mem[1, :]) == Int8[3, 4, 5]   # 2 (now oldest) was dropped
    end

    @testset "length 10 keeps the last 10 observations per bank, 20 in common" begin
        cfg = audit_cfg(num_agents = 4, group_a_size = 2)
        mem = audit_memory(cfg)
        seq = Int8[1, 2, 3, 1, 2, 3, 1, 2, 3, 1, 2, 3]   # 12 observations
        for s in seq
            _record_observation!(mem, 1, s, GROUP_B, cfg)
        end
        # Last 10 observations are seq[3:12] = 3,1,2,3,1,2,3,1,2,3
        bank = mem.group_b_memories[1, :]
        @test count(==(Int8(1)), bank) == 3
        @test count(==(Int8(2)), bank) == 3
        @test count(==(Int8(3)), bank) == 4
        @test all(!=(MEMORY_PLACEHOLDER), bank)
        @test all(==(MEMORY_PLACEHOLDER), mem.group_a_memories[1, :])
        # Common memory holds all 12 (length 20), none overwritten.
        @test count(!=(MEMORY_PLACEHOLDER), mem.common_memories[1, :]) == 12
    end
end

@testset "audit 2: which memory each agent type reads" begin
    cfg = audit_cfg(num_agents = 4, group_a_size = 2)
    mem = audit_memory(cfg)
    # Agent 1 (A) remembers against A: L, L, L. Against B: H.
    mem.group_a_memories[1, 1:3] .= Int8(1)
    mem.group_b_memories[1, 1] = Int8(3)
    payoffs = zeros(3)
    opt = Vector{Int}(undef, 3)
    agent1_tc = Agent(1, GROUP_A, true)
    agent1_pooled = Agent(1, GROUP_A, false)
    agent_b = Agent(3, GROUP_B, true)
    agent_a = Agent(2, GROUP_A, true)

    # Type-conditioning agent vs B reads only the B bank (H): L 4, M 0, H 0 -> L.
    s, n_opt, has = determine_strategy(mem, agent1_tc, agent_b, cfg, payoffs, opt, Xoshiro(1))
    @test (s, n_opt, has) == (Int8(1), 1, true)

    # Type-conditioning agent vs A reads only the A bank (LLL): H 6 is best -> H.
    s, n_opt, has = determine_strategy(mem, agent1_tc, agent_a, cfg, payoffs, opt, Xoshiro(1))
    @test (s, n_opt, has) == (Int8(3), 1, true)

    # Pooled agent reads both banks, 4 observations (LLL and H), whatever the opponent group:
    # L (4*3+4)/4 = 4, M (5*3+0)/4 = 3.75, H (6*3+0)/4 = 4.5 -> H.
    s, n_opt, has = determine_strategy(mem, agent1_pooled, agent_b, cfg, payoffs, opt, Xoshiro(1))
    @test (s, n_opt, has) == (Int8(3), 1, true)
    @test payoffs[1] ≈ 4.0 && payoffs[2] ≈ 3.75 && payoffs[3] ≈ 4.5
    s, n_opt, has = determine_strategy(mem, agent1_pooled, agent_a, cfg, payoffs, opt, Xoshiro(1))
    @test (s, n_opt, has) == (Int8(3), 1, true)

    # Empty memory: uniform over the playable set, has_memory false.
    empty_mem = audit_memory(cfg)
    s, n_opt, has = determine_strategy(empty_mem, agent1_tc, agent_b, cfg, payoffs, opt, Xoshiro(1))
    @test has == false && n_opt == 3
    @test s in Int8[1, 2, 3]
end

@testset "audit 3: best response by hand" begin
    cfg = audit_cfg(num_agents = 4, group_a_size = 2)
    payoffs = zeros(3)
    opt = Vector{Int}(undef, 3)
    agent = Agent(1, GROUP_A, true)
    opp = Agent(3, GROUP_B, true)
    # Each case fills the bank the type-conditioning agent reads (opponent group B).
    function choose(bank)
        mem = audit_memory(cfg)
        for (k, v) in enumerate(bank)
            mem.group_b_memories[1, k] = Int8(v)
        end
        return determine_strategy(mem, agent, opp, cfg, payoffs, opt, Xoshiro(7))
    end

    # Thesis worked example (method section): 8 x Low and 2 x Med remembered against A.
    # L (4*8+4*2)/10 = 4.0, M (5*8+5*2)/10 = 5.0, H (6*8+0*2)/10 = 4.8 -> Med.
    let mem = audit_memory(cfg), payoffs2 = zeros(3)
        for k in 1:8
            mem.group_a_memories[1, k] = Int8(1)
        end
        for k in 9:10
            mem.group_a_memories[1, k] = Int8(2)
        end
        same_group = Agent(2, GROUP_A, true)
        @test determine_strategy(mem, agent, same_group, cfg, payoffs2, opt, Xoshiro(3)) == (Int8(2), 1, true)
        @test payoffs2 ≈ [4.0, 5.0, 4.8]
    end

    # {L, L, L, M}: L 4, M (5*3+5)/4 = 5, H (6*3+0)/4 = 4.5 -> M
    @test choose([1, 1, 1, 2]) == (Int8(2), 1, true)
    @test payoffs ≈ [4.0, 5.0, 4.5]

    # {L, H}: L (4+4)/2 = 4, M (5+0)/2 = 2.5, H (6+0)/2 = 3 -> L
    @test choose([1, 3]) == (Int8(1), 1, true)

    # {L, L, H}: L (4+4+4)/3 = 4, M (5+5+0)/3, H (6+6+0)/3 = 4 -> tie of L and H (exact)
    s, n_opt, _ = choose([1, 1, 3])
    @test n_opt == 2
    @test s in Int8[1, 3]
    @test payoffs[1] ≈ 4.0 && payoffs[3] ≈ 4.0

    # Uniform choice among the tie (multi-trial).
    rng = Xoshiro(99)
    draws = 20_000
    counts = zeros(Int, 3)
    tie_mem = audit_memory(cfg)
    for (k, v) in enumerate([1, 1, 3])
        tie_mem.group_b_memories[1, k] = Int8(v)
    end
    for _ in 1:draws
        s, _, _ = determine_strategy(tie_mem, agent, opp, cfg, payoffs, opt, rng)
        counts[Int(s)] += 1
    end
    @test counts[2] == 0
    @test isapprox(counts[1] / draws, 0.5; atol = 0.02)
    @test isapprox(counts[3] / draws, 0.5; atol = 0.02)
end

@testset "audit 3b: PAYOFF_TIE_EPS is an absolute tolerance on the averages" begin
    # Two strategies whose averages differ by 5e-11 (< 1e-10): a tie.
    U_close = [1.0 0.0; 1.0 + 5.0e-11 0.0]
    game2 = PairGame(["a", "b"], U_close, 1:2, 1:2)
    cfg2 = audit_cfg(game = game2, num_agents = 4, group_a_size = 2)
    mem = audit_memory(cfg2)
    mem.group_b_memories[1, 1] = Int8(1)
    payoffs = zeros(2)
    opt = Vector{Int}(undef, 2)
    agent = Agent(1, GROUP_A, true)
    opp = Agent(3, GROUP_B, true)
    _, n_close, _ = determine_strategy(mem, agent, opp, cfg2, payoffs, opt, Xoshiro(1))
    @test n_close == 2

    # Differ by 2e-10 (> 1e-10): strictly better strategy, no tie.
    U_far = [1.0 0.0; 1.0 + 2.0e-10 0.0]
    game3 = PairGame(["a", "b"], U_far, 1:2, 1:2)
    cfg3 = audit_cfg(game = game3, num_agents = 4, group_a_size = 2)
    mem3 = audit_memory(cfg3)
    mem3.group_b_memories[1, 1] = Int8(1)
    s3, n_far, _ = determine_strategy(mem3, agent, opp, cfg3, payoffs, opt, Xoshiro(1))
    @test n_far == 1
    @test s3 == Int8(2)
end

@testset "audit 4: pair selection" begin
    N = 10
    k = 3   # Group A size
    cfg = audit_cfg(num_agents = N, group_a_size = k)
    rng = Xoshiro(2024)
    population = AgentPopulation(cfg, rng)
    mem = audit_memory(cfg)
    draws = 200_000
    aa = 0
    mixed = 0
    bb = 0
    first_count = zeros(Int, N)
    second_count = zeros(Int, N)
    same = 0
    one_pair = true
    for step in 1:draws
        pairs = match_agents(OnePair(), step, mem, population, cfg, rng)
        one_pair &= length(pairs) == 1
        a1, a2 = only(pairs)
        same += a1 == a2
        first_count[a1] += 1
        second_count[a2] += 1
        g1 = population.agents[a1].group
        g2 = population.agents[a2].group
        if g1 == GROUP_A && g2 == GROUP_A
            aa += 1
        elseif g1 == GROUP_B && g2 == GROUP_B
            bb += 1
        else
            mixed += 1
        end
    end
    @test one_pair                       # exactly one pair per step
    @test same == 0                      # never the same agent twice
    # Expected unordered pair shares from the group ratio (k of N in A):
    #   AA = k(k-1)/(N(N-1)), BB = (N-k)(N-k-1)/(N(N-1)), mixed = 2k(N-k)/(N(N-1))
    @test isapprox(aa / draws, k * (k - 1) / (N * (N - 1)); atol = 0.005)
    @test isapprox(bb / draws, (N - k) * (N - k - 1) / (N * (N - 1)); atol = 0.005)
    @test isapprox(mixed / draws, 2k * (N - k) / (N * (N - 1)); atol = 0.005)
    # Each agent is the first or second member with probability 1/N.
    @test maximum(abs.(first_count ./ draws .- 1 / N)) < 0.005
    @test maximum(abs.(second_count ./ draws .- 1 / N)) < 0.005
end

@testset "audit 5: the two ends of r" begin
    @testset "r = 0: no agent is type-conditioning (any seed)" begin
        for seed in 1:20
            cfg = audit_cfg(
                num_agents = 50, group_a_size = 15,
                type_conditioning_ratio_a = 0.0, type_conditioning_ratio_b = 0.0,
            )
            pop = AgentPopulation(cfg, Xoshiro(seed))
            @test !any(a -> a.uses_type_conditioning, pop.agents)
        end
    end

    @testset "r = 1: every agent is type-conditioning (any seed)" begin
        for seed in 1:20
            cfg = audit_cfg(
                num_agents = 50, group_a_size = 15,
                type_conditioning_ratio_a = 1.0, type_conditioning_ratio_b = 1.0,
            )
            pop = AgentPopulation(cfg, Xoshiro(seed))
            @test all(a -> a.uses_type_conditioning, pop.agents)
        end
    end

    @testset "r = 0 trial equals an all-pooled trial (ratio 1e-300 draws no type conditioning)" begin
        base = (num_agents = 20, group_a_size = 6, steps_per_initialization = 2000, random_seed = nothing)
        zero = audit_cfg(; base..., type_conditioning_ratio_a = 0.0, type_conditioning_ratio_b = 0.0)
        tiny = audit_cfg(; base..., type_conditioning_ratio_a = 1.0e-300, type_conditioning_ratio_b = 1.0e-300)
        for seed in 1:5
            r0 = run_simulation(zero; seed)
            rt = run_simulation(tiny; seed)
            @test r0.counts == rt.counts
            @test r0.memory.group_a_memories == rt.memory.group_a_memories
            @test r0.memory.group_b_memories == rt.memory.group_b_memories
        end
    end
end

@testset "audit 7: seeds and repeatability" begin
    cfg = audit_cfg(num_agents = 10, group_a_size = 3, num_initializations = 10_000, steps_per_initialization = 50, random_seed = 42)
    seeds = _derive_trial_seeds(cfg, nothing)
    @test length(seeds) == 10_000
    @test length(unique(seeds)) == 10_000
    @test seeds == _derive_trial_seeds(cfg, nothing)                       # same base, same list
    other = audit_cfg(num_agents = 10, group_a_size = 3, num_initializations = 10_000, steps_per_initialization = 50, random_seed = 43)
    @test isempty(intersect(seeds, _derive_trial_seeds(other, nothing)))  # different base, no shared seed

    # First draws of each trial stream are distinct (no two trials start from the same stream).
    heads = [rand(Xoshiro(s), UInt64) for s in seeds[1:2000]]
    @test length(unique(heads)) == 2000

    # Same config, same seed: identical result. Different seeds: different results.
    cfg2 = audit_cfg(
        num_agents = 20, group_a_size = 6, num_initializations = 30,
        steps_per_initialization = 500, random_seed = 7,
    )
    a = run_batch(cfg2)
    b = run_batch(cfg2)
    @test a.a_remembers_b_trial_count == b.a_remembers_b_trial_count
    @test [t.seed for t in a.trials] == [t.seed for t in b.trials]
    @test [t.memory.group_b_memories for t in a.trials] == [t.memory.group_b_memories for t in b.trials]
    @test length(unique(t.seed for t in a.trials)) == 30
    @test length(unique(hash(t.memory.group_b_memories) for t in a.trials)) > 1

    # A duplicated trial seed silently gives two identical trials. Not rejected (gap).
    dup = audit_cfg(num_agents = 6, group_a_size = 2, num_initializations = 2, steps_per_initialization = 20, random_seed = 1)
    rejected = try
        run_batch(dup; trial_seeds = [5, 5])
        false
    catch
        true
    end
    @test_broken rejected
end
