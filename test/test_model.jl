# Tests for model types and one trial.

using GameTCAgentsBR:
    GROUP_A,
    GROUP_B,
    MEMORY_PLACEHOLDER,
    PAYOFF_TIE_EPS,
    _add_remembered_payoffs!,
    _push_memory!,
    _record_observation!,
    assign_groups,
    determine_strategy,
    num_strategies
using Random: Xoshiro

function _average_config(U; play_a = 1:3, play_b = 1:3)
    game = PairGame(["a", "b", "c"], U, play_a, play_b)
    return test_sim_config(
        game = game, num_agents = 2, group_a_size = 1,
        memory_length_for_group_a = 4,
        memory_length_for_group_b = 4,
        common_memory_length = 4,
    )
end

function _remembered_payoffs(config, mem, agent, opponent, rng)
    n = num_strategies(config)
    means = zeros(n)
    optimal = Vector{Int}(undef, n)
    chosen, n_opt, saw_memory = determine_strategy(
        mem, agent, opponent, config, means, optimal, rng,
    )
    return chosen, n_opt, saw_memory, means
end

# One trial that computes the best responses from the whole memory at every encounter.
function _recomputed_memory(config, seed)
    rng = Xoshiro(seed)
    population = AgentPopulation(config, rng)
    memory = initial_memory!(config.initial_memory, MemorySystem(config), population, config, rng)
    payoffs, optimal = zeros(num_strategies(config)), zeros(Int, num_strategies(config))
    for step in 1:config.steps_per_initialization
        one, two = population.agents[collect(only(match_agents(config.matching, step, memory, population, config, rng)))]
        play_one, _, _ = determine_strategy(memory, one, two, config, payoffs, optimal, rng)
        play_two, _, _ = determine_strategy(memory, two, one, config, payoffs, optimal, rng)
        _record_observation!(memory, one.id, play_two, two.group, config)
        _record_observation!(memory, two.id, play_one, one.group, config)
    end
    return memory
end

