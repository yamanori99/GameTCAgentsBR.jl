# GameTCAgentsBR.jl

[English](README.md) | [日本語](README.ja.md)

[![Test](https://img.shields.io/github/actions/workflow/status/yamanori99/GameTCAgentsBR.jl/ci.yml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=Test)](https://github.com/yamanori99/GameTCAgentsBR.jl/actions/workflows/ci.yml)
[![Codecov](https://img.shields.io/codecov/c/github/yamanori99/GameTCAgentsBR.jl?style=flat-square&logo=codecov&logoColor=white)](https://codecov.io/gh/yamanori99/GameTCAgentsBR.jl)
[![docs-dev](https://img.shields.io/badge/docs-dev-blue?style=flat-square&logo=gitbook&logoColor=white)](https://yamanori99.github.io/GameTCAgentsBR.jl/dev/)
[![Julia 1.13+](https://img.shields.io/badge/Julia-1.13+-9558B2?style=flat-square&logo=julia&logoColor=white)](https://julialang.org/)
[![code style: runic](https://img.shields.io/badge/code_style-%E1%9A%B1%E1%9A%A2%E1%9A%BE%E1%9B%81%E1%9A%B2-black)](https://github.com/fredrikekre/Runic.jl)

GameTCAgentsBR.jl は、有限集団における二者間のゲームを繰り返すシミュレーションである。
各エージェントは、相手の戦略を有限のメモリに記録し、相手のタイプ (集団) ごとに記録を分けて保持できる。
エージェントはその記録を基に、次のゲームで最適な戦略を選択する。

> [!NOTE]
> この実装は、O'Connor (2017) のシミュレーションコードを大規模に汎用化し、拡張したものであり、同文献を参照されたい。
> パッケージは任意の `PairGame` 利得行列を受け付ける。CLI デモ (`demo/run.jl`) は文献参照用にナッシュ要求ゲームの設定を使う。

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

Julia 1.13+ が必要である。現時点ではこのパッケージはローカルにあり、このファイルがあるディレクトリからインストールする。

```bash
cd GameTCAgentsBR.jl
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

## 基本的な使い方

このディレクトリで `julia --project=.` として Julia を起動し、以下のコードブロックを1つのセッションで上から順に実行する。

### 停止ステップの試行数

`run_batch` は `num_initializations` 回の試行を行い、戦略ごとに、停止ステップの記憶にその戦略が含まれていた試行の数を数える。

```julia
using GameTCAgentsBR

game = PairGame(
    ["L", "M", "H"],
    [4.5 4.5 4.5; 5.0 5.0 0.0; 5.5 0.0 0.0],
    1:3,
    1:3,
)

settings = (
    game = game,
    num_agents = 100,
    group_a_size = 30,
    type_conditioning_ratio_a = 1.0,
    type_conditioning_ratio_b = 1.0,
    memory_length_for_group_a = 10,
    memory_length_for_group_b = 10,
    common_memory_length = 20,
    num_initializations = 100,
    steps_per_initialization = 10_000,
    random_seed = 42,
)

results = run_batch(SimConfig(; settings...))
println(results.b_remembers_a_trial_count)  # A が B に出した戦略
println(results.a_remembers_b_trial_count)  # B が A に出した戦略
println(results.a_remembers_a_trial_count)  # A 同士
println(results.b_remembers_b_trial_count)  # B 同士
```

各行は `game.labels` の順 (ここでは L, M, H) の試行数である。
1試行が複数の戦略に数えられることがあるため、各行の合計は `num_initializations` を超えることがある。
停止ステップで集団の変化が止まっているかどうかは調べない。

### 1試行の軌跡を追跡する

`track_callback` は `track_interval` ステップごとに呼ばれる。ここでは、A が B に対して次に出す戦略のシェアを表示する。

```julia
using Random

config = SimConfig(; settings..., steps_per_initialization = 1_000)
rng = Xoshiro(42)
function record(step, memory, config, population)
    shares = sample_strategy_shares(memory, config, population, rng; step)
    println(step, " ", shares.group_a_against_group_b)
end
run_simulation(config; track_callback = record, track_interval = 100)
```

### ゲームの定義

`U[i, j]` は、戦略 `i` が戦略 `j` に対して得る利得である。ラベルは表示にのみ使う。最後の2つの引数は、A と B がそれぞれ出せる戦略である。

B が H を出せない場合:

```julia
PairGame(["L", "M", "H"], game.U, 1:3, 1:2)
```

A が戦略1から3、B が戦略4と5を出す場合:

```julia
PairGame(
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

## エージェントのマッチングルールを操作する

`MatchingRule` のサブタイプと、1ステップ分の組を返す `match_agents` のメソッドを定義する。

`Round` は1ステップで全員を組にする。人数が奇数なら、1人は遭遇しない。

```julia
struct Round <: MatchingRule end

function GameTCAgentsBR.match_agents(::Round, _step, _memory, population, _config, rng)
    order = randperm(rng, length(population.agents))
    return [(order[i], order[i + 1]) for i in 1:2:(length(order) - 1)]
end

results = run_batch(SimConfig(; settings..., matching = Round()))
```

`SameGroupBias` は、与えた確率で同じ集団から相手を選ぶ。

```julia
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

results = run_batch(SimConfig(; settings..., matching = SameGroupBias(0.8)))
```

## エージェントの行動ルールを操作する

エージェントは記憶への最良反応を出し、その記憶が空なら一様に引く。選ばれた戦略を置き換えるには、`StrategyOverride` のサブタイプと `override_strategies` のメソッドを定義する。返す戦略は、そのエージェントの集団が出せるものでなければならない。

`PlayMWhenEmpty` は、相手について読む記憶が空のとき M (`2`) を出す。空スロットは `-1` である。

```julia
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

results = run_batch(SimConfig(; settings..., strategy_override = PlayMWhenEmpty()))
```

## `demo/`

`demo/run.jl` は、L が0.5から4.5のナッシュ要求ゲームを、エージェント20、5000ステップで実行する。`counts` は試行数を表示し、`traj` は1試行の途中のシェアを描く。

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

1. O'Connor, C. (2017). The cultural Red King effect. *The Journal of Mathematical Sociology*, 41(3), 155–171. [https://doi.org/10.1080/0022250X.2017.1335723](https://doi.org/10.1080/0022250X.2017.1335723)
2. O'Connor, C. (2019). *The Origins of Unfairness: Social Categories and Cultural Evolution*. Oxford University Press.
3. Bruner, J. P. (2017). Minority (dis)advantage in population games. *Synthese*, 196(1), 413–427. [https://doi.org/10.1007/s11229-017-1487-8](https://doi.org/10.1007/s11229-017-1487-8)
4. Cochran, C., & O'Connor, C. (2019). Inequality and inequity in the emergence of conventions. *Politics, Philosophy & Economics*, 18(3), 264–281. [https://doi.org/10.1177/1470594X19828371](https://doi.org/10.1177/1470594X19828371)
