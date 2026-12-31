# GameTCAgentsBR.jl

[English](README.md) | [日本語](README.ja.md)

[![Test](https://img.shields.io/github/actions/workflow/status/yamanori99/GameTCAgentsBR.jl/ci.yml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=Test)](https://github.com/yamanori99/GameTCAgentsBR.jl/actions/workflows/ci.yml)
[![Codecov](https://img.shields.io/codecov/c/github/yamanori99/GameTCAgentsBR.jl?style=flat-square&logo=codecov&logoColor=white)](https://codecov.io/gh/yamanori99/GameTCAgentsBR.jl)
[![docs-dev](https://img.shields.io/badge/docs-dev-blue?style=flat-square&logo=gitbook&logoColor=white)](https://yamanori99.github.io/GameTCAgentsBR.jl/dev/)
[![Julia 1.13+](https://img.shields.io/badge/Julia-1.13+-9558B2?style=flat-square&logo=julia&logoColor=white)](https://julialang.org/)
[![code style: runic](https://img.shields.io/badge/code_style-%E1%9A%B1%E1%9A%A2%E1%9A%BE%E1%9B%81%E1%9A%B2-black)](https://github.com/fredrikekre/Runic.jl)

GameTCAgentsBR.jl は、有限集団で2人ゲームを繰り返すシミュレーションパッケージである。
各エージェントは対戦相手の戦略を有限長の記憶に保持し、相手のタイプ (グループ) ごとに記憶を分けることもできる。
次の対戦では、その記憶に対する最良反応を選ぶ。

> [!NOTE]
> 本パッケージは O'Connor (2017) のモデルを一般化し、拡張したものである (詳細は同論文を参照)。
> 任意の利得行列 (`PairGame`) を扱えるほか、先行研究の設定に対応するナッシュ要求ゲームの CLI デモ (`demo/run.jl`) を同梱している。

## シミュレーションの手順

```txt
PairGame  →  SimConfig                                    src/model.jl
        │
        ▼
run_batch (N 試行)                                        src/batch.jl
        │
        │    各試行:
        │         run_simulation                          src/model.jl
        │         │
        │         └──►  ステップ:
        │               [1] Pair ──► [2] Strategy ──► [3] Update ──► [4] track_callback
        │         │
        │         ▼
        │         count_final_strategies(memory, config)  ──► 記憶スロット数  src/analysis.jl
        │
        ▼
    集計  ──►  各戦略が記憶に現れた試行数
```

## セットアップ

Julia 1.13以降が必要である。リポジトリのルートディレクトリで環境をセットアップする。

```bash
cd GameTCAgentsBR.jl
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

## 基本的な使い方

リポジトリのルートで `julia --project=.` を起動し、以下のコードブロックをそれぞれ新しいセッションで実行する。

### 停止ステップでの試行数

`run_batch` は `num_initializations` 回の試行を実行し、停止ステップの時点で各戦略が記憶に残っている試行の数を数える。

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
println(results.b_remembers_a_trial_count)  # A が B に出した戦略
println(results.a_remembers_b_trial_count)  # B が A に出した戦略
println(results.a_remembers_a_trial_count)  # A 同士
println(results.b_remembers_b_trial_count)  # B 同士
```

各行は `game.labels` の順 (ここでは L, M, H) に試行数を並べたベクトルである。
1回の試行で複数の戦略が記憶に残ることもあるため、各行の合計は `num_initializations` を超える場合がある。
なお、停止ステップの時点で集団の変化が止まっているかどうかは判定しない。

### 1試行の追跡

`track_callback` は `track_interval` ステップごとに呼ばれる。ここでは、グループ A がグループ B に対して次に選ぶ戦略の割合を表示する。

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

### ゲームの定義

`U[i, j]` は、自分が戦略 `i`、相手が戦略 `j` を出したときの利得を表す。ラベルは表示用で、戦略を選ぶ計算には使わない。最後の2つの引数には、グループ A と B がそれぞれ出せる戦略の番号を指定する。

B が H を出せない場合:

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

A が戦略1から3、B が戦略4と5を出す場合:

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

## マッチングルールの変更

マッチングの方法を変えるには、`MatchingRule` のサブタイプと、1ステップ分の対戦ペアを返す `match_agents` のメソッドを定義する。

`Round` は1ステップで集団全員をペアにする。人数が奇数のときは1人が対戦から外れる。ここでは1ステップに50組が対戦するため、ステップ数を50分の1にして対戦の総数をそろえる。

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
println(results.b_remembers_a_trial_count)  # A が B に出した戦略
println(results.a_remembers_b_trial_count)  # B が A に出した戦略
println(results.a_remembers_a_trial_count)  # A 同士
println(results.b_remembers_b_trial_count)  # B 同士
```

`SameGroupBias` は、指定した確率で同じグループから対戦相手を選ぶ。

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
println(results.b_remembers_a_trial_count)  # A が B に出した戦略
println(results.a_remembers_b_trial_count)  # B が A に出した戦略
println(results.a_remembers_a_trial_count)  # A 同士
println(results.b_remembers_b_trial_count)  # B 同士
```

## 行動ルールの変更

既定では、エージェントは記憶に対する最良反応を選び、参照する記憶が空のときは出せる戦略から一様ランダムに選ぶ。この選択を差し替えるには、`StrategyOverride` のサブタイプと `override_strategies` のメソッドを定義する。返す戦略は、そのエージェントのグループが出せる戦略でなければならない。

`PlayMWhenEmpty` は、その相手に対して参照する記憶が空のときに M (`2`) を出す。記憶の空スロットには `-1` が入っている。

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
println(results.b_remembers_a_trial_count)  # A が B に出した戦略
println(results.a_remembers_b_trial_count)  # B が A に出した戦略
println(results.a_remembers_a_trial_count)  # A 同士
println(results.b_remembers_b_trial_count)  # B 同士
```

## `demo/`

`demo/run.jl` は、L を0.5から4.5まで変えたナッシュ要求ゲームを、エージェント20、10,000ステップで実行する。`counts` は各戦略が記憶に現れた試行数を表示し、`traj` は1試行における戦略の割合の推移をプロットする。

```bash
julia --project=demo demo/run.jl l45 counts
julia --project=demo demo/run.jl --help
```

## テスト

```bash
julia --project=. -e 'using Pkg; Pkg.test()'
./.github/jetls-check.sh
```

## 文献

本パッケージを利用する場合は、以下の文献もあわせて引用してほしい。

1. O'Connor, C. (2017). The cultural Red King effect. *The Journal of Mathematical Sociology*, 41(3), 155–171. [https://doi.org/10.1080/0022250X.2017.1335723](https://doi.org/10.1080/0022250X.2017.1335723)
2. O'Connor, C. (2019). *The Origins of Unfairness: Social Categories and Cultural Evolution*. Oxford University Press.
3. Bruner, J. P. (2017). Minority (dis)advantage in population games. *Synthese*, 196(1), 413–427. [https://doi.org/10.1007/s11229-017-1487-8](https://doi.org/10.1007/s11229-017-1487-8)
4. Cochran, C., & O'Connor, C. (2019). Inequality and inequity in the emergence of conventions. *Politics, Philosophy & Economics*, 18(3), 264–281. [https://doi.org/10.1177/1470594X19828371](https://doi.org/10.1177/1470594X19828371)