@testset "Model" begin
    @testset "SimConfig" begin
        @testset "Required keywords" begin
            @test_throws ArgumentError SimConfig()
            err = @test_throws ArgumentError SimConfig(game = TEST_GAME)
            @test occursin("num_agents", string(err.value))
            config = test_sim_config(num_agents = 100, group_a_size = 30)
            @test config.strategy_override isa NoOverride
            @test config.matching isa OnePair
            @test isconcretetype(typeof(config))
            @test isconcretetype(fieldtype(typeof(config), :strategy_override))
            @test isconcretetype(fieldtype(typeof(config), :matching))
            @test isconcretetype(fieldtype(TrialResult, :counts))
            @test config.random_seed === nothing
            @test num_strategies(config) == 3
            @test num_strategies(test_sim_config(game = pairgame([1.0 2.0; 3.0 4.0]))) == 2
        end

        @testset "Validation" begin
            @test_throws ArgumentError test_sim_config(num_agents = 0, group_a_size = 0)
            @test_throws ArgumentError test_sim_config(num_agents = 1, group_a_size = 0)
            @test_throws ArgumentError test_sim_config(type_conditioning_ratio_a = -0.1)
            @test_throws ArgumentError test_sim_config(type_conditioning_ratio_b = 1.1)
            @test_throws ArgumentError test_sim_config(memory_length_for_group_a = 0)
            @test_throws ArgumentError test_sim_config(memory_length_for_group_b = 0)
            @test_throws ArgumentError test_sim_config(common_memory_length = 0)
            @test_throws ArgumentError test_sim_config(num_initializations = 0)
            @test_throws ArgumentError test_sim_config(steps_per_initialization = 0)
            @test_throws ArgumentError test_sim_config(num_agents = 10, group_a_size = -1)
            @test_throws ArgumentError test_sim_config(num_agents = 10, group_a_size = 6)
            @test_throws ArgumentError test_sim_config(num_agents = 5, group_a_size = 3)
            @test_throws ArgumentError test_sim_config(num_agents = 10, group_a_size = 10)

            config0 = test_sim_config(num_agents = 10, group_a_size = 0)
            @test all(==(GROUP_B), assign_groups(config0))

            config_half = test_sim_config(num_agents = 100, group_a_size = 50)
            @test config_half.group_a_size == 50
            config_odd = test_sim_config(num_agents = 7, group_a_size = 3)
            @test config_odd.group_a_size == 3
            config_tie = test_sim_config(num_agents = 5, group_a_size = 2)
            @test config_tie.group_a_size == 2
        end

        @testset "Payoff matrix sizes" begin
            @test_throws ArgumentError PairGame(["1", "2"], [1.0 2.0 3.0; 4.0 5.0 6.0], 1:2, 1:2)
            @test_throws ArgumentError PairGame(["L", "M", "H"], ones(3, 3), [1, 2, 3], Int[])
            restricted = PairGame(["L", "M", "H"], ones(3, 3), [1, 2, 3], [1, 2])
            @test restricted.playable_B == [1, 2]
            config = test_sim_config(game = restricted, num_agents = 4, group_a_size = 2)
            @test num_strategies(config) == 3
        end

        @testset "Int8 strategy limit" begin
            labels127 = string.(1:127)
            @test PairGame(labels127, ones(127, 127), 1:127, 1:127) isa PairGame
            labels128 = string.(1:128)
            @test_throws ArgumentError PairGame(labels128, ones(128, 128), 1:128, 1:128)
        end
    end

    @testset "AgentPopulation" begin
        config = test_sim_config(num_agents = 100, group_a_size = 30)
        pop = AgentPopulation(config, Xoshiro(1))
        @test length(pop.agents) == 100
        @test pop.group_a_indices == collect(1:30)
        @test pop.group_b_indices == collect(31:100)
        @test [a.group for a in pop.agents] == assign_groups(config)
        @test all(a.id == i for (i, a) in enumerate(pop.agents))

        all_tc = AgentPopulation(test_sim_config(num_agents = 20), Xoshiro(1))
        @test all(a.uses_type_conditioning for a in all_tc.agents)

        none_tc = AgentPopulation(
            test_sim_config(
                num_agents = 20,
                type_conditioning_ratio_a = 0.0, type_conditioning_ratio_b = 0.0,
            ),
            Xoshiro(1),
        )
        @test all(!a.uses_type_conditioning for a in none_tc.agents)

        by_group = AgentPopulation(
            test_sim_config(
                num_agents = 10, group_a_size = 4,
                type_conditioning_ratio_a = 1.0, type_conditioning_ratio_b = 0.0,
            ),
            Xoshiro(1),
        )
        @test all(a.uses_type_conditioning for a in by_group.agents if a.group == GROUP_A)
        @test all(!a.uses_type_conditioning for a in by_group.agents if a.group == GROUP_B)

        # ByCount: exactly that many agents of each group, whatever the seed; which agents depends on the seed.
        by_count = test_sim_config(
            num_agents = 100, group_a_size = 30, type_conditioning = ByCount(29, 67),
            type_conditioning_ratio_a = missing, type_conditioning_ratio_b = missing,
        )
        @test (by_count.type_conditioning_ratio_a, by_count.type_conditioning_ratio_b) == (29 / 30, 67 / 70)
        patterns = map(1:50) do seed
            fixed = AgentPopulation(by_count, Xoshiro(seed))
            @test count(a.uses_type_conditioning for a in fixed.agents if a.group == GROUP_A) == 29
            @test count(a.uses_type_conditioning for a in fixed.agents if a.group == GROUP_B) == 67
            [a.uses_type_conditioning for a in fixed.agents]
        end
        @test length(unique(patterns)) > 40
        @test patterns[7] == [a.uses_type_conditioning for a in AgentPopulation(by_count, Xoshiro(7)).agents]
        @test (@inferred AgentPopulation(by_count, Xoshiro(1))) isa AgentPopulation
        @test_throws ArgumentError test_sim_config(type_conditioning = ByCount(5, 5))   # ratios given too
        @test_throws ArgumentError test_sim_config(
            type_conditioning = ByCount(6, 5), type_conditioning_ratio_a = missing, type_conditioning_ratio_b = missing,
        )
        @test_throws ArgumentError test_sim_config(type_conditioning_ratio_a = missing)

        # One uniform draw per agent. Seed 202 and p = 0.5 yield 520 successes.
        partial = AgentPopulation(
            test_sim_config(
                num_agents = 1000, group_a_size = 500,
                type_conditioning_ratio_a = 0.5, type_conditioning_ratio_b = 0.5,
            ),
            Xoshiro(202),
        )
        tc_count = count(a.uses_type_conditioning for a in partial.agents)
        @test tc_count == 520
        @test [a.uses_type_conditioning for a in partial.agents] == (rng = Xoshiro(202); [rand(rng) < 0.5 for _ in 1:1000])
    end

    @testset "MemorySystem" begin
        config = test_sim_config(
            num_agents = 10,
            memory_length_for_group_a = 5,
            memory_length_for_group_b = 8,
            common_memory_length = 12,
        )
        mem = MemorySystem(config)
        @test size(mem.group_a_memories) == (10, 5)
        @test size(mem.group_b_memories) == (10, 8)
        @test size(mem.common_memories) == (10, 12)
        @test all(mem.group_a_memories .== MEMORY_PLACEHOLDER)
        @test all(mem.group_b_memories .== MEMORY_PLACEHOLDER)
        @test all(mem.common_memories .== MEMORY_PLACEHOLDER)
        @test all(mem.group_a_idx .== 1)

        _record_observation!(mem, 1, Int8(2), GROUP_B, config)
        @test mem.group_b_memories[1, 1] == Int8(2)
        @test mem.common_memories[1, 1] == Int8(2)
        @test all(mem.group_a_memories[1, :] .== MEMORY_PLACEHOLDER)

        ring = MemorySystem(test_sim_config(num_agents = 2, group_a_size = 1, memory_length_for_group_a = 3))
        length_a = 3
        for strategy in Int8[1, 2, 3, 4]
            _push_memory!(ring.group_a_memories, ring.group_a_idx, 1, strategy, length_a)
        end
        @test ring.group_a_memories[1, :] == Int8[4, 2, 3]
        @test ring.group_a_idx[1] == 2

        # EmptyMemory (the default) changes nothing and draws nothing.
        rng = Xoshiro(3)
        @test initial_memory!(EmptyMemory(), mem, AgentPopulation(config, Xoshiro(1)), config, rng) === mem
        @test rand(rng) == rand(Xoshiro(3))

        # UniformMemory: every slot of a group memory holds a strategy that group can play; the common memory,
        # which choices do not read, stays empty; the fill depends on the seed only.
        narrow = PairGame(["s1", "s2", "s3"], TEST_PAYOFF_3, [1, 2], [3])
        uniform = test_sim_config(game = narrow, num_agents = 400, group_a_size = 200, initial_memory = UniformMemory())
        people = AgentPopulation(uniform, Xoshiro(1))
        filled = initial_memory!(UniformMemory(), MemorySystem(uniform), people, uniform, Xoshiro(5))
        @test Set(filled.group_a_memories) == Set(Int8[1, 2])
        @test Set(filled.group_b_memories) == Set(Int8[3])
        @test all(filled.common_memories .== MEMORY_PLACEHOLDER)
        @test all(filled.group_a_idx .== 1)
        @test isapprox(count(==(Int8(1)), filled.group_a_memories) / length(filled.group_a_memories), 0.5; atol = 0.03)
        again = initial_memory!(UniformMemory(), MemorySystem(uniform), people, uniform, Xoshiro(5))
        @test again.group_a_memories == filled.group_a_memories
        @test (@inferred initial_memory!(UniformMemory(), MemorySystem(uniform), people, uniform, Xoshiro(5))) isa MemorySystem

        # A memory of a group with nobody to meet is never written, so it is not filled either.
        alone = test_sim_config(num_agents = 6, group_a_size = 1, initial_memory = UniformMemory())
        one = initial_memory!(UniformMemory(), MemorySystem(alone), AgentPopulation(alone, Xoshiro(1)), alone, Xoshiro(2))
        only_a = findfirst(a -> a.group == GROUP_A, AgentPopulation(alone, Xoshiro(1)).agents)
        @test all(one.group_a_memories[only_a, :] .== MEMORY_PLACEHOLDER)
        @test all(one.group_b_memories[only_a, :] .!= MEMORY_PLACEHOLDER)
        @test all(one.group_a_memories[setdiff(1:6, only_a), :] .!= MEMORY_PLACEHOLDER)
        none = test_sim_config(num_agents = 6, group_a_size = 0, initial_memory = UniformMemory())
        zero = initial_memory!(UniformMemory(), MemorySystem(none), AgentPopulation(none, Xoshiro(1)), none, Xoshiro(2))
        @test all(zero.group_a_memories .== MEMORY_PLACEHOLDER)
        @test all(zero.group_b_memories .!= MEMORY_PLACEHOLDER)

        # The default is EmptyMemory; a trial with UniformMemory runs and differs from the same seed without it.
        base = test_sim_config(num_agents = 20, group_a_size = 6, steps_per_initialization = 200)
        @test base.initial_memory === EmptyMemory()
        started = test_sim_config(num_agents = 20, group_a_size = 6, steps_per_initialization = 200, initial_memory = UniformMemory())
        @test run_simulation(started; seed = 9).memory.common_memories != run_simulation(base; seed = 9).memory.common_memories
        @test (@inferred run_simulation(started; seed = 9)) isa TrialResult
    end

    @testset "Strategy functions" begin
        config = test_sim_config(num_agents = 10, group_a_size = 3)
        pop = AgentPopulation(config, Xoshiro(1))
        mem = MemorySystem(config)
        agent1 = pop.agents[1]
        agent5 = pop.agents[5]
        payoffs = zeros(Float64, 3)
        optimal_strategies = Vector{Int}(undef, 3)

        empty_rng = Random.Xoshiro(123)
        strategy, num_optimal, has_mem = determine_strategy(
            mem, agent1, agent5, config, payoffs, optimal_strategies, empty_rng,
        )
        @test strategy == Int8(2)
        @test num_optimal == 3
        @test !has_mem

        response_game = pairgame([3.0 3.0 3.0; 5.0 5.0 0.0; 7.0 0.0 0.0])
        response_config = test_sim_config(game = response_game, num_agents = 10, group_a_size = 3)
        response_pop = AgentPopulation(response_config, Xoshiro(1))
        response_mem = MemorySystem(response_config)
        for _ in 1:10
            _push_memory!(
                response_mem.group_b_memories, response_mem.group_b_idx, 1, Int8(1),
                response_config.memory_length_for_group_b,
            )
        end
        strategy, num_optimal, has_mem = determine_strategy(
            response_mem, response_pop.agents[1], response_pop.agents[5],
            response_config, payoffs, optimal_strategies, Xoshiro(1),
        )
        @test strategy == Int8(3)
        @test num_optimal == 1
        @test has_mem

        # Column 1 payoffs sit inside and outside PAYOFF_TIE_EPS of the best.
        inside = 1.0 + PAYOFF_TIE_EPS / 2
        outside = 1.0 + 2 * PAYOFF_TIE_EPS
        tie_game = pairgame(
            [
                1.0 0.0 0.0
                1.0 0.0 0.0
                inside 0.0 0.0
            ]
        )
        tie_config = test_sim_config(game = tie_game, num_agents = 10, group_a_size = 3)
        tie_pop = AgentPopulation(tie_config, Xoshiro(1))
        tie_mem = MemorySystem(tie_config)
        _push_memory!(
            tie_mem.group_b_memories, tie_mem.group_b_idx, 1, Int8(1),
            tie_config.memory_length_for_group_b,
        )
        _, num_optimal, has_mem = determine_strategy(
            tie_mem, tie_pop.agents[1], tie_pop.agents[5],
            tie_config, payoffs, optimal_strategies, Xoshiro(1),
        )
        @test num_optimal == 3
        @test has_mem

        gap_game = pairgame(
            [
                1.0 0.0 0.0
                1.0 0.0 0.0
                outside 0.0 0.0
            ]
        )
        gap_config = test_sim_config(game = gap_game, num_agents = 10, group_a_size = 3)
        gap_pop = AgentPopulation(gap_config, Xoshiro(1))
        gap_mem = MemorySystem(gap_config)
        _push_memory!(
            gap_mem.group_b_memories, gap_mem.group_b_idx, 1, Int8(1),
            gap_config.memory_length_for_group_b,
        )
        strategy, num_optimal, has_mem = determine_strategy(
            gap_mem, gap_pop.agents[1], gap_pop.agents[5],
            gap_config, payoffs, optimal_strategies, Xoshiro(1),
        )
        @test strategy == Int8(3)
        @test num_optimal == 1
        @test has_mem

        kept1, kept2 = override_strategies(
            NoOverride(), Int8(1), Int8(2),
            pop.agents[1], pop.agents[2],
            1, mem, pop, config,
        )
        @test (kept1, kept2) == (Int8(1), Int8(2))

        pairs = match_agents(OnePair(), 1, mem, pop, config, Xoshiro(7))
        @test length(pairs) == 1
        a1, a2 = only(pairs)
        @test a1 != a2
        @test 1 <= a1 <= config.num_agents
        @test 1 <= a2 <= config.num_agents

        fixed = test_sim_config(
            num_agents = 4,
            group_a_size = 1,
            steps_per_initialization = 1,
            matching = FixedPair(1, 2),
            random_seed = 1,
        )
        trial = run_simulation(fixed)
        filled = row -> any(!=(MEMORY_PLACEHOLDER), row)
        @test filled(trial.memory.common_memories[1, :])
        @test filled(trial.memory.common_memories[2, :])
        @test !filled(trial.memory.common_memories[3, :])
        @test !filled(trial.memory.common_memories[4, :])

        override_config = test_sim_config(
            num_agents = 4, group_a_size = 1, strategy_override = PlayMWhenEmpty(),
        )
        override_pop = AgentPopulation(override_config, Xoshiro(1))
        override_mem = MemorySystem(override_config)
        empty_s1, empty_s2 = override_strategies(
            override_config.strategy_override,
            Int8(1), Int8(3),
            override_pop.agents[1], override_pop.agents[2],
            1, override_mem, override_pop, override_config,
        )
        @test (empty_s1, empty_s2) == (Int8(2), Int8(2))
        _push_memory!(
            override_mem.group_b_memories, override_mem.group_b_idx, 1, Int8(1),
            override_config.memory_length_for_group_b,
        )
        kept_s1, kept_s2 = override_strategies(
            override_config.strategy_override,
            Int8(1), Int8(3),
            override_pop.agents[1], override_pop.agents[2],
            1, override_mem, override_pop, override_config,
        )
        @test (kept_s1, kept_s2) == (Int8(1), Int8(2))

        # Remembering strategy 1 uses column 1 of U. Strategy 3 pays 7, 0, 0,
        # so the best reply is strategy 3. Common memory is not that column.
        common_game = pairgame([3.0 3.0 3.0; 5.0 5.0 0.0; 7.0 0.0 0.0])
        common_config = test_sim_config(
            game = common_game, num_agents = 2, group_a_size = 1,
            memory_length_for_group_b = 2, common_memory_length = 2,
        )
        common_mem = MemorySystem(common_config)
        for _ in 1:2
            _push_memory!(
                common_mem.group_b_memories, common_mem.group_b_idx, 1, Int8(1), 2,
            )
            _push_memory!(
                common_mem.common_memories, common_mem.common_idx, 1, Int8(3), 2,
            )
        end
        plain = Agent(1, GROUP_A, false)
        opponent_b = Agent(2, GROUP_B, true)
        strategy, num_optimal, has_mem = determine_strategy(
            common_mem, plain, opponent_b, common_config, payoffs, optimal_strategies, Xoshiro(1),
        )
        @test strategy == Int8(3)
        @test num_optimal == 1
        @test has_mem

        # B cannot play strategy 3. Against remembered strategy 1, A's best reply is 3.
        U = [4.5 4.5 4.5; 5.0 5.0 0.0; 5.5 0.0 0.0]
        limited = PairGame(["L", "M", "H"], U, [1, 2, 3], [1, 2])
        limited_config = test_sim_config(
            game = limited, num_agents = 2, group_a_size = 1,
            memory_length_for_group_b = 1,
        )
        limited_mem = MemorySystem(limited_config)
        _push_memory!(limited_mem.group_b_memories, limited_mem.group_b_idx, 1, Int8(1), 1)
        limited_payoffs = zeros(3)
        limited_optimal = Vector{Int}(undef, 3)
        strategy, num_optimal, has_mem = determine_strategy(
            limited_mem, Agent(1, GROUP_A, true), Agent(2, GROUP_B, true),
            limited_config, limited_payoffs, limited_optimal, Xoshiro(1),
        )
        @test strategy == Int8(3)
        @test num_optimal == 1
        @test has_mem

        # The same memory, read without type conditioning, still uses U.
        plain_limited = MemorySystem(limited_config)
        _push_memory!(plain_limited.group_b_memories, plain_limited.group_b_idx, 1, Int8(1), 1)
        strategy, num_optimal, has_mem = determine_strategy(
            plain_limited, Agent(1, GROUP_A, false), Agent(2, GROUP_A, true),
            limited_config, limited_payoffs, limited_optimal, Xoshiro(1),
        )
        @test strategy == Int8(3)
        @test num_optimal == 1
        @test has_mem

        # B can only draw from strategies 1 and 2 when its memory is empty.
        b_strategy, b_optimal, b_mem = determine_strategy(
            MemorySystem(limited_config), Agent(2, GROUP_B, true), Agent(1, GROUP_A, true),
            limited_config, limited_payoffs, limited_optimal, Xoshiro(1),
        )
        @test b_strategy in (Int8(1), Int8(2))
        @test b_optimal == 2
        @test !b_mem
    end

    @testset "Memory average" begin
        U = [
            1.0 4.0 0.0
            2.0 0.0 8.0
            9.0 1.0 3.0
        ]

        # Two observations and two empty slots. Divide by the observation count.
        config = _average_config(U)
        mem = MemorySystem(config)
        _push_memory!(mem.group_b_memories, mem.group_b_idx, 1, Int8(1), 4)
        _push_memory!(mem.group_b_memories, mem.group_b_idx, 1, Int8(2), 4)
        strategy, num_optimal, has_mem, payoffs = _remembered_payoffs(
            config, mem, Agent(1, GROUP_A, true), Agent(2, GROUP_B, true), Xoshiro(1),
        )
        @test has_mem
        @test payoffs ≈ (U[:, 1] .+ U[:, 2]) ./ 2
        @test !(payoffs ≈ (U[:, 1] .+ U[:, 2]) ./ 4)
        @test strategy == Int8(3)
        @test num_optimal == 1

        # Strategy 1 is remembered twice, so that column has twice the weight.
        config = _average_config(U)
        mem = MemorySystem(config)
        for j in Int8[1, 1, 2]
            _push_memory!(mem.group_b_memories, mem.group_b_idx, 1, j, 4)
        end
        strategy, _, _, payoffs = _remembered_payoffs(
            config, mem, Agent(1, GROUP_A, true), Agent(2, GROUP_B, true), Xoshiro(1),
        )
        @test payoffs ≈ (2 .* U[:, 1] .+ U[:, 2]) ./ 3
        @test !(payoffs ≈ (U[:, 1] .+ U[:, 2]) ./ 2)
        @test strategy == Int8(3)

        # Type conditioning reads only the opponent's group. Common memory is unused.
        config = _average_config(U)
        mem = MemorySystem(config)
        _push_memory!(mem.group_a_memories, mem.group_a_idx, 1, Int8(2), 4)
        _push_memory!(mem.group_b_memories, mem.group_b_idx, 1, Int8(1), 4)
        _push_memory!(mem.common_memories, mem.common_idx, 1, Int8(3), 4)
        strategy, _, _, payoffs = _remembered_payoffs(
            config, mem, Agent(1, GROUP_A, true), Agent(2, GROUP_B, true), Xoshiro(1),
        )
        @test payoffs ≈ U[:, 1]
        @test strategy == Int8(3)
        strategy, _, _, payoffs = _remembered_payoffs(
            config, mem, Agent(1, GROUP_A, true), Agent(2, GROUP_A, true), Xoshiro(1),
        )
        @test payoffs ≈ U[:, 2]
        @test strategy == Int8(1)
        strategy, _, _, payoffs = _remembered_payoffs(
            config, mem, Agent(1, GROUP_A, false), Agent(2, GROUP_B, true), Xoshiro(1),
        )
        @test payoffs ≈ (U[:, 1] .+ U[:, 2]) ./ 2
        @test !(payoffs ≈ (U[:, 1] .+ U[:, 2] .+ U[:, 3]) ./ 3)
        @test strategy == Int8(3)

        # Strategy 3 pays 9 against column 1, and this group cannot play it.
        config = _average_config(U, play_a = [1, 2])
        mem = MemorySystem(config)
        _push_memory!(mem.group_b_memories, mem.group_b_idx, 1, Int8(1), 4)
        strategy, num_optimal, _, payoffs = _remembered_payoffs(
            config, mem, Agent(1, GROUP_A, true), Agent(2, GROUP_B, true), Xoshiro(1),
        )
        @test payoffs ≈ [1.0, 2.0, 0.0]
        @test strategy == Int8(2)
        @test num_optimal == 1

        # An index outside 1:n is rejected and is not added.
        rejected = zeros(3)
        @test_throws ArgumentError _add_remembered_payoffs!(
            rejected, Int8[0], config.game, [1, 2, 3],
        )
        @test rejected == zeros(3)
        partial = zeros(3)
        @test_throws ArgumentError _add_remembered_payoffs!(
            partial, Int8[1, 4], config.game, [1, 2, 3],
        )
        @test partial ≈ U[:, 1]
    end

    @testset "One strategy set" begin
        U = [
            4.5 4.5 4.5
            5.0 5.0 0.0
            5.5 0.0 0.0
        ]
        shared = PairGame(["L", "M", "H"], U, 1:3, 1:3)
        @test shared.labels == ["L", "M", "H"]
        @test shared.playable_A == [1, 2, 3]
        @test shared.playable_B == [1, 2, 3]
        @test shared.U == U
        @test shared.U !== U

        same_rows = PairGame(["L", "L"], [1.0 0.0; 1.0 0.0], 1:2, 1:2)
        @test same_rows.playable_A == [1, 2]
        @test same_rows.U[1, :] == same_rows.U[2, :]

        partial = PairGame(["L", "M", "H"], U, [1, 2, 3], [1, 2])
        @test partial.playable_A == [1, 2, 3]
        @test partial.playable_B == [1, 2]

        disjoint = PairGame(["a", "b", "c", "d", "e"], ones(5, 5), 1:3, 4:5)
        @test disjoint.playable_A == [1, 2, 3]
        @test disjoint.playable_B == [4, 5]
        @test size(disjoint.U) == (5, 5)
    end

    @testset "run_simulation" begin
        config = test_sim_config(
            num_agents = 20,
            group_a_size = 6,
            steps_per_initialization = 100,
            random_seed = 42,
        )
        result = run_simulation(config)
        @test result isa TrialResult
        @test result.seed == 42
        @test result.memory isa MemorySystem
        @test haskey(result.counts, :a_remembers_b_slot_count)

        again = run_simulation(config; seed = 42)
        @test result.memory.group_a_memories == again.memory.group_a_memories
        @test result.memory.group_b_memories == again.memory.group_b_memories
        @test result.memory.common_memories == again.memory.common_memories

        # The kept best responses give the trial that computing them at every encounter gives.
        lopsided = PairGame(["s1", "s2", "s3"], TEST_PAYOFF_3, [3, 1, 2], [2, 1])
        for game in (TEST_GAME, lopsided), ratio in (0.0, 0.5, 1.0), initial_memory in (EmptyMemory(), UniformMemory())
            kept = test_sim_config(;
                game, num_agents = 10, group_a_size = 3, memory_length_for_group_a = 3, steps_per_initialization = 1000,
                type_conditioning_ratio_a = ratio, type_conditioning_ratio_b = ratio, initial_memory,
            )
            trial = run_simulation(kept; seed = 5).memory
            recomputed = _recomputed_memory(kept, 5)
            @test all(getfield(trial, f) == getfield(recomputed, f) for f in fieldnames(MemorySystem))
        end

        Random.seed!(12345)
        expected = rand(3)
        Random.seed!(12345)
        run_simulation(config; seed = 999)
        actual = rand(3)
        @test expected == actual

        override_ok = test_sim_config(
            num_agents = 4, group_a_size = 1,
            steps_per_initialization = 5,
            strategy_override = PlayMWhenEmpty(),
            random_seed = 1,
        )
        @test run_simulation(override_ok; seed = 1) isa TrialResult

        limited = PairGame(["s1", "s2", "s3"], TEST_PAYOFF_3, [1, 2, 3], [1, 2])
        bad_override = test_sim_config(
            game = limited, num_agents = 4, group_a_size = 1,
            steps_per_initialization = 1,
            strategy_override = ForceHForB(),
            matching = FixedPair(2, 3),
        )
        @test_throws ArgumentError run_simulation(bad_override; seed = 1)

        callback_count = Ref(0)
        run_simulation(
            config;
            track_callback = (_step, _mem, _cfg, _population) -> (callback_count[] += 1),
            track_interval = 10,
        )
        @test callback_count[] == 10

        # A callback may change the memory; the next choice reads what it left: all 1 after odd steps, all 2 after even ones.
        rewrite = (step, mem, _cfg, _population) -> foreach(m -> fill!(m, isodd(step) ? 1 : 2), (mem.group_a_memories, mem.group_b_memories))
        plays = Tuple{Int8, Int8}[]
        run_simulation(
            test_sim_config(; num_agents = 10, group_a_size = 3, strategy_override = RecordPlays(plays));
            seed = 1, track_callback = rewrite, track_interval = 1,
        )
        @test plays[2:end] == [isodd(step) ? (3, 3) : (2, 2) for step in 1:99]

        # So may a matching rule, before the choices of its step, and an override, after them. The override's own
        # observation is one slot of ten, so it does not change the best responses.
        empty!(plays)
        run_simulation(
            test_sim_config(; num_agents = 10, group_a_size = 3, matching = RewriteWhenMatching(), strategy_override = RecordPlays(plays));
            seed = 1,
        )
        @test plays == [isodd(step) ? (3, 3) : (2, 2) for step in 1:100]
        empty!(plays)
        run_simulation(
            test_sim_config(; num_agents = 10, group_a_size = 3, strategy_override = RewriteWhenOverriding(plays));
            seed = 1,
        )
        @test plays[2:end] == [isodd(step) ? (3, 3) : (2, 2) for step in 1:99]

        # Write positions out of range (by 1: forgets to wrap). In its own process, because Pkg.test forces bounds checks.
        code = """
        using GameTCAgentsBR
        include($(repr(joinpath(@__DIR__, "common.jl"))))
        for memory in (:group_a_idx, :group_b_idx, :common_idx), by in (1, -1, -2, 20)
            try
                run_simulation(test_sim_config(; strategy_override = ShiftPosition(memory, by)); seed = 1)
            catch err
                err isa BoundsError && continue
            end
            exit(1)
        end
        """
        @test success(pipeline(`$(Base.julia_cmd()) --check-bounds=auto --project=$(Base.active_project()) -e $code`; stderr))

        no_seed = test_sim_config(num_agents = 4, group_a_size = 1, steps_per_initialization = 1)
        @test_throws ArgumentError run_simulation(no_seed)
        @test_throws ArgumentError run_simulation(no_seed; seed = nothing)
    end
end
